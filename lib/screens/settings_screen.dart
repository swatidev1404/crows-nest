import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/theme_provider.dart';
import 'device_backup.dart';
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
