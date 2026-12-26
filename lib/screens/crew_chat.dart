import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import 'package:provider/provider.dart';
import '../providers/calendar_provider.dart';
import '../services/activity_log.dart';
import '../services/crew_language.dart';
import '../services/crew_store.dart';

class CrewChat extends StatefulWidget {
  const CrewChat({super.key});
  @override
  State<CrewChat> createState() => _CrewChatState();
}

class _CrewChatState extends State<CrewChat> {
  final store = CrewStore();
  final input = TextEditingController();
  final focus = FocusNode();
  final scroll = ScrollController();
  final messages = <MessageRow>[];
  bool busy = false, failed = false, more = false;
  int generation = 0;

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    if (_readAloud) _stopSpeech();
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
      if (mounted && token == generation) setState(() => busy = false);
    }
  }

  static const _voice = MethodChannel('crows_nest/voice');
  bool _readAloud = false;

  Future<void> _stopSpeech() async {
    try {
      await _voice.invokeMethod<void>('stop');
    } on PlatformException {
      // Stopping is best effort during activity teardown.
    } on MissingPluginException {
      // The activity has already detached.
    }
  }

  Future<void> _speak(String text) async {
    if (!mounted || !_readAloud || ModalRoute.of(context)?.isCurrent != true ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) return;
    try {
      await _voice.invokeMethod<void>('speak', text);
    } on PlatformException catch (error) {
      if (!mounted) return;
      setState(() => _readAloud = false);
      notice(error.code == 'voice'
          ? 'Install an offline English voice in Android text-to-speech settings.'
          : 'Speech unavailable. Check Android text-to-speech settings.');
    } on MissingPluginException {
      if (!mounted) return;
      setState(() => _readAloud = false);
      notice('Speech is unavailable on this device.');
    }
  }

  void _toggleSpeech() {
    setState(() => _readAloud = !_readAloud);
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

  Future<void> chooseRepeat(MessageRow row, String choice) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final item = await store.offered(row);
      if (!mounted) return;
      var time = TimeOfDay.fromDateTime(item.start);
      var duration = (item.elapsed(DateTime.now()).inSeconds / 60).ceil().clamp(1, 1440).toInt();
      final days = <int>{};
      if (choice == 'custom') {
        days.add(item.start.weekday);
        final accepted = await showDialog<bool>(
          context: context,
          builder: (ctx) => StatefulBuilder(
            builder: (ctx, redraw) => AlertDialog(
              title: Text('Repeat ${item.title}'),
              content: SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Text('Choose days each week. Starts after today.'),
                  Wrap(spacing: 6, children: [
                    for (var i = 1; i <= 7; i++)
                      FilterChip(
                        label: Text(DateFormat.E().format(DateTime(2024, 1, i))),
                        selected: days.contains(i),
                        onSelected: (on) => redraw(() {
                          if (on) { days.add(i); } else { days.remove(i); }
                        }),
                      ),
                  ]),
                  TextButton.icon(
                    icon: const Icon(Icons.schedule),
                    label: Text(time.format(ctx)),
                    onPressed: () async {
                      final next = await showTimePicker(context: ctx, initialTime: time);
                      if (ctx.mounted && next != null) redraw(() => time = next);
                    },
                  ),
                  if (!item.instant)
                    TextFormField(
                      initialValue: duration.toString(),
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Minutes'),
                      onChanged: (v) => redraw(() => duration = int.tryParse(v) ?? 0),
                    ),
                  if (time.hour * 60 + time.minute + duration > 1440 || duration <= 0)
                    const Text('Choose a duration that fits before midnight.'),
                ]),
              ),
              actions: [
                TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Back')),
                FilledButton(
                  onPressed: days.isEmpty || duration <= 0 ||
                          time.hour * 60 + time.minute + duration > 1440
                      ? null : () => Navigator.pop(ctx, true),
                  child: const Text('Save routine'),
                ),
              ],
            ),
          ),
        );
        if (accepted != true || !mounted) return;
      }
      final label = await store.repeatActivity(row, item, choice,
          minute: time.hour * 60 + time.minute, duration: duration, weekdays: days);
      if (!mounted) return;
      setState(() {
        final i = messages.indexOf(row);
        if (i >= 0) messages[i] = {...row, 'decision': label};
      });
      _speak(label);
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
      color: Theme.of(context).colorScheme.secondaryContainer,
      child: Row(children: [
        const SizedBox(width: 12),
        Expanded(child: Text(
          '${timer.title} · ${timer.running ? "since ${DateFormat.jm().format(DateTime.fromMillisecondsSinceEpoch(timer.spans.last.first))}" : "paused"}',
          maxLines: 1, overflow: TextOverflow.ellipsis,
        )),
        TextButton(
          onPressed: locked ? null : () => send(timer.running ? 'Pause' : 'Resume'),
          child: Text(timer.running ? 'Pause' : 'Resume'),
        ),
        TextButton(onPressed: locked ? null : () => send('Done'), child: const Text('Done')),
      ]),
    );
  }

  Future<void> send([String? quick, bool consume = false]) async {
    final text = quick ?? input.text.trim();
    if (text.isEmpty || busy) return;
    final response = text.trim().toLowerCase().replaceFirst(RegExp(r'[.!?]+$'), '').replaceAll('’', "'");
    final choice = const {
      'daily': 'daily', 'every day': 'daily', 'repeat daily': 'daily',
      'weekdays': 'weekdays', 'just today': 'later', 'no': 'later',
      "don't ask again": 'never', 'custom': 'custom',
    }[response];
    if (choice != null && messages.isNotEmpty) {
      final latest = messages.first;
      if (latest['decision'] == null && '${latest['draft']}'.startsWith('activity:')) {
        await chooseRepeat(latest, choice);
        if (mounted && messages.isNotEmpty && messages.first['decision'] != null) {
          input.clear();
        }
        return;
      }
    }
    setState(() => busy = true);
    try {
      final reply = await store.send(text);
      if (!mounted) return;
      if (quick == null || consume) {
        input.clear();
      }
      if (quick != null || text.contains('@') || ActivityCommand.parse(text) != null) {
        try {
          await context.read<CalendarProvider>().refreshActivities();
        } catch (_) {
          notice('Chat saved. Reopen the timeline to refresh it.');
        }
        if (!mounted) return;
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

  Future<void> decide(MessageRow row, bool save) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await store.decide(row, save);
      if (!mounted) return;
      _speak(save ? 'Saved to calendar.' : 'Cancelled.');
      setState(() {
        final i = messages.indexOf(row);
        messages[i] = {
          ...row,
          'decision': save ? 'Saved to calendar' : 'Cancelled',
        };
      });
    } on FormatException catch (e) {
      notice(e.message);
    } catch (_) {
      notice('Could not update the request. Please retry.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget avatar({double radius = 17}) => CircleAvatar(
    radius: radius,
    backgroundColor: const Color(0xffffe4ab),
    foregroundImage: const AssetImage('assets/images/captain_redscarf.webp'),
  );

  void example(String text) {
    if (busy) return;
    input.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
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
              'What are we doing now?',
              textAlign: TextAlign.center,
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 10),
            const Text(
              'Tell me what you just did, or start a timer.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              children: [
                for (final phrase in ['Drank water', 'Start reading', 'Spent an hour writing'])
                  ActionChip(label: Text(phrase), onPressed: () => example(phrase)),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              'Tap an example to edit it before sending.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall,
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
                  Text(
                    mine ? 'You' : captainName,
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                      color: mine ? fg : colors.primary,
                    ),
                  ),
                  const SizedBox(height: 4),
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
                    else if ((row['draft'] as String).startsWith('activity:'))
                      repeatChoices(row, !busy)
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
                          TextButton(
                            onPressed: busy ? null : () => decide(row, false),
                            child: const Text('Cancel'),
                          ),
                        ],
                      ),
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
          captainName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        actions: [
          if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android)
            IconButton(
              tooltip: _readAloud ? 'Mute replies' : 'Read new replies aloud',
              onPressed: _toggleSpeech,
              icon: Icon(_readAloud ? Icons.volume_up_rounded : Icons.volume_off_outlined),
            ),
          IconButton(
            tooltip: 'Calendar',
            onPressed: () { if (_readAloud) _stopSpeech(); context.push('/calendar'); },
            icon: const Icon(Icons.calendar_month_outlined),
          ),
          IconButton(
            tooltip: 'Timeline',
            onPressed: () { if (_readAloud) _stopSpeech(); context.push('/timeline'); },
            icon: const Icon(Icons.view_timeline_outlined),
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
                activityControls(locked),
                if (busy)
                  const LinearProgressIndicator(minHeight: 2)
                else
                  const Divider(height: 2),
                Expanded(
                  child: failed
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
                ),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: Row(
                      children: [
                          ValueListenableBuilder<TextEditingValue>(
                            valueListenable: input,
                            builder: (_, value, child) {
                              final name = value.text.trim();
                              if (name.isEmpty || name.startsWith('@') ||
                                  ActivityCommand.parse(name) != null ||
                                  CrewLanguage.parse(name, DateTime.now()) != null ||
                                  CrewLanguage.agenda(name) != null) {
                                return const SizedBox.shrink();
                              }
                              return Row(children: [
                                ActionChip(
                                  label: const Text('✓ Done now'),
                                  onPressed: locked ? null : () => send('Log $name', true),
                                ),
                                const SizedBox(width: 8),
                                if (active == null)
                                  ActionChip(
                                    label: const Text('▶ Start timer'),
                                    onPressed: locked ? null : () => send('Start $name', true),
                                  ),
                                const SizedBox(width: 8),
                              ]);
                            },
                          ),
                        for (final text in const [
                          'Log …', 'Start …', 'Today', 'Tomorrow', 'Yesterday',
                          scheduleExample,
                        ])
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ActionChip(
                              label: Text(text),
                              onPressed: locked ? null : () => example(text.replaceFirst('…', '')),
                            ),
                          ),
                      ],
                    ),
                  ),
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
                            hintText: 'Message Redscarf',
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
