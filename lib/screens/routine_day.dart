import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../services/routine_store.dart';

class RoutineDay extends StatefulWidget {
  final DateTime date;
  const RoutineDay(this.date, {super.key});
  @override
  State<RoutineDay> createState() => _RoutineDayState();
}

enum _Choice { complete, skip, edit, stop }

class _RoutineDayState extends State<RoutineDay> {
  final store = RoutineStore();
  late Future<List<DayRoutine>> rows;
  bool saving = false;
  Timer? refresh;

  @override
  void initState() {
    super.initState();
    rows = load();
  }

  Future<List<DayRoutine>> load() async {
    final entries = await store.load(widget.date);
    if (!mounted) return entries;
    refresh?.cancel();
    final now = DateTime.now();
    var next = DateTime(now.year, now.month, now.day + 1);
    for (final entry in entries) {
      if (entry.slot.start.isAfter(now) && entry.slot.start.isBefore(next)) {
        next = entry.slot.start;
      }
    }
    refresh = Timer(next.difference(now), () {
      if (mounted) reload();
    });
    return entries;
  }

  @override
  void dispose() {
    refresh?.cancel();
    super.dispose();
  }

  void reload() => setState(() => rows = load());

  Future<void> change(Future<void> Function() write) async {
    if (saving) return;
    setState(() => saving = true);
    try {
      await write();
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Could not save. Check the latest plan and try again.',
            ),
          ),
        );
    } finally {
      if (mounted) {
        saving = false;
        reload();
      }
    }
  }

  Future<void> stop(CalendarRoutine r) async {
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Stop this routine?'),
        content: Text(
          'Remove the plan for ${r.title} from ${DateFormat.yMMMd().format(widget.date)} onward? All recorded results will stay in the calendar.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Stop routine'),
          ),
        ],
      ),
    );
    if (mounted && accepted == true) {
      await change(() => store.stop(r, widget.date));
    }
  }

  Future<void> edit([CalendarRoutine? original]) async {
    final value = await showDialog<CalendarRoutine>(
      context: context,
      builder: (_) => ScheduleEditor(widget.date, original),
    );
    if (mounted && value != null) await change(() => store.save(value));
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final past = widget.date.isBefore(DateUtils.dateOnly(now));
    final time = DateFormat.jm();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Routines',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                if (!past)
                  TextButton.icon(
                    onPressed: saving ? null : () => edit(),
                    icon: const Icon(Icons.add),
                    label: const Text('Add routine'),
                  ),
              ],
            ),
            FutureBuilder<List<DayRoutine>>(
              future: rows,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const LinearProgressIndicator();
                }
                if (snapshot.hasError)
                  return TextButton(
                    onPressed: reload,
                    child: const Text('Could not load routines. Retry'),
                  );
                final entries = snapshot.data!;
                if (entries.isEmpty)
                  return Text(
                    past ? 'No routines recorded.' : 'No routines planned.',
                  );
                return Column(
                  children: [
                    for (final entry in entries)
                      Builder(
                        builder: (context) {
                          final started = !entry.slot.start.isAfter(now);
                          final status = entry.recorded != null
                              ? '${entry.outcome == "completed" ? "Completed" : "Skipped"} · logged ${DateFormat.MMMd().add_jm().format(entry.recorded!)}'
                              : past
                              ? 'No outcome recorded'
                              : entry.conflict
                              ? 'Time conflict'
                              : started
                              ? 'Pending'
                              : 'Tentative';
                          return ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(entry.title),
                            subtitle: Text(
                              '${time.format(entry.slot.start)} – ${time.format(entry.slot.end)}\n$status',
                            ),
                            isThreeLine: true,
                            trailing: entry.outcome != null
                                ? Icon(
                                    entry.outcome == 'completed'
                                        ? Icons.check_circle_outline
                                        : Icons.skip_next,
                                  )
                                : PopupMenuButton<_Choice>(
                                    enabled: !saving,
                                    onSelected: (choice) async {
                                      if (choice == _Choice.edit) {
                                        await edit(entry.rule);
                                      } else if (choice == _Choice.stop) {
                                        await stop(entry.rule!);
                                      } else {
                                        await change(
                                          () => store.record(
                                            entry,
                                            complete:
                                                choice == _Choice.complete,
                                          ),
                                        );
                                      }
                                    },
                                    itemBuilder: (_) => [
                                      if (started)
                                        const PopupMenuItem(
                                          value: _Choice.complete,
                                          child: Text('Mark done'),
                                        ),
                                      if (started)
                                        const PopupMenuItem(
                                          value: _Choice.skip,
                                          child: Text('Skip'),
                                        ),
                                      if (!past)
                                        const PopupMenuItem(
                                          value: _Choice.edit,
                                          child: Text('Edit from this date'),
                                        ),
                                      if (!past)
                                        const PopupMenuItem(
                                          value: _Choice.stop,
                                          child: Text('Stop from this date'),
                                        ),
                                    ],
                                  ),
                          );
                        },
                      ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class ScheduleEditor extends StatefulWidget {
  final DateTime date;
  final CalendarRoutine? original;
  final bool review;
  const ScheduleEditor(
    this.date,
    this.original, {
    super.key,
    this.review = false,
  });
  @override
  State<ScheduleEditor> createState() => _ScheduleEditorState();
}

class _ScheduleEditorState extends State<ScheduleEditor> {
  final form = GlobalKey<FormState>();
  late final title = TextEditingController(text: widget.original?.title);
  late final duration = TextEditingController(
    text: (widget.original?.duration ?? 30).toString(),
  );
  late Cadence cadence = widget.original?.cadence ?? Cadence.daily;
  late int minute = widget.original?.minute ?? 540;
  late DateTime date = widget.date;
  String? error;

  Future<void> pickDate() async {
    final today = DateUtils.dateOnly(DateTime.now());
    final choice = await showDatePicker(
      context: context,
      firstDate: today,
      initialDate: date.isBefore(today) ? today : date,
      lastDate: DateTime(date.year > 2200 ? date.year : 2200, 12, 31),
    );
    if (mounted && choice != null)
      setState(() {
        date = choice;
        error = null;
      });
  }

  @override
  void dispose() {
    title.dispose();
    duration.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final time = TimeOfDay(hour: minute ~/ 60, minute: minute % 60);
    return AlertDialog(
      scrollable: true,
      title: Text(
        widget.review
            ? 'Edit schedule'
            : widget.original == null
            ? 'Add routine'
            : 'Edit routine',
      ),
      content: Form(
        key: form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.review)
              TextButton.icon(
                onPressed: pickDate,
                icon: const Icon(Icons.calendar_month_outlined),
                label: Text(DateFormat.yMMMEd().format(date)),
              )
            else
              Text(DateFormat.yMMMd().format(widget.date)),
            if (widget.original != null &&
                (!widget.review || widget.original!.id.isNotEmpty))
              const Text(
                'Changes this and later occurrences, including later edits. Recorded results stay unchanged.',
              ),
            TextFormField(
              controller: title,
              maxLength: 240,
              decoration: const InputDecoration(labelText: 'Name'),
              validator: (s) =>
                  (s ?? '').trim().isEmpty ? 'Enter a name' : null,
            ),
            DropdownButtonFormField<Cadence>(
              initialValue: cadence,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Repeat'),
              items: [
                for (final c in Cadence.values)
                  DropdownMenuItem(
                    value: c,
                    child: Text(
                      c == Cadence.fortnightly
                          ? 'Every two weeks'
                          : c.name[0].toUpperCase() + c.name.substring(1),
                    ),
                  ),
              ],
              onChanged: (value) {
                if (value != null) setState(() => cadence = value);
              },
            ),
            TextButton(
              onPressed: () async {
                final t = await showTimePicker(
                  context: context,
                  initialTime: time,
                );
                if (mounted && t != null)
                  setState(() => minute = t.hour * 60 + t.minute);
              },
              child: Text('Starts at ${time.format(context)}'),
            ),
            if (error != null)
              Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            TextFormField(
              controller: duration,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Duration in minutes',
              ),
              validator: (s) {
                final n = int.tryParse(s ?? '') ?? 0;
                return n < 1 || n + minute > 1440
                    ? 'Enter 1 to ${1440 - minute} minutes'
                    : null;
              },
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            if (!form.currentState!.validate()) return;
            if (widget.review &&
                cadence == Cadence.once &&
                !DateTime(
                  date.year,
                  date.month,
                  date.day,
                  0,
                  minute,
                ).isAfter(DateTime.now())) {
              setState(() => error = 'Choose a date and time in the future.');
              return;
            }
            Navigator.pop(
              context,
              CalendarRoutine(
                widget.original?.id ?? '',
                title.text.trim(),
                date,
                cadence,
                minute,
                int.parse(duration.text),
              ),
            );
          },
          child: Text(widget.review ? 'Review' : 'Save'),
        ),
      ],
    );
  }
}
