import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../services/reminders.dart';
import 'reminder_settings.dart';
import '../providers/theme_provider.dart';
import 'device_backup.dart';
import '../services/gemma_planner.dart';
import 'gemma_settings.dart';
import '../services/voice_cache.dart';
import 'export_import_dialog.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  static const names = {
    AppThemeMode.nordicLight: 'Light',
    AppThemeMode.oceanicDark: 'Dark',
    AppThemeMode.cyberTwilight: 'Violet',
    AppThemeMode.crimsonCorsair: 'Crimson',
    AppThemeMode.emeraldAbyss: 'Emerald',
    AppThemeMode.goldenDune: 'Gold',
    AppThemeMode.autoChronometer: 'Rotate every two hours',
    AppThemeMode.solarCircadian: 'Follow time of day',
  };

  @override
  Widget build(BuildContext context) {
    final theme = context.watch<ThemeProvider>();
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: SafeArea(child: Center(child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: ListView(padding: const EdgeInsets.all(20), children: [
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Appearance'),
            subtitle: Text(names[theme.currentThemeMode]!),
            trailing: const Icon(Icons.chevron_right),
            onTap: () async {
              final mode = await showModalBottomSheet<AppThemeMode>(
                context: context,
                builder: (ctx) => SafeArea(child: ListView(shrinkWrap: true, children: [
                  for (final option in names.entries)
                    ListTile(
                      title: Text(option.value),
                      trailing: theme.currentThemeMode == option.key ? const Icon(Icons.check) : null,
                      onTap: () => Navigator.pop(ctx, option.key),
                    ),
                ])),
              );
              if (mode != null && context.mounted) theme.setTheme(mode);
            },
          ),
          const Divider(),
          if (GemmaPlanner.supported) const GemmaSettings(),
          const _VoiceStorage(),
          if (Reminders.supported) const ReminderSettings(),
          const ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: Text('Day Context'),
            children: [
              Text('Tell Redscarf what differs by day. Use your own labels in chat, for example:\n\n'
                  'Context Work: WFH weekdays\n'
                  'Context Work: Office tomorrow\n'
                  'Context School: Holiday from 2027-05-15 to 2027-06-30\n\n'
                  'See the result in My day. Say “Clear context Work tomorrow” to remove an override. '
                  'Context stays on your device and is included in backups.'),
              SizedBox(height: 16),
            ],
          ),
          const SizedBox(height: 20),
          Text('Backup & restore', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 12),
          const DeviceBackup(),
          TextButton(
            onPressed: () => showDialog<void>(context: context, builder: (_) => const ExportImportDialog()),
            child: const Text('Advanced clipboard backup'),
          ),
        ]),
      ))),
    );
  }
}

class _VoiceStorage extends StatefulWidget {
  const _VoiceStorage();
  @override
  State<_VoiceStorage> createState() => _VoiceStorageState();
}

class _VoiceStorageState extends State<_VoiceStorage> {
  VoiceCache? cache;
  bool busy = false;
  String? error;
  @override
  void initState() {
    super.initState();
    change('load');
  }

  Future<void> change(String action) async {
    if (busy) return;
    setState(() { busy = true; error = null; });
    try {
      final storage = cache ??= await VoiceCache.open();
      if (action == 'clear') storage.clear();
      if (action == 'download') await storage.download();
    } catch (_) {
      error = 'Could not update recordings. Your built-in lines still work.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ExpansionTile(
    tilePadding: EdgeInsets.zero,
    title: const Text('Redscarf’s voice'),
    subtitle: Text('8 built in · ${cache?.count ?? 0} downloaded · 30 MB limit'),
    children: [
      const Text('Redscarf uses recordings for common actions. Android reads other replies. '
        'Optional lines come from GitHub. No chat content is sent. '
        'Older, rarely used downloads are removed first when space runs low.'),
      if (busy) const LinearProgressIndicator(),
      if (error != null) Text(error!),
      Wrap(children: [
        if (cache?.count != VoiceCache.extras.length)
          TextButton(onPressed: busy ? null : () => change('download'),
            child: const Text('Download extra lines (24 KB)')),
        if ((cache?.count ?? 0) > 0)
          TextButton(onPressed: busy ? null : () => change('clear'),
            child: Text('Clear downloads (${(cache!.bytes / 1000).ceil()} KB)')),
      ]),
    ],
  );
}
