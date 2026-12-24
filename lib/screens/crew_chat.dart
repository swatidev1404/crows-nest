import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../services/crew_store.dart';

extension _Appearance on Member {
  IconData get icon => switch (this) {
    Member.scheduler => Icons.event_note_rounded,
    Member.coach => Icons.directions_run_rounded,
    Member.tutor => Icons.school_outlined,
    Member.finance => Icons.account_balance_wallet_outlined,
  };
  Color get tint => switch (this) {
    Member.scheduler => const Color(0xff2855a3),
    Member.coach => const Color(0xff087562),
    Member.tutor => const Color(0xff744593),
    Member.finance => const Color(0xff9c441c),
  };
}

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
  final drafts = <Member?, String>{};
  Map<Member, CrewMode> modes = {};
  Member? filter;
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
      final settings = modes.isEmpty ? await store.modes() : modes;
      final rows = await store.page(
        filter,
        before: older ? messages.last['id'] as int : null,
      );
      if (!mounted || token != generation) return;
      setState(() {
        modes = settings;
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

  void select(Member? next) {
    if (busy || filter == next) return;
    drafts[filter] = input.text;
    input.text = drafts[next] ?? '';
    setState(() {
      filter = next;
      messages.clear();
      more = false;
    });
    load();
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
      _speak('I will read new Crew replies aloud.');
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

  Future<void> send() async {
    final text = input.text.trim();
    if (text.isEmpty || busy) return;
    setState(() => busy = true);
    try {
      final replies = await store.send(text, filter, modes);
      if (!mounted) return;
      input.clear();
      drafts.remove(filter);
      await load();
      if (mounted && replies.isNotEmpty) _speak(replies.join('\n'));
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

  Future<void> manage() async {
    final values = Map<Member, CrewMode>.of(modes);
    final apply = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, redraw) => SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Manage crew', style: Theme.of(ctx).textTheme.titleLarge),
                const SizedBox(height: 8),
                const Text(
                  'Muted members reply only when selected or mentioned. Removing a member hides their icon and keeps past messages. Choose Active to add them back.',
                ),
                for (final m in Member.values)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: avatar(m),
                    title: Text(m.label),
                    subtitle: m == Member.scheduler ? const Text('Scheduler') : null,
                    trailing: DropdownButton<CrewMode>(
                      value: values[m],
                      items: [
                        for (final v in CrewMode.values)
                          DropdownMenuItem(
                            value: v,
                            child: Text(switch (v) {
                              CrewMode.active => 'Active',
                              CrewMode.mentionsOnly => 'Muted',
                              CrewMode.paused => 'Paused',
                              CrewMode.removed => 'Removed',
                            }),
                          ),
                      ],
                      onChanged: (v) {
                        if (v != null) redraw(() => values[m] = v);
                      },
                    ),
                  ),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('Save'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (!mounted || apply != true) return;
    setState(() => busy = true);
    try {
      await store.update(values);
      if (!mounted) return;
      setState(() {
        modes = values;
        busy = false;
      });
      if (values[filter] == CrewMode.removed) select(null);
    } catch (_) {
      if (mounted) setState(() => busy = false);
      notice('Could not save crew preferences.');
    }
  }

  Widget avatar(Member m, {double radius = 17}) => CircleAvatar(
    radius: radius,
    backgroundColor: m.tint,
    foregroundColor: Colors.white,
    foregroundImage: m == Member.scheduler
        ? const AssetImage('assets/images/captain_redscarf.webp')
        : null,
    child: Icon(m.icon, size: radius * 1.2),
  );

  Widget people() {
    final colors = Theme.of(context).colorScheme;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      child: Row(
        children: [
          for (final m in <Member?>[
            null,
            ...Member.values.where((v) => modes[v] != CrewMode.removed),
          ])
            Padding(
              padding: const EdgeInsets.only(right: 9),
              child: Semantics(
                selected: filter == m,
                button: true,
                child: Material(
                  color: filter == m
                      ? colors.secondaryContainer
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(18),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(18),
                    onTap: () => select(m),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 8,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (m == null)
                            CircleAvatar(
                              radius: 17,
                              backgroundColor: colors.primary,
                              foregroundColor: colors.onPrimary,
                              child: const Icon(Icons.groups_rounded),
                            )
                          else
                            avatar(m),
                          const SizedBox(height: 5),
                          Text(
                            m?.handle ?? 'All',
                            style: TextStyle(
                              fontSize: 12,
                              color: filter == m
                                  ? colors.onSecondaryContainer
                                  : colors.onSurface,
                              fontWeight: filter == m
                                  ? FontWeight.bold
                                  : FontWeight.normal,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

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
    final captain = filter == Member.scheduler &&
        modes[Member.scheduler] != CrewMode.paused;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              captain
                  ? 'Captain Redscarf here, skipper!'
                  : filter == null ? 'Your crew is here' : 'With ${filter!.label}',
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              captain
                  ? 'I handle your schedule. Tell me what’s on deck or ask “What do I have tomorrow?”'
                  : filter == null
                  ? 'Tap a member to see your messages together. Choose All to return to the group.'
                  : 'Only your exchanges with ${filter!.label} appear here. Choose All to see the group.',
            ),
            const SizedBox(height: 18),
            for (final m in Member.values)
              if ((filter == null || filter == m) &&
                  modes[m] != CrewMode.removed &&
                  modes[m] != CrewMode.paused)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: avatar(m),
                  title: Text(m.example),
                  trailing: const Icon(Icons.north_west_rounded, size: 17),
                  onTap: () => example(
                    filter == null && modes[m] == CrewMode.mentionsOnly
                        ? '@${m.handle} ${m.example}'
                        : m.example,
                  ),
                ),
            const SizedBox(height: 10),
            Text(
              'Local commands only. Tap an example to edit it before sending.',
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
    final member = mine ? null : Member.values.byName(row['sender'] as String);
    final time = DateTime.fromMillisecondsSinceEpoch(row['sent'] as int);
    final fg = mine ? colors.onPrimaryContainer : colors.onSurface;
    final canAnswer =
        member != null &&
        modes[member] != CrewMode.removed &&
        modes[member] != CrewMode.paused;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: mine
            ? MainAxisAlignment.end
            : MainAxisAlignment.start,
        children: [
          if (member != null) ...[
            IconButton(
              tooltip: 'Filter by ${member.label}',
              onPressed: modes[member] == CrewMode.removed
                  ? null
                  : () => select(member),
              icon: avatar(member),
              padding: EdgeInsets.zero,
            ),
            const SizedBox(width: 4),
          ],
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
                    mine ? 'You · ${row["audience"]}' : member!.label,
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
                    else
                      Wrap(
                        spacing: 6,
                        children: [
                          FilledButton.tonal(
                            onPressed: busy || !canAnswer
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
    final paused = modes[filter] == CrewMode.paused;
    final locked = busy || failed || paused;
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Crew',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        actions: [
          if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android)
            IconButton(
              tooltip: _readAloud ? 'Mute Crew' : 'Read new replies aloud',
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
          IconButton(
            tooltip: 'Manage crew',
            onPressed: busy || failed ? null : manage,
            icon: const Icon(Icons.tune_rounded),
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
                people(),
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
                if (paused)
                  TextButton(
                    onPressed: manage,
                    child: const Text('Paused · Manage crew'),
                  )
                else if (messages.isNotEmpty)
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: Row(
                      children: [
                        for (final text in [
                          if (filter == null ||
                              filter == Member.scheduler ||
                              filter == Member.coach) ...[
                            'Today',
                            'Tomorrow',
                            'Yesterday',
                          ],
                          if (filter != null)
                            filter!.example
                          else ...[
                            for (final m in Member.values)
                              if (modes[m] == CrewMode.active) m.example,
                          ],
                        ])
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ActionChip(
                              label: Text(text),
                              onPressed: locked ? null : () => example(text),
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
                            hintText: filter == null
                                ? 'Message crew or @mention'
                                : 'Message ${filter!.handle}',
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
                        onPressed: locked ? null : send,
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
