import 'dart:convert';
import 'schedules_sheet.dart';
import 'routine_day.dart' show ScheduleEditor;
import '../services/routine_store.dart' show CalendarRoutine;
import '../services/schedule_book.dart';
import 'goal_sheet.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import 'calendar_screen.dart';
import 'gemma_settings.dart';
import 'slash_menu.dart';
import '../services/slash_commands.dart';
import 'reminder_settings.dart';
import '../services/sound_service.dart';
import '../services/reminders.dart';
import '../services/activity_log.dart';
import '../services/crew_language.dart';
import '../services/crew_store.dart';
import '../services/database_service.dart';
import '../services/redscarf_voice.dart';

class CrewChat extends StatefulWidget {
  final CrewStore? store;
  const CrewChat({super.key, this.store});
  @override
  State<CrewChat> createState() => _CrewChatState();
}

class _CrewChatState extends State<CrewChat> with WidgetsBindingObserver {
  int _speechToken = 0;
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (widget.store == null) Reminders.refresh();
      _onChatVisible();
    }
    if (state != AppLifecycleState.resumed && _readAloud) _stopSpeech();
  }
  late final store = widget.store ?? CrewStore();
  final input = TextEditingController();
  final _recordings = RedscarfVoice();
  final focus = FocusNode();
  final scroll = ScrollController();
  final messages = <MessageRow>[];
  bool busy = false, failed = false, more = false;
  int generation = 0;

  // Daily hellos are visible in history but must never displace a pending
  // time, repeat or activity prompt as the last actionable message.
  MessageRow? get latestTurn =>
      messages.where((m) => m['sender'] != 'greeting').firstOrNull;

  bool _checking = false;
  DateTime? _checkedDay;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (ModalRoute.isCurrentOf(context) == true) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _onChatVisible());
    }
  }

  Future<void> _onChatVisible() async {
    final now = DateTime.now();
    if (!mounted || busy || failed || _checking ||
        DateUtils.isSameDay(now, _checkedDay) ||
        ModalRoute.of(context)?.isCurrent != true ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) return;
    _checking = true;
    try {
      final row = await store.openChat(now);
      if (!mounted) return;
      _checkedDay = now;
      if (row != null && !messages.any((m) => m['id'] == row['id'])) {
        final index = messages.indexWhere((m) => (m['id'] as int) < (row['id'] as int));
        setState(() => messages.insert(index == -1 ? messages.length : index, row));
        if (messages.first == row && scroll.hasClients) scroll.jumpTo(0);
      }
      if (widget.store == null) {
        await _openingAudio(row != null && messages.first['id'] == row['id']
            ? row['body'] as String : null);
      }
    } catch (_) {
      // A failed optional greeting should never lock the composer.
    } finally {
      _checking = false;
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    load();
  }

  @override
  void dispose() {
    if (_readAloud) _stopSpeech();
    WidgetsBinding.instance.removeObserver(this);
    _recordings.dispose();
    input.dispose();
    focus.dispose();
    scroll.dispose();
    super.dispose();
  }

  void notice(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> load({bool older = false}) async {
    final token = ++generation;
    setState(() {
      busy = true;
      failed = false;
    });
    try {
      final timer = await store.timer();
      final rows = await store.page(
        before: older ? messages.last['id'] as int : null,
      );
      if (!mounted || token != generation) return;
      setState(() {
        active = timer;
        if (!older) messages.clear();
        messages.addAll(rows);
        more = rows.length == CrewStore.pageSize;
      });
      if (!older && scroll.hasClients) scroll.jumpTo(0);
    } catch (_) {
      if (mounted && token == generation) setState(() => failed = true);
    } finally {
      if (mounted && token == generation) {
        setState(() => busy = false);
        if (!older) _onChatVisible();
      }
    }
  }

  static const _voice = MethodChannel('crows_nest/voice');
  bool _readAloud = false;
  bool _openingPlayed = false;
  bool _speechChoiceMade = false;

  Future<void> _openingAudio(String? greeting) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    if (_openingPlayed) {
      if (greeting != null && !busy) await _speak(greeting);
      return;
    }
    _openingPlayed = true;
    Reminders.refresh();
    try {
      final value = await DatabaseService().getSetting('crew_read_aloud');
      if (!mounted) return;
      if (!_speechChoiceMade) setState(() => _readAloud = value != 'false');
      if (ModalRoute.of(context)?.isCurrent == true &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        if (greeting != null && _readAloud) {
          if (!busy) await _speak(greeting);
        } else {
          await SoundService().playOpeningCaw();
        }
      }
    } catch (_) {
      // The optional sound must not block chat.
    }
  }

  void _saveSpeechPreference() async {
    _speechChoiceMade = true;
    try {
      await DatabaseService().setSetting('crew_read_aloud', _readAloud.toString());
    } catch (_) {}
  }

  Future<void> _stopSpeech() async {
    ++_speechToken;
    await _recordings.stop();
    try {
      await _voice.invokeMethod<void>('stop');
    } on PlatformException {
      // Stopping is best effort during activity teardown.
    } on MissingPluginException {
      // The activity has already detached.
    }
  }

  Future<void> _speak(String text, {bool next = false}) async {
    if (!mounted || !_readAloud || ModalRoute.of(context)?.isCurrent != true ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) return;
    final token = ++_speechToken;
    await _recordings.stop();
    if (!mounted || token != _speechToken || !_readAloud) return;
    try {
      if (!next && RedscarfVoice.cue(text) != null) {
        try { await _voice.invokeMethod<void>('stop'); } catch (_) {}
        if (!mounted || token != _speechToken || !_readAloud) return;
        if (await _recordings.play(text)) return;
        if (!mounted || token != _speechToken || !_readAloud) return;
      }
      await _voice.invokeMethod<void>(next ? 'nextVoice' : 'speak', text);
    } on PlatformException catch (error) {
      if (!mounted) return;
      notice(error.code == 'voice'
          ? 'Install an offline English voice in Android text-to-speech settings.'
          : 'Speech unavailable. Check Android text-to-speech settings.');
    } on MissingPluginException {
      if (!mounted) return;
      notice('Speech is unavailable on this device.');
    }
  }

  void _toggleSpeech() {
    setState(() => _readAloud = !_readAloud);
    _saveSpeechPreference();
    if (_readAloud) {
      _speak('I’ll read my replies aloud.');
    } else {
      _stopSpeech();
    }
  }

  bool _voiceAccepted = false;

  Future<void> dictate() async {
    if (busy || failed) return;
    if (_readAloud) _stopSpeech();
    if (!_voiceAccepted) {
      final accepted = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('Use voice input?'),
          content: const Text(
            'Your Android speech service may send audio online, even when '
            'Crew requests offline recognition. Crew receives text for you '
            'to review before sending.\n\nTry “Schedule a walk tomorrow at 7 AM”.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('Start speaking'),
            ),
          ],
        ),
      );
      if (!mounted || accepted != true || busy || failed) return;
      _voiceAccepted = true;
    }
    focus.unfocus();
    setState(() => busy = true);
    try {
      final spoken = await _voice.invokeMethod<String>('dictate');
      if (!mounted || spoken == null) return;
      // Android may transcribe "7 PM" as "7 p.m.".
      final words = spoken.trim().replaceAllMapped(
        RegExp(r'(\d)\s*([ap])\.\s*m\.?\b\.?', caseSensitive: false),
        (m) => '${m[1]} ${m[2]}m',
      );
      if (words.isEmpty) {
        notice('No speech detected. Try again or type a message.');
        return;
      }
      final draft = input.text.trimRight();
      final text = draft.isEmpty ? words : '$draft $words';
      input.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
    } on PlatformException catch (error) {
      notice(switch (error.code) {
        'unavailable' => 'No Android speech service found. You can still type.',
        'denied' => 'Check microphone access for your Android speech service.',
        _ => 'Voice input failed. Try again or type a message.',
      });
    } on MissingPluginException {
      notice('Voice input is unavailable on this device.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Activity? active;

  DayRequest? request;
  MessageRow? repeatRow;
  String previousInput = '';

  void finishMode() {
    request = null;
    repeatRow = null;
    input.text = previousInput;
    previousInput = '';
  }

  Future<void> chooseRepeat(MessageRow row, String choice, [String? spec]) async {
    if (busy) return;
    if (choice == 'custom' && spec == null) {
      previousInput = input.text.trim().toLowerCase() == 'custom' ? '' : input.text;
      input.clear();
      setState(() => repeatRow = row);
      focus.requestFocus();
      return;
    }
    setState(() => busy = true);
    try {
      final item = await store.offered(row);
      if (!mounted) return;
      var time = TimeOfDay.fromDateTime(item.start);
      var duration = (item.elapsed(DateTime.now()).inSeconds / 60).ceil().clamp(1, 1440).toInt();
      final days = <int>{};
      if (spec != null) {
        final parsed = CrewLanguage.repeatSpec(spec, duration);
        days.addAll(parsed.days);
        duration = parsed.duration;
        time = TimeOfDay(hour: parsed.minute ~/ 60, minute: parsed.minute % 60);
      }
      final updated = await store.repeatActivity(row, item, choice,
          minute: time.hour * 60 + time.minute, duration: duration, weekdays: days);
      if (!mounted) return;
      setState(() {
        if (spec != null) finishMode();
        final i = messages.indexWhere((m) => m['id'] == row['id']);
        if (i >= 0) messages[i] = updated;
      });
      if (choice != 'later' && choice != 'never') reminderFeedback();
      _speak(updated['decision'] as String);
    } on FormatException catch (error) {
      notice(error.message);
    } catch (_) {
      notice('Could not save that choice. Your activity is still logged.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget repeatChoices(MessageRow row, bool enabled) => Wrap(
    spacing: 6,
    children: [
      for (final option in const {
        'daily': 'Daily', 'weekdays': 'Weekdays', 'custom': 'Choose days & time',
        'later': 'Just today', 'never': 'Don’t ask again',
      }.entries)
        ActionChip(
          label: Text(option.value),
          onPressed: enabled ? () => chooseRepeat(row, option.key) : null,
        ),
    ],
  );

  Widget activityControls(bool locked) {
    final timer = active;
    if (timer == null) return const SizedBox.shrink();
    return Material(
      color: Theme.of(context).colorScheme.primaryContainer,
      child: Row(children: [
        const SizedBox(width: 12),
        Expanded(child: StreamBuilder<int>(
          stream: timer.running ? Stream.periodic(const Duration(seconds:1), (n) => n) : null,
          builder: (_, snapshot) {
            final elapsed = timer.elapsed(DateTime.now());
            final clock = elapsed.toString().split('.').first;
            return Text('${timer.title}\n$clock${timer.running ? "" : " · paused"}',
              maxLines: 2, overflow: TextOverflow.ellipsis);
          },
        )),
        TextButton(
          onPressed: locked ? null : () => send(timer.running ? 'Pause' : 'Resume'),
          child: Text(timer.running ? 'Pause' : 'Resume'),
        ),
        TextButton(onPressed: locked ? null : () => send('Done'), child: const Text('Done')),
      ]),
    );
  }

  Future<void> chooseActivity(MessageRow row, String choice, {String? enteredTime}) async {
    if (busy || failed) return;
    setState(() => busy = true);
    try {
      final reply = await store.chooseActivity(row, choice, enteredTime: enteredTime);
      if (!mounted) return;
      if (enteredTime != null) input.clear();
      await load();
      if (mounted) {
        _speak(reply);
        if (choice == 'earlier') focus.requestFocus();
      }
    } on FormatException catch (error) {
      notice(error.message);
    } catch (_) {
      notice('Could not save that choice. Please retry.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget activityChoices(MessageRow row, bool enabled) {
    final draft = row['draft'] as String;
    final choices = draft.startsWith('activity-choice:')
        ? <String, String>{'done': 'Done', if (active == null) 'start': 'Start timer'}
        : draft.startsWith('activity-time:')
            ? <String, String>{'now': 'Now', 'earlier': 'Earlier time'}
            : <String, String>{};
    return Wrap(spacing: 6, children: [
      if (draft.startsWith('activity-choice:')) ...[
        ActionChip(label: const Text('Goals'), onPressed: !enabled ? null : () {
          if (input.text.isNotEmpty) {
            notice('Send or clear your draft first.');
            return;
          }
          fillCommand('/goal ${draft.substring("activity-choice:".length)} ');
        }),
        for (final entry in const {'Idea':'idea','Note':'note','Log':'done'}.entries)
          ActionChip(label: Text(entry.key), onPressed: enabled ? () => chooseActivity(row, entry.value) : null),
      ],
      for (final option in choices.entries)
        ActionChip(label: Text(option.value),
            onPressed: enabled ? () => chooseActivity(row, option.key) : null),
      ActionChip(label: const Text('Cancel'),
          onPressed: enabled ? () => chooseActivity(row, 'cancel') : null),
    ]);
  }

  bool get pendingTime {
    final turn = latestTurn;
    return turn != null && turn['decision'] == null &&
        '${turn['draft']}'.startsWith('activity-earlier:');
  }

  bool get commandsAvailable => request == null && repeatRow == null && !pendingTime;

  void fillCommand(String text) {
    input.value = TextEditingValue(text: text,
        selection: TextSelection.collapsed(offset: text.length));
    focus.requestFocus();
  }

  void pickCommand(SlashCommand spec) {
    if (busy || failed) return;
    fillCommand('/${spec.name}${spec.argument == Argument.none ? "" : " "}');
    if (spec.opensPanel) send();
  }

  Future<void> commandPanel(String name) async {
    if (name == 'help') {
      fillCommand('/');
      return;
    }
    input.clear();
    focus.unfocus();
    if (name == 'calendar') return openDay();
    if (ScheduleBook.filters.containsKey(name)) return editSchedule(filter:name);
    if (name == 'goals') {
      if (_readAloud) _stopSpeech();
      final draft = await showModalBottomSheet<String>(
        context: context, isScrollControlled: true, useSafeArea: true,
        showDragHandle: true, builder: (_) => GoalSheet(store: store),
      );
      if (mounted && draft != null) fillCommand(draft);
      return;
    }
    if (!Reminders.supported) {
      notice('This command needs the Android app.');
      return;
    }
    if (_readAloud) _stopSpeech();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20,0,20,20),
          child: name == 'gemma'
              ? const GemmaSettings(initiallyExpanded: true)
              : StatefulBuilder(builder: (context, repaint) => Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Read chat replies aloud'),
                      value: _readAloud,
                      onChanged: (_) {
                        _toggleSpeech();
                        repaint(() {});
                      },
                    ),
                    const Divider(),
                    const ReminderSettings(),
                  ],
                )),
        ),
      ),
    );
  }

  Future<void> send([String? quick, bool consume = false]) async {
    final text = quick ?? input.text.trim();
    if (text.isEmpty || busy) return;
    if (quick == null && text.startsWith('/')) {
      if (!commandsAvailable) {
        notice('Finish or cancel the current entry before using commands.');
        return;
      }
      if (text == '/') {
        fillCommand('/');
        return;
      }
      try {
        final slash = SlashRegistry.shared.parse(text)!;
        if (slash.spec.opensPanel) return commandPanel(slash.name);
      } on FormatException catch (error) {
        notice(error.message);
        return;
      }
    }
    if (quick == null && repeatRow != null) {
      await chooseRepeat(repeatRow!, 'custom', text);
      return;
    }
    final mode = quick == null ? request : null;
    final latest = latestTurn;
    if (quick == null && mode == null && latest != null) {
      final draft = latest['draft'] as String?;
      if (latest['decision'] == null && draft?.startsWith('activity-earlier:') == true) {
        await chooseActivity(latest, text.toLowerCase() == 'cancel' ? 'cancel' : 'time', enteredTime: text);
        return;
      }
    }
    final response = text.trim().toLowerCase().replaceFirst(RegExp(r'[.!?]+$'), '').replaceAll('’', "'");
    final choice = const {
      'daily': 'daily', 'every day': 'daily', 'repeat daily': 'daily',
      'weekdays': 'weekdays', 'just today': 'later', 'no': 'later',
      "don't ask again": 'never', 'custom': 'custom',
    }[response];
    if (mode == null && choice != null && latest != null) {
      if (latest['decision'] == null && '${latest['draft']}'.startsWith('activity:')) {
        await chooseRepeat(latest, choice);
        if (mounted && latestTurn?['decision'] != null) {
          input.clear();
        }
        return;
      }
    }
    setState(() => busy = true);
    try {
      final reply = await store.send(text, selected: mode?.date, original: mode?.original);
      if (!mounted) return;
      if (mode != null) {
        finishMode();
      } else if (quick == null || consume) {
        input.clear();
      }
      await load();
      if (mounted) _speak(reply);
    } on FormatException catch (e) {
      notice(e.message);
    } catch (_) {
      notice('Message could not be saved. Please retry.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void reminderFeedback() {
    if (!Reminders.supported || widget.store != null) return;
    final status = Reminders.status.value;
    // The permission card has its own actions and respects today's dismissal.
    if (status != null && status.enabled) return;
    final warning = status == null ? 'Could not set an alarm.' : status.warning;
    if (warning == null) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text('Saved. $warning'),
        action: SnackBarAction(label: 'Settings', onPressed: () {
          if (mounted) context.push('/settings');
        }),
      ));
  }

  Future<void> editSchedule({MessageRow? row,String filter='schedules'}) async {
    if(busy || failed) return;
    if(!commandsAvailable){
      notice('Finish or cancel the current entry first.');
      return;
    }
    if(_readAloud) _stopSpeech();
    focus.unfocus();
    setState(()=>busy=true);
    try {
      final draft=row!=null && row['decision']==null ? row : null;
      final payload=row?['draft'] as String?;
      final meta=payload!=null && payload.startsWith('{')?
          jsonDecode(payload) as Map<String,dynamic>:<String,dynamic>{};
      ScheduledItem? saved;
      CalendarRoutine source;
      DateTime date;
      if(draft!=null){
        source=CalendarRoutine.read(meta);
        date=source.effective;
      }else{
        final book=await store.schedules();
        if(!mounted) return;
        final ids=<String>{
          if(meta['series'] is String && meta['series']!='')meta['series'] as String,
          if(meta['ids'] is List)...List<String>.from(meta['ids'] as List),
        };
        final matches=book.list('schedules',DateTime.now()).where((s)=>ids.contains(s.rule.id)).toList();
        if(ids.isNotEmpty&&matches.isEmpty){
          notice('This schedule has ended or was removed.');
          return;
        }
        saved=matches.length==1?matches.single:await showModalBottomSheet<ScheduledItem>(
          context:context,showDragHandle:true,isScrollControlled:true,useSafeArea:true,
          builder:(_)=>SchedulesSheet(book,filter:filter,ids:ids,legacy:row!=null&&ids.isEmpty));
        if(!mounted||saved==null) return;
        source=saved.rule;
        date=saved.date;
      }
      final today=DateUtils.dateOnly(DateTime.now());
      final rule=await showDialog<CalendarRoutine>(context:context,builder:(_)=>
          ScheduleEditor(date.isBefore(today)?today:date,source,review:true));
      if(!mounted||rule==null) return;
      final revised=await store.reviewEdit(rule,draft:draft,saved:saved);
      if(!mounted) return;
      setState((){
        if(draft==null){
          messages.insert(0,revised);
        }else{
          final i=messages.indexWhere((m)=>m['id']==draft['id']);
          if(i>=0) messages[i]=revised;
        }
      });
      if(draft==null && scroll.hasClients) scroll.jumpTo(0);
      _speak(revised['body'] as String);
    }on FormatException catch(e){
      notice(e.message);
    }catch(_){
      notice('Could not open this edit. Check /schedules and try again.');
    }finally{
      if(mounted) setState(()=>busy=false);
    }
  }

  Widget editButton(MessageRow row)=>TextButton.icon(
    icon:const Icon(Icons.edit_outlined,size:17),
    label:const Text('Edit'),
    onPressed:busy||failed||!commandsAvailable?null:()=>editSchedule(row:row),
  );

  Future<void> decide(MessageRow row, bool save) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final changed = await store.decide(row, save);
      if (!mounted) return;
      if (save) reminderFeedback();
      _speak(save ? 'Saved to calendar.' : 'Cancelled.');
      setState(() {
        final i = messages.indexOf(row);
        if(i>=0) messages[i]=changed;
      });
    } on FormatException catch (e) {
      notice(e.message);
    } catch (_) {
      notice('Could not update the request. Please retry.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget avatar({double radius = 17}) => IconButton(
    tooltip: 'Hear Redscarf caw',
    padding: EdgeInsets.zero,
    onPressed: () async {
      await _stopSpeech();
      await SoundService().playCrowCaw();
    },
    icon: CircleAvatar(
      radius: radius,
      backgroundColor: const Color(0xffffe4ab),
      foregroundImage: const AssetImage('assets/images/captain_redscarf.webp'),
    ),
  );

  Future<void> openDay() async {
    if (_readAloud) _stopSpeech();
    final selection = await context.push<DayRequest>('/calendar');
    if (!mounted || selection == null) return;
    if (request == null && repeatRow == null) previousInput = input.text;
    setState(() {
      request = selection;
      repeatRow = null;
    });
    final rule = selection.original;
    input.text = rule == null ? '' : '${rule.title} at ${DateFormat('HH:mm').format(DateTime(2020,1,1,0,rule.minute))} for ${rule.duration} min';
    focus.requestFocus();
  }

  Widget welcome() {
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            avatar(radius: 44),
            const SizedBox(height: 16),
            Text(
              'Hey, I’m Redscarf! What should I call you?',
              textAlign: TextAlign.center,
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 10),
            FilledButton.tonalIcon(
              onPressed: () => fillCommand('/name '),
              icon: const Icon(Icons.waving_hand_outlined),
              label: const Text('Tell Redscarf my name'),
            ),
            const SizedBox(height: 10),
            const Text(
              'Or jump right in. Try “Start reading” or type / for commands.',
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Widget bubble(MessageRow row) {
    final colors = Theme.of(context).colorScheme;
    final mine = row['sender'] == 'me';
    final time = DateTime.fromMillisecondsSinceEpoch(row['sent'] as int);
    final fg = mine ? colors.onPrimaryContainer : colors.onSurface;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: mine
            ? MainAxisAlignment.end
            : MainAxisAlignment.start,
        children: [
          if (!mine) ...[avatar(), const SizedBox(width: 8)],
          Flexible(
            child: Container(
              constraints: const BoxConstraints(maxWidth: 510),
              decoration: BoxDecoration(
                color: mine
                    ? colors.primaryContainer
                    : colors.surfaceContainerHigh,
                borderRadius: BorderRadius.only(
                  topLeft: Radius.circular(mine ? 18 : 4),
                  topRight: Radius.circular(mine ? 4 : 18),
                  bottomLeft: const Radius.circular(18),
                  bottomRight: const Radius.circular(18),
                ),
              ),
              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 14),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SelectableText(
                    row['body'] as String,
                    style: TextStyle(color: fg, height: 1.35),
                  ),
                  if (row['draft'] != null)
                    if (row['decision'] != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          row['decision'] as String,
                          style: TextStyle(
                            color: colors.primary,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      )
                    else if ((row['draft'] as String).startsWith('activity-'))
                      activityChoices(row, !busy && !failed && request == null && repeatRow == null &&
                          latestTurn?['id'] == row['id'])
                    else if ((row['draft'] as String).startsWith('activity:'))
                      repeatChoices(row, !busy && request == null && repeatRow == null)
                    else
                      Wrap(
                        spacing: 6,
                        children: [
                          FilledButton.tonal(
                            onPressed: busy
                                ? null
                                : () => decide(row, true),
                            child: const Text('Confirm'),
                          ),
                          editButton(row),
                          TextButton(
                            onPressed: busy ? null : () => decide(row, false),
                            child: const Text('Cancel'),
                          ),
                        ],
                      ),
                  if (row['decision']=='Saved to calendar' || '${row['decision']}'.startsWith('Scheduled '))
                    editButton(row),
                  const SizedBox(height: 5),
                  Text(
                    (DateUtils.isSameDay(time, DateTime.now())
                            ? DateFormat.jm()
                            : DateFormat.yMMMd().add_jm())
                        .format(time),
                    style: TextStyle(
                      fontSize: 11,
                      color: fg.withValues(alpha: .73),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final locked = busy || failed;
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Redscarf',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        actions: [
          IconButton(tooltip:'Schedules',onPressed:locked?null:()=>editSchedule(),
            icon:const Icon(Icons.event_note_outlined)),
          IconButton(tooltip:'My Day', onPressed: locked ? null : openDay,
            icon: const Icon(Icons.calendar_month_outlined)),
          PopupMenuButton<String>(
            onSelected: (choice) async {
              if (choice == 'settings') {
                if (_readAloud) _stopSpeech();
                await context.push('/settings');
              } else if (choice == 'voice') {
                setState(() => _readAloud = true);
                 _saveSpeechPreference();
                 await _speak('', next:true);
              } else if (choice == 'call') {
                await _stopSpeech();
                await SoundService().playCrowCaw();
              } else {
                _toggleSpeech();
              }
            },
            itemBuilder: (_) => [
              if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) ...[
                PopupMenuItem(value:'read', child:Text(_readAloud ? 'Mute replies' : 'Read replies aloud')),
                const PopupMenuItem(value:'voice', child:Text('Try next Android voice')),
              ],
              const PopupMenuItem(value:'call', child:Text('Hear crow call')),
              const PopupMenuItem(value:'settings', child:Text('Settings')),
            ],
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 800),
            child: Column(
              children: [
                if (Reminders.supported && widget.store == null)
                  const ReminderPermissionCard(),
                activityControls(locked),
                if (busy && ModalRoute.isCurrentOf(context) == true)
                  const LinearProgressIndicator(minHeight: 2)
                else
                  const Divider(height: 2),
                Expanded(
                  child: Stack(fit: StackFit.expand, children: [
                  failed
                      ? Center(
                          child: TextButton(
                            onPressed: () => load(),
                            child: const Text('Retry loading chat'),
                          ),
                        )
                      : messages.isEmpty
                      ? (busy ? const SizedBox.shrink() : welcome())
                      : ListView.builder(
                          controller: scroll,
                          reverse: true,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          itemCount: messages.length + (more ? 1 : 0),
                          itemBuilder: (_, i) => i == messages.length
                              ? Center(
                                  child: TextButton(
                                    onPressed: busy
                                        ? null
                                        : () => load(older: true),
                                    child: const Text('Earlier messages'),
                                  ),
                                )
                              : KeyedSubtree(
                                  key: ValueKey(messages[i]['id']),
                                  child: bubble(messages[i]),
                                ),
                        ),
                  if (!locked && commandsAvailable)
                    SlashMenu(controller: input, onPick: pickCommand, onFill: fillCommand),
                  ]),
                ),
                if (!locked && commandsAvailable &&
                    !(latestTurn?['decision'] == null && '${latestTurn?['draft']}'.startsWith('activity-choice:')))
                  ChatPrompts(controller: input, onTap: (name) {
                    if (name == 'goals') {
                      commandPanel(name);
                    } else {
                      fillCommand('/$name ');
                    }
                  }),
                if (request != null || repeatRow != null)
                  Row(children: [
                    const SizedBox(width:16),
                    Expanded(child: Text(request == null ? 'Repeat · Mon, Wed, Fri at 7 pm' :
                      '${request!.original == null ? "Add" : "Edit series"} · ${DateFormat.yMMMEd().format(request!.date)}')),
                    IconButton(tooltip:'Cancel', onPressed: locked ? null : () => setState(finishMode),
                        icon:const Icon(Icons.close)),
                  ]),
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 6, 14, 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: input,
                          focusNode: focus,
                          readOnly: locked,
                          minLines: 1,
                          maxLines: 4,
                          textInputAction: TextInputAction.send,
                          onSubmitted: (_) => send(),
                          decoration: InputDecoration(
                            hintText: request != null ? 'Read at 7 pm' : repeatRow != null ? 'Days and time' : 'Message Redscarf',
                            prefixIcon: !commandsAvailable ? null : ValueListenableBuilder<TextEditingValue>(
                              valueListenable: input,
                              builder: (_, value, child) {
                                final open = value.text.trimLeft().startsWith('/');
                                return IconButton(
                                  tooltip: open ? 'Close commands' : 'Slash commands',
                                  onPressed: locked ? null : () {
                                    if (open) {
                                      fillCommand('');
                                    } else if (input.text.isEmpty) {
                                      fillCommand('/');
                                    } else {
                                      notice('Send or clear your draft first. Type / for commands.');
                                    }
                                  },
                                  icon: open ? const Icon(Icons.close) : const Text('/',
                                      style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                                );
                              },
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(24),
                            ),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 12,
                            ),
                          ),
                        ),
                      ),
                      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android)
                        IconButton(
                          tooltip: 'Dictate message',
                          onPressed: locked ? null : dictate,
                          icon: const Icon(Icons.mic_none_rounded),
                        ),
                      const SizedBox(width: 4),
                      IconButton.filled(
                        tooltip: 'Send',
                        onPressed: locked ? null : () => send(),
                        icon: const Icon(Icons.arrow_upward_rounded),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
