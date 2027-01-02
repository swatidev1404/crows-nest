import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../services/schedule_book.dart';
import '../services/routine_store.dart';
import '../services/reminders.dart';

class SchedulesSheet extends StatefulWidget {
  final ScheduleBook book;
  final String filter;
  final Set<String> ids;
  final bool legacy;
  const SchedulesSheet(
    this.book, {
    super.key,
    this.filter = 'schedules',
    this.ids = const {},
    this.legacy = false,
  });
  @override
  State<SchedulesSheet> createState() => _SchedulesSheetState();
}

class _SchedulesSheetState extends State<SchedulesSheet> {
  late String filter = widget.filter;
  String query = '';
  final now = DateTime.now();
  late final active = {
    for (final item in widget.book.list('schedules', now)) item.rule.id: item,
  };
  final cache = <String, List<ScheduledItem>>{};

  Widget tile(ScheduledItem item) {
    final r = item.rule;
    final old = item.date.isBefore(DateUtils.dateOnly(now));
    final edit = old ? active[r.id] : item;
    final date = DateFormat.yMMMEd().add_jm().format(item.start);
    final repeat = switch (r.cadence) {
      Cadence.once => 'Once',
      Cadence.fortnightly => 'Every two weeks',
      _ => r.cadence.name[0].toUpperCase() + r.cadence.name.substring(1),
    };
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      title: Text(r.title, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text(
        '$date\n$repeat · ${r.duration} min${item.start.isBefore(now) ? " · Past due" : ""}',
      ),
      trailing: edit == null
          ? null
          : TextButton(
              onPressed: () => Navigator.pop(context, edit),
              child: Text(
                old && r.cadence != Cadence.once ? 'Edit next' : 'Edit',
              ),
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final list = cache.putIfAbsent(filter, () => widget.book.list(filter, now));
    final shown = list
        .where(
          (s) =>
              (widget.ids.isEmpty || widget.ids.contains(s.rule.id)) &&
              s.rule.title.toLowerCase().contains(query),
        )
        .toList();
    final status = Reminders.status.value;
    final label = status == null
        ? ''
        : status.warning ??
              (status.speak
                  ? 'Reminders and speech on'
                  : 'Reminders on · Speech off');
    return SafeArea(
      child: FractionallySizedBox(
        heightFactor: 0.90,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 16, right: 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Schedules',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                key: ValueKey('list-$filter'),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: EdgeInsets.only(
                  bottom: MediaQuery.viewInsetsOf(context).bottom + 16,
                ),
                children: [
                  if (widget.legacy)
                    const Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 6,
                      ),
                      child: Text(
                        'This older message has no calendar link. Choose the schedule you meant.',
                      ),
                    ),
                  if (label.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                      child: Text(
                        label,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: TextField(
                      controller: search,
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search),
                        hintText: 'Find a schedule',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (text) =>
                          setState(() => query = text.trim().toLowerCase()),
                    ),
                  ),
                  if (widget.ids.isEmpty)
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      child: Row(
                        children: [
                          for (final entry in ScheduleBook.filters.entries)
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 3,
                              ),
                              child: ChoiceChip(
                                label: Text(entry.value),
                                selected: filter == entry.key,
                                showCheckmark: false,
                                onSelected: (_) =>
                                    setState(() => filter = entry.key),
                              ),
                            ),
                        ],
                      ),
                    ),
                  if (shown.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(28),
                      child: Text(
                        'No matching schedules.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  for (final item in shown) ...[
                    tile(item),
                    const Divider(height: 1),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  final search = TextEditingController();
  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }
}
