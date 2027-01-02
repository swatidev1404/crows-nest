import 'package:flutter/material.dart';
import '../services/slash_commands.dart';

class SlashMenu extends StatelessWidget {
  final TextEditingController controller;
  final ValueChanged<SlashCommand> onPick;
  final ValueChanged<String> onFill;
  const SlashMenu({
    super.key,
    required this.controller,
    required this.onPick,
    required this.onFill,
  });

  IconData icon(String name) => switch (name) {
    'schedule' => Icons.add_alarm,
    'start' => Icons.play_arrow_rounded,
    'pause' => Icons.pause_rounded,
    'resume' => Icons.play_circle_outline,
    'done' => Icons.check_circle_outline,
    'today' || 'tomorrow' || 'yesterday' => Icons.today_outlined,
    'repeat' => Icons.repeat,
    'voice' => Icons.volume_up_outlined,
    'gemma' => Icons.offline_bolt_outlined,
    'calendar' || 'week' || 'month' => Icons.calendar_month_outlined,
    'schedules' ||
    'pending' ||
    'recurring' ||
    'upcoming' => Icons.event_note_outlined,
    'log' => Icons.history,
    'idea' || 'ideas' => Icons.lightbulb_outline,
    'note' || 'notes' => Icons.edit_note,
    'goals' || 'goal' => Icons.flag_outlined,
    'progress' || 'review' => Icons.insights,
    'link' => Icons.link,
    'unlink' => Icons.link_off,
    'breakdown' => Icons.account_tree_outlined,
    'rebalance' => Icons.balance,
    'undo' => Icons.undo,
    'status' => Icons.timer_outlined,
    'name' => Icons.badge_outlined,
    'greetings' => Icons.waving_hand_outlined,
    'help' => Icons.help_outline,
    _ => Icons.bolt_outlined,
  };

  @override
  Widget build(BuildContext context) =>
      ValueListenableBuilder<TextEditingValue>(
        valueListenable: controller,
        builder: (context, value, _) {
          final text = value.text.trimLeft();
          if (!text.startsWith('/')) return const SizedBox.shrink();
          final token = text.split(RegExp(r'\s+')).first;
          final query = token.substring(1).toLowerCase();
          final matches = SlashRegistry.shared.search(query);
          final entering = token.length != text.length;
          final exact = matches.isNotEmpty && matches.first.name == query;
          final colors = Theme.of(context).colorScheme;
          if (entering && exact && text.trimRight() != token)
            return const SizedBox.shrink();
          final rows = entering && exact ? matches.take(1).toList() : matches;
          return Align(
            alignment: Alignment.bottomCenter,
            child: Material(
              elevation: 3,
              borderRadius: BorderRadius.circular(18),
              clipBehavior: Clip.antiAlias,
              color: colors.surfaceContainerLow,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 340),
                child: ListView(
                  key: ValueKey(token),
                  shrinkWrap: true,
                  primary: false,
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  children: [
                    if (rows.isEmpty)
                      ListTile(
                        title: const Text('No matching command'),
                        subtitle: const Text('Show all commands'),
                        onTap: () => onFill('/'),
                      )
                    else ...[
                      if (query.isEmpty)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 6, 12, 4),
                          child: Text(
                            'Commands',
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                        ),
                      for (final item in rows)
                        ListTile(
                          key: ValueKey('slash-${item.name}'),
                          dense: true,
                          leading: Icon(icon(item.name), color: colors.primary),
                          title: Text(
                            '/${item.name}',
                            style: TextStyle(
                              color: colors.primary,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          subtitle: Text(
                            entering && exact && item.name == 'name'
                                ? 'Type your name, then tap Send'
                                : entering && exact && item.example.isNotEmpty
                                ? 'Try ${item.usage}'
                                : item.description +
                                      (item.example.isEmpty
                                          ? ''
                                          : '\n${item.usage}'),
                          ),
                          trailing: const Icon(Icons.north_west, size: 16),
                          onTap: () =>
                              entering &&
                                  exact &&
                                  item.example.isNotEmpty &&
                                  item.name != 'name'
                              ? onFill(item.usage)
                              : onPick(item),
                        ),
                    ],
                  ],
                ),
              ),
            ),
          );
        },
      );
}
