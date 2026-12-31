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
    setState(() => busy = true);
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
            'Reads task names even when locked. Uses an offline English voice. Silent mode and Do Not Disturb mute speech.',
          ),
          value: value.speak,
          onChanged: busy || !active ? null : (v) => update(speak: v),
        ),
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
                            : 'Your reminders may arrive late.',
                      ),
                      Text(
                        blocked
                            ? 'Allow notifications'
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
