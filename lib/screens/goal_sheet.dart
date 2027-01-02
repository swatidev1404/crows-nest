import 'package:flutter/material.dart';
import '../goals/model.dart' show Horizon, Metric, Progress, qty;
import '../services/crew_store.dart';

// All actions return editable drafts. Opening the sheet never changes a goal.
class GoalSheet extends StatefulWidget {
  final CrewStore store;
  const GoalSheet({super.key, required this.store});
  @override
  State<GoalSheet> createState() => _GoalSheetState();
}

class _GoalSheetState extends State<GoalSheet> {
  late final future = widget.store.goals();
  final now = DateTime.now();
  Horizon? selected;
  void draft(String text) => Navigator.pop(context, text);

  Widget action(String label, String command) => ActionChip(
    label: Text(label),
    onPressed: () => draft(command),
    visualDensity: VisualDensity.compact,
  );

  Widget goalCard(Progress p) {
    final g = p.goal;
    final h = selected ?? g.period;
    final stats = p.score(h, now);
    final colors = Theme.of(context).colorScheme;
    final ratio = stats.fraction;
    final over = g.metric == Metric.limit && (ratio ?? 0) > 1;
    final name = g.title;
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 10),
      color: colors.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  g.paused ? Icons.pause_circle_outline : Icons.flag_outlined,
                  color: colors.primary,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    name,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                if (ratio != null)
                  Text(
                    '${qty(ratio * 100)}%',
                    style: TextStyle(
                      color: over ? colors.error : colors.primary,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text('${h.name.toUpperCase()}  ·  ${stats.text}'),
            if (ratio != null)
              Padding(
                padding: const EdgeInsets.only(top: 8, bottom: 6),
                child: LinearProgressIndicator(
                  value: ratio.clamp(0.0, 1.0).toDouble(),
                  minHeight: 7,
                  color: over ? colors.error : colors.primary,
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
            Text(
              h == g.period
                  ? p.pace(now)
                  : 'Main goal · ${g.label} / ${g.period.name}',
              style: TextStyle(color: colors.onSurfaceVariant, fontSize: 13),
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 6,
              children: [
                action('Details', '/progress $name'),
                if (!g.paused) ...[
                  if (g.metric == Metric.avoid) ...[
                    action('Clear', '/log $name clear'),
                    action('Missed', '/log $name missed'),
                  ] else if (g.metric == Metric.project) ...[
                    action('Add step', '/step $name '),
                    for (final s in p.steps)
                      action(s.label, '/log $name | ${s.label}'),
                  ] else
                    action('Log', '/log $name '),
                  if (g.plannable) ...[
                    if (p.links.isEmpty)
                      action('Link', '/link $name to ')
                    else
                      action('Unlink', '/unlink $name'),
                    if (g.period != Horizon.day)
                      action('Rebalance', '/rebalance $name'),
                  ],
                ],
                action(
                  g.paused ? 'Resume' : 'Pause',
                  '/${g.paused ? "resume" : "pause"} $name',
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: FractionallySizedBox(
      heightFactor: 0.9,
      child: FutureBuilder<List<Progress>>(
        future: future,
        builder: (context, snap) {
          if (snap.hasError)
            return const Center(
              child: Text('Couldn’t load goals. Reopen to retry.'),
            );
          if (!snap.hasData)
            return const Center(child: CircularProgressIndicator());
          final goals = snap.data!;
          return ListView(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 28),
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'My goals',
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              if (goals.isNotEmpty) ...[
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final h in <Horizon?>[null, ...Horizon.values])
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            showCheckmark: false,
                            label: Text(
                              h == null
                                  ? 'Targets'
                                  : '${h.name[0].toUpperCase()}${h.name.substring(1)}',
                            ),
                            selected: selected == h,
                            onSelected: (_) => setState(() => selected = h),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                for (final p in goals) goalCard(p),
                Wrap(
                  spacing: 8,
                  children: [
                    action(
                      'Review this ${selected?.name ?? "week"}',
                      '/review ${selected?.name ?? "week"}',
                    ),
                    action(
                      'Review last ${selected?.name ?? "week"}',
                      '/review last ${selected?.name ?? "week"}',
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: () => draft('/goal '),
                icon: const Icon(Icons.add),
                label: const Text('New goal'),
              ),
              const SizedBox(height: 18),
              Text(
                'Start with an example',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const Text(
                'Tap to edit in chat. Change the period to daily, weekly, monthly, quarterly or yearly.',
              ),
              for (final example in const [
                'Read 24 books this year',
                'Exercise 4 times a week',
                'Study 100 hours yearly',
                'Publish 12 videos quarterly',
                'Chess 1000 to 1500 yearly',
                'Project Launch quarterly',
                'Average Sleep 7 hours weekly',
                'Limit Shopping 2000 rupees monthly',
                'Avoid Soda weekly',
              ])
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: Text(example),
                  trailing: const Icon(Icons.north_west_rounded, size: 18),
                  onTap: () => draft('/goal $example'),
                ),
            ],
          );
        },
      ),
    ),
  );
}

class ChatPrompts extends StatelessWidget {
  final TextEditingController controller;
  final ValueChanged<String> onTap;
  const ChatPrompts({super.key, required this.controller, required this.onTap});
  @override
  Widget build(BuildContext context) =>
      ValueListenableBuilder<TextEditingValue>(
        valueListenable: controller,
        builder: (context, value, child) {
          if (value.text.isNotEmpty) return const SizedBox.shrink();
          final colors = Theme.of(context).colorScheme;
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              children: [
                for (final item in const [
                  ('Goals', Icons.flag_outlined),
                  ('Idea', Icons.lightbulb_outline),
                  ('Note', Icons.edit_note),
                  ('Log', Icons.history),
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ActionChip(
                      avatar: Icon(item.$2, size: 16, color: colors.primary),
                      label: Text(item.$1),
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      labelPadding: const EdgeInsets.symmetric(horizontal: 4),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => onTap(item.$1.toLowerCase()),
                    ),
                  ),
              ],
            ),
          );
        },
      );
}
