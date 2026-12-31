import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import '../services/reminders.dart';

class ReminderSettings extends StatefulWidget {
  const ReminderSettings({super.key});

  @override
  State<ReminderSettings> createState() => _ReminderSettingsState();
}

class _ReminderSettingsState extends State<ReminderSettings>
    with WidgetsBindingObserver {
  ReminderStatus? status;
  bool busy = false;
  String? testResult;
  int generation = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    update();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) update();
  }

  Future<void> update({bool? enabled, bool? speak}) async {
    final request = ++generation;
    setState(() {
      busy = true;
      testResult = null;
    });
    final value = await Reminders.refresh(
      ask: enabled == true,
      enabled: enabled,
      speak: speak,
    );
    if (!mounted || request != generation) return;
    setState(() {
      status = value;
      busy = false;
    });
  }

  Future<void> testVoice() async {
    final request = ++generation;
    setState(() {
      busy = true;
      testResult = 'testing';
    });
    String? result;
    try {
      result = await Reminders.channel.invokeMethod<String>('testSpeech');
    } on PlatformException {
      result = 'error';
    } on MissingPluginException {
      result = 'error';
    }
    if (!mounted || request != generation) return;
    setState(() {
      busy = false;
      testResult = result ?? 'error';
    });
  }

  String explain(String code) => switch (code) {
    'off' => 'Turn on spoken reminders first.',
    'notifications' => 'Android notifications are blocked.',
    'dnd' => 'Do Not Disturb or an interruption filter is blocking speech.',
    'ringer' => 'Switch your phone from silent or vibrate to sound mode.',
    'channel' =>
      'Scheduled reminders are silent. Choose Alerting and select a sound.',
    'volume' => 'Turn up media volume, then test again.',
    'voice' =>
      'Install an offline English voice in Android text-to-speech settings.',
    'engine' => 'Android could not start its text-to-speech engine.',
    'timeout' =>
      'The speech engine took too long. Try a shorter reminder or another offline voice.',
    'stopped' => 'Playback was interrupted.',
    'testing' => 'Testing the reminder voice…',
    'done' =>
      'Android finished playback. If you heard nothing, check media volume and Bluetooth output.',
    _ =>
      'Speech failed. Check the Android text-to-speech engine and try again.',
  };

  @override
  Widget build(BuildContext context) {
    final value = status;
    if (value == null) {
      return ListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Scheduled reminders'),
        subtitle: Text(
          busy ? 'Checking…' : 'Could not check alarms. Tap to retry.',
        ),
        onTap: busy ? null : () => update(),
      );
    }
    final next = value.next;
    final active = value.enabled && value.allowed;
    final code =
        testResult ??
        (value.speechBlock.isNotEmpty ? value.speechBlock : value.lastSpeech);
    final previous = testResult == null && value.speechBlock.isEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Scheduled reminders'),
          subtitle: Text(
            active
                ? next == null
                      ? 'No upcoming reminders'
                      : 'Next: ${DateFormat.MMMd().add_jm().format(next)}'
                : value.warning!,
          ),
          value: value.enabled,
          onChanged: busy ? null : (v) => update(enabled: v),
        ),
        if (value.enabled && !value.allowed)
          TextButton(
            onPressed: () => _open(context, 'notifications'),
            child: const Text('Allow notifications'),
          ),
        if (active && !value.exact) ...[
          Text(value.warning!),
          TextButton(
            onPressed: () => _open(context, 'exact'),
            child: const Text('Allow precise timing'),
          ),
        ],
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Speak reminders aloud'),
          subtitle: const Text(
            'Reads task names even when locked. Uses media volume and an offline English voice. Silent mode, vibrate and Do Not Disturb mute speech.',
          ),
          value: value.speak,
          onChanged: busy || !active ? null : (v) => update(speak: v),
        ),
        if (active && value.speak) ...[
          if (code.isNotEmpty)
            Text("${previous ? 'Last reminder · ' : ''}${explain(code)}"),
          Wrap(
            children: [
              TextButton.icon(
                onPressed: busy ? null : testVoice,
                icon: const Icon(Icons.volume_up_outlined),
                label: const Text('Test reminder voice'),
              ),
              if (code == 'channel')
                TextButton(
                  onPressed: () => _open(context, 'channel'),
                  child: const Text('Reminder sound settings'),
                ),
              if (const {'engine', 'voice', 'error', 'timeout'}.contains(code))
                TextButton(
                  onPressed: () => _open(context, 'tts'),
                  child: const Text('Speech settings'),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

Future<void> _open(BuildContext context, String setting) async {
  try {
    await Reminders.channel.invokeMethod<void>(setting);
  } on PlatformException {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Open this app in Android Settings.')),
      );
    }
  }
}

/// This is a transient part of chat, never a message or a pending reply.
class ReminderPermissionCard extends StatelessWidget {
  const ReminderPermissionCard({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<ReminderStatus?>(
    valueListenable: Reminders.status,
    builder: (context, value, _) {
      final setting = value?.missingPermission;
      if (setting == null) return const SizedBox.shrink();
      final blocked = setting == 'notifications';
      final muted = setting == 'channel';
      return Card(
        color: Theme.of(context).colorScheme.secondaryContainer,
        child: Row(
          children: [
            Expanded(
              child: InkWell(
                onTap: () => _open(context, setting),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 9, 0, 9),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        blocked
                            ? 'I need notification access to remind you.'
                            : muted
                            ? 'Android muted reminder speech.'
                            : 'Your reminders may arrive late.',
                      ),
                      Text(
                        blocked
                            ? 'Allow notifications'
                            : muted
                            ? 'Reminder sound settings'
                            : 'Allow Alarms & reminders',
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          decoration: TextDecoration.underline,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            IconButton(
              tooltip: 'Dismiss for today',
              onPressed: () => Reminders.refresh(dismiss: true),
              icon: const Icon(Icons.close),
            ),
          ],
        ),
      );
    },
  );
}
