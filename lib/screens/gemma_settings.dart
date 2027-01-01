import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/gemma_planner.dart';

class GemmaSettings extends StatefulWidget {
  final bool initiallyExpanded;
  const GemmaSettings({super.key, this.initiallyExpanded = false});

  @override
  State<GemmaSettings> createState() => _GemmaSettingsState();
}

class _GemmaSettingsState extends State<GemmaSettings> {
  String state = 'checking';
  String? operation, error, sample;

  @override
  void initState() {
    super.initState();
    _change('status');
  }

  Future<void> _change(String action, [bool? enabled]) async {
    if (operation != null) return;
    setState(() {
      operation = action;
      sample = null;
      error = null;
    });
    try {
      final next = await GemmaPlanner.channel.invokeMethod<String>(
        action,
        enabled,
      );
      if (mounted && next != null) setState(() => state = next);
    } on MissingPluginException {
      if (mounted) setState(() => state = 'unsupported');
    } on PlatformException catch (e) {
      if (!mounted) return;
      setState(() {
        error = switch (e.code) {
          'space' => 'Free up at least 1.2 GB, then import again.',
          'busy' => 'Gemma is busy. Please try again shortly.',
          'file' =>
            'Could not verify this model. Select the complete gemma3-1b-it-int4.litertlm file.',
          'browser' =>
            'Open huggingface.co/litert-community/Gemma3-1B-IT in your browser.',
          _ => 'Could not complete setup. Please try again.',
        };
      });
    } finally {
      if (mounted) setState(() => operation = null);
    }
  }

  // Exercise the actual on-device inference path without writing to CrewStore.
  Future<void> _testModel() async {
    if (operation != null || state != 'enabled') return;
    setState(() {
      operation = 'test';
      sample = null;
      error = null;
    });
    try {
      final draft = await GemmaPlanner.propose(
        'Kal subah 8 baje walk yaad dilana',
        DateTime.now(),
      );
      if (!mounted) return;
      if (draft == null) {
        setState(
          () => error =
              'No draft returned. Refresh the model status and try again.',
        );
      } else {
        setState(
          () => sample =
              'Gemma returned “${draft.title}” for tomorrow at 8 AM. Nothing was saved.',
        );
      }
    } on FormatException catch (e) {
      if (mounted) setState(() => error = e.message);
    } finally {
      if (mounted) setState(() => operation = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final busy = operation != null;
    final installed = state == 'enabled' || state == 'disabled';
    return ExpansionTile(
      initiallyExpanded: widget.initiallyExpanded,
      tilePadding: EdgeInsets.zero,
      title: const Text('Gemma · Local AI'),
      subtitle: Text(switch (state) {
        'enabled' => 'On · Gemma 3 1B',
        'disabled' => 'Off · Model installed',
        'missing' => 'Set up on this phone',
        'unsupported' => 'Requires 64-bit Android',
        _ => 'Checking availability…',
      }),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Redscarf can use Gemma on this phone to turn informal requests into calendar drafts. Review each draft before saving. Standard commands work with Gemma off.',
        ),
        const SizedBox(height: 12),
        if (state == 'missing') ...[
          const Text(
            '1. Open Hugging Face in your browser. You may need to sign in and accept the Gemma terms. Download gemma3-1b-it-int4.litertlm (584 MB).\n\n2. Return here and select the file. Allow 1.2 GB of extra space for the private copy and working cache. Importing turns Gemma on.',
          ),
          Wrap(
            spacing: 8,
            children: [
              OutlinedButton(
                onPressed: busy ? null : () => _change('source'),
                child: const Text('Get model'),
              ),
              FilledButton(
                onPressed: busy ? null : () => _change('import'),
                child: const Text('Import model'),
              ),
            ],
          ),
        ],
        if (installed) ...[
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Use Gemma for scheduling'),
            value: state == 'enabled',
            onChanged: busy ? null : (on) => _change('enable', on),
          ),
          if (state == 'enabled') ...[
            OutlinedButton.icon(
              icon: const Icon(Icons.offline_bolt_outlined),
              label: const Text('Test Gemma'),
              onPressed: busy ? null : _testModel,
            ),
            if (operation == 'test')
              const Text('Running a sample on this phone…'),
            if (sample != null) Text(sample!),
            const SizedBox(height: 8),
          ],
          const Text(
            'Try “Every morning at eight remind me to call Mum” or “Kal subah 8 baje walk yaad dilana”. The first draft can take a while.',
          ),
          TextButton(
            onPressed: busy
                ? null
                : () async {
                    final remove = await showDialog<bool>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: const Text('Remove Gemma?'),
                        content: const Text(
                          'This clears the app’s model and cache. Your chats, schedules and original download stay on the phone.',
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(ctx),
                            child: const Text('Cancel'),
                          ),
                          TextButton(
                            onPressed: () => Navigator.pop(ctx, true),
                            child: const Text('Remove'),
                          ),
                        ],
                      ),
                    );
                    if (mounted && remove == true) await _change('remove');
                  },
            child: const Text('Remove model and cache'),
          ),
        ],
        if (busy) ...[
          const LinearProgressIndicator(),
          if (operation == 'import')
            const Text('Choose a file and wait for verification…'),
        ],
        if (error != null) ...[
          Text(
            error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
          TextButton(
            onPressed: busy ? null : () => _change('status'),
            child: const Text('Refresh'),
          ),
        ],
        const SizedBox(height: 12),
      ],
    );
  }
}
