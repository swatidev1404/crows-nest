import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../providers/calendar_provider.dart';
import '../providers/theme_provider.dart';
import '../services/database_service.dart';

class DeviceBackup extends StatefulWidget {
  const DeviceBackup({super.key});

  @override
  State<DeviceBackup> createState() => _DeviceBackupState();
}

class _DeviceBackupState extends State<DeviceBackup> {
  static const files = MethodChannel('crows_nest/backup');
  bool busy = false;
  String? status;

  Future<void> run(bool save) async {
    if (busy) return;
    final calendar = context.read<CalendarProvider>();
    final theme = context.read<ThemeProvider>();
    setState(() {
      busy = true;
      status = null;
    });
    var restored = false;
    String? message;
    try {
      if (save) {
        final json = jsonEncode(await DatabaseService().exportAllDataAsJson());
        if (utf8.encode(json).length > 32 * 1024 * 1024) {
          message = 'This backup exceeds the 32 MB file limit.';
          return;
        }
        final stamp = DateTime.now().toIso8601String().split('.').first.replaceAll(':', '-');
        final result = await files.invokeMethod<String>('save', {
          'name': 'CrowsNest-$stamp.json',
          'data': json,
        });
        if (result == 'saved') message = 'Backup saved to the selected folder.';
      } else {
        final raw = await files.invokeMethod<String>('open');
        if (!mounted || raw == null) return;
        final input = jsonDecode(raw);
        final data = DatabaseService.checkedBackup(input);
        final date = DateTime.parse(input['exported_at'] as String).toLocal();
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Replace current data?'),
            content: Text(
              'Backup from ${date.toString().split(".").first}\n'
              '${data["app_settings"].length} settings, ${data["tasks"].length} tasks, '
              '${data["crew_goals"].length} goals, ${data["activities"].length} activities, ${data["crew_messages"].length} chat messages.\n\n'
              'This replaces all saved data, including routines and history. '
              'Changes since this backup will be lost. Only restore your own files.',
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Replace and restore')),
            ],
          ),
        );
        if (!mounted || confirmed != true) return;
        await DatabaseService().restoreBackup(input as Map<String, dynamic>);
        restored = true;
        if (!mounted) return;
        await Future.wait([calendar.reloadAfterRestore(), theme.reloadAfterRestore()]);
        message = 'Backup restored.';
      }
    } on FormatException {
      message = restored ? 'Restored. Reopen Crew to refresh.' : 'Invalid or incompatible backup. Nothing was replaced.';
    } on PlatformException {
      message = 'File access failed. Check the folder and the 32 MB limit.';
    } catch (_) {
      message = restored ? 'Restored. Reopen Crew to refresh.' :
          save ? 'Backup could not be saved.' : 'Restore failed. Nothing was replaced.';
    } finally {
      if (mounted) setState(() {
        status = message;
        busy = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return const SizedBox.shrink();
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('Choose a folder on this phone, such as Downloads. '
            'The JSON file includes private chats and settings and is not encrypted.'),
        const SizedBox(height: 8),
        FilledButton.icon(
          onPressed: busy ? null : () => run(true),
          icon: const Icon(Icons.save_alt),
          label: const Text('Save backup to phone'),
        ),
        OutlinedButton.icon(
          onPressed: busy ? null : () => run(false),
          icon: const Icon(Icons.restore),
          label: const Text('Restore from file'),
        ),
        if (busy) const LinearProgressIndicator(),
        if (status != null) Semantics(liveRegion: true, child: Text(status!)),
        const Divider(height: 24),
      ],
    );
  }
}
