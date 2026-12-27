import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../services/activity_log.dart';
import '../services/database_service.dart';
import '../services/day_context.dart';
import '../services/routine_store.dart';

typedef DayRequest = ({DateTime date, CalendarRoutine? original});

class CalendarScreen extends StatefulWidget {
  const CalendarScreen({super.key});
  @override
  State<CalendarScreen> createState() => _DayState();
}

class _DayState extends State<CalendarScreen> {
  final store = RoutineStore();
  var date = DateUtils.dateOnly(DateTime.now());
  bool expanded = false, saving = false;
  late Future<List<Widget>> data = read(date);
  static final first = DateTime(1900), last = DateTime(2200,12,31);

  void showDay(DateTime day) {
    if (saving || day.isBefore(first) || day.isAfter(last)) return;
    setState(() {
      date = DateUtils.dateOnly(day);
      expanded = false;
      data = read(date);
    });
  }

  void chat([CalendarRoutine? rule]) {
    if (!saving) context.pop<DayRequest>((date: date, original: rule));
  }

  Future<void> update(DayRoutine item, String action) async {
    if (saving) return;
    if (action == 'edit') return chat(item.rule);
    if (action == 'stop') {
      final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
        title: Text('Remove ${item.title}?'),
        content: const Text('Remove this and later occurrences, including future changes. History is kept.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx,true), child: const Text('Remove')),
        ],
      ));
      if (!mounted || ok != true) return;
    }
    setState(() => saving = true);
    try {
      if (action == 'stop') {
        await store.stop(item.rule!, date);
      } else {
        await store.record(item, complete: action == 'done');
      }
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not update this task.')));
    } finally {
      if (mounted) {
        saving = false;
        showDay(date);
      }
    }
  }

  Future<List<Widget>> read(DateTime day) async {
    final db = DatabaseService();
    final labels = await DayContext.forDay(day);
    final tasks = await store.load(day);
    final log = await ActivityLog.day(day);
    final blocks = await db.getBlocksForDate(day);
    final notes = await db.getJournalNotesForDate(day);
    final now = DateTime.now();
    final today = DateUtils.dateOnly(now);
    final past = day.isBefore(today);
    final groups = <String,List<Widget>>{
      'In progress': [], 'Remaining': [], 'Planned': [], 'Missed': [],
      'Done': [], 'Skipped': [], 'Earlier calendar': [], 'Notes': [],
    };
    for (final a in log) {
      groups[a.open ? 'In progress' : 'Done']!.add(ListTile(
        leading: Icon(a.open ? Icons.timer_outlined : Icons.check_circle_outline),
        title: Text(a.label),
      ));
    }
    for (final t in tasks) {
      final pending = t.outcome == null;
      final ready = pending && !now.isBefore(t.slot.start);
      final section = !pending ? (t.outcome == 'skipped' ? 'Skipped' : 'Done')
          : past ? 'Missed' : day == today ? 'Remaining' : 'Planned';
      groups[section]!.add(ListTile(
        leading: ready ? IconButton(tooltip: 'Mark done', onPressed: () => update(t,'done'),
            icon: const Icon(Icons.radio_button_unchecked))
            : Icon(section == 'Done' ? Icons.check_circle_outline : Icons.schedule),
        title: Text(t.title),
        subtitle: Text('${DateFormat.jm().format(t.slot.start)} – ${DateFormat.jm().format(t.slot.end)}${t.conflict ? " · Overlap" : ""}'),
        trailing: !pending ? null : PopupMenuButton<String>(
          onSelected: (action) => update(t,action),
          itemBuilder: (_) => [
            if (ready) const PopupMenuItem(value:'skip', child:Text('Skip')),
            if (!past && t.rule != null) ...[
              const PopupMenuItem(value:'edit', child:Text('Edit in chat')),
              const PopupMenuItem(value:'stop', child:Text('Remove…')),
            ],
          ],
        ),
      ));
    }
    for (final b in blocks) {
      groups['Earlier calendar']!.add(ExpansionTile(title: Text(b.title),
        subtitle: Text(DateFormat.jm().format(b.startTime)),
        children: [for (final task in b.tasks) ListTile(title: Text(task.title),
          leading: Icon(task.completedExecution ? Icons.check_circle_outline : Icons.circle_outlined))]));
    }
    for (final note in notes) {
      groups['Notes']!.add(ListTile(title: Text(note.content)));
    }
    return [
      if (labels.isNotEmpty) Padding(padding: const EdgeInsets.all(16),
        child: Text(labels.join('   •   '), textAlign: TextAlign.center)),
      if (groups.values.every((g) => g.isEmpty))
        Padding(padding: const EdgeInsets.all(40), child: Text(past ? 'Nothing recorded.' : 'Nothing planned yet.',textAlign: TextAlign.center)),
      for (final group in groups.entries) if (group.value.isNotEmpty) ...[
        Padding(padding: const EdgeInsets.fromLTRB(18,20,18,4),
          child: Text('${group.key}  ${group.value.length}',style: const TextStyle(fontWeight: FontWeight.bold))),
        ...group.value,
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final today = DateUtils.dateOnly(DateTime.now());
    return Scaffold(
      appBar: AppBar(title: const Text('My Day'), actions: [
        TextButton(onPressed: () => showDay(today), child: const Text('Today')),
      ]),
      body: SafeArea(child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragEnd: expanded ? null : (d) {
          final speed = d.primaryVelocity ?? 0;
          if (speed.abs() > 100) showDay(DateUtils.addDaysToDate(date, speed < 0 ? 1 : -1));
        },
        child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth:640),
          child: Column(children: [
            Row(children: [
              IconButton(tooltip:'Previous day', onPressed: () => showDay(DateUtils.addDaysToDate(date,-1)), icon: const Icon(Icons.chevron_left)),
              Expanded(child: TextButton(onPressed: () => setState(() => expanded = !expanded),
                child: Text('${DateFormat.yMMMEd().format(date)} ${expanded ? "▴" : "▾"}'))),
              IconButton(tooltip:'Next day', onPressed: () => showDay(DateUtils.addDaysToDate(date,1)), icon: const Icon(Icons.chevron_right)),
            ]),
            Expanded(child: FutureBuilder<List<Widget>>(key: ValueKey(data), future: data, builder: (_, snap) =>
              ListView(children: [
                if (expanded) CalendarDatePicker(key: ValueKey(date), initialDate:date, firstDate:first, lastDate:last, onDateChanged:showDay),
                if (snap.hasError) TextButton(onPressed: () => showDay(date), child: const Text('Reload day'))
                else if (snap.hasData) ...snap.data!
                else const LinearProgressIndicator(),
              ]))),
            if (!date.isBefore(today)) Padding(padding: const EdgeInsets.all(12),
              child: FilledButton.icon(onPressed: saving ? null : () => chat(), icon: const Icon(Icons.add), label: const Text('Add in chat'))),
          ]),
        )),
      )),
    );
  }
}
