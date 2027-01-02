import 'dart:convert';
import 'package:sqflite/sqflite.dart';
import 'database_service.dart';
import 'routine_store.dart';

typedef ScheduleRow = Map<String, Object?>;

class ScheduledItem {
  final CalendarRoutine rule;
  final DateTime date;
  final String revision;
  const ScheduledItem(this.rule, this.date, this.revision);
  DateTime get start =>
      DateTime(date.year, date.month, date.day, 0, rule.minute);
}

class ScheduleBook {
  static const filters = {
    'schedules': 'All',
    'upcoming': 'Upcoming',
    'recurring': 'Recurring',
    'pending': 'Pending',
    'week': 'This week',
    'month': 'This month',
  };
  final Map<String, List<ScheduleRow>> versions = {};
  final Map<String, Set<String>> recorded = {};

  ScheduleBook(List<ScheduleRow> rows, List<ScheduleRow> results) {
    for (final r in rows) {
      (versions[r['series'] as String] ??= []).add(r);
    }
    for (final r in results) {
      (recorded[r['series'] as String] ??= {}).add(r['day'] as String);
    }
  }

  static Future<ScheduleBook> load() async {
    final db = await DatabaseService().database;
    return db.transaction(
      (tx) async => ScheduleBook(
        await tx.query('routine_versions', orderBy: 'series,effective'),
        await tx.query('routine_results', columns: ['day', 'series']),
      ),
    );
  }

  static String signature(List<ScheduleRow> rows) => jsonEncode([
    for (final r in rows)
      [r['effective'], r['title'], r['cadence'], r['minute'], r['duration']],
  ]);

  static Future<String> revision(Transaction tx, String id) async => signature(
    await tx.query(
      'routine_versions',
      where: 'series=?',
      whereArgs: [id],
      orderBy: 'effective',
    ),
  );

  static Map<String, dynamic> data(CalendarRoutine r) => {
    'series': r.id,
    'title': r.title,
    'effective': dayKey(r.effective),
    'minute': r.minute,
    'cadence': r.cadence.name,
    'duration': r.duration,
  };

  // Use the same recurrence rules as My Day, without creating daily records.
  // All/Recurring/Upcoming show one next entry per series. Week and month
  // show each open occurrence. Pending shows the latest unfinished date.
  List<ScheduledItem> list(String filter, DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    final week = DateTime(now.year, now.month, now.day + 1 - now.weekday);
    final month = DateTime(now.year, now.month);
    final range = filter == 'week' || filter == 'month';
    final past = filter == 'pending';
    final items = <ScheduledItem>[];
    for (final group in versions.entries) {
      final rows = group.value;
      final stamp = signature(rows);
      ScheduledItem? candidate;
      for (var i = 0; i < rows.length; i++) {
        if (rows[i]['cadence'] == 'stopped') continue;
        final r = CalendarRoutine.read(rows[i]);
        final stop = i + 1 < rows.length
            ? DateTime.parse(rows[i + 1]['effective'] as String)
            : null;
        if (!range && stop != null && !stop.isAfter(today)) continue;
        if (filter == 'recurring' && r.cadence == Cadence.once) continue;
        var from = filter == 'week'
            ? week
            : filter == 'month'
            ? month
            : today;
        if (past || (filter == 'schedules' && r.cadence == Cadence.once))
          from = r.effective;
        if (from.isBefore(r.effective)) from = r.effective;
        // The longest gap is eight years for a leap-day rule across 2100.
        var through = filter == 'week'
            ? DateTime(week.year, week.month, week.day + 6)
            : filter == 'month'
            ? DateTime(now.year, now.month + 1, 0)
            : past
            ? today
            : r.cadence == Cadence.once
            ? r.effective
            : DateTime(from.year + 8, from.month, from.day);
        if (stop != null && !through.isBefore(stop))
          through = DateTime(stop.year, stop.month, stop.day - 1);
        if (from.isAfter(through)) continue;
        for (final d in r.schedule.eligible.between(from, through)) {
          if (recorded[group.key]?.contains(dayKey(d)) == true) continue;
          final item = ScheduledItem(
            r,
            DateTime(d.year, d.month, d.day),
            stamp,
          );
          if (range) {
            items.add(item);
            continue;
          }
          if (past) {
            if (!item.start.isAfter(now)) candidate = item;
            continue;
          }
          if (!item.start.isAfter(now) &&
              (filter == 'upcoming' || r.cadence != Cadence.once))
            continue;
          candidate = item;
          break;
        }
        if (!range && !past && candidate != null) break;
      }
      if (candidate != null) items.add(candidate);
    }
    return items..sort((a, b) => a.start.compareTo(b.start));
  }

  static Future<String> commit(
    Transaction tx,
    CalendarRoutine rule,
    Map<String, dynamic> meta,
  ) async {
    final routines = RoutineStore();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    if (rule.effective.isBefore(today) ||
        (rule.cadence == Cadence.once &&
            !DateTime(
              rule.effective.year,
              rule.effective.month,
              rule.effective.day,
              0,
              rule.minute,
            ).isAfter(now))) {
      throw const FormatException(
        'That time has passed. Tap Edit to choose a later time.',
      );
    }
    if (rule.id.isNotEmpty) {
      final stamp = await revision(tx, rule.id);
      if (meta['revision'] != stamp || stamp == '[]') {
        throw const FormatException(
          'This plan changed. Open /schedules to edit the latest version.',
        );
      }
      final from = DateTime.parse(meta['replaceFrom'] as String);
      if (from.isBefore(today))
        throw const FormatException('Reopen /schedules to edit the next date.');
      if ((await tx.query(
        'routine_results',
        where: 'series=? AND day IN (?,?)',
        whereArgs: [rule.id, dayKey(from), dayKey(rule.effective)],
        limit: 1,
      )).isNotEmpty) {
        throw const FormatException(
          'A result is already recorded for that day. Choose another date.',
        );
      }
      // Moving the first date forward must silence the old slot in the gap.
      // The tombstone and its replacement are committed atomically.
      if (from.isBefore(rule.effective)) {
        await routines.writeIn(
          tx,
          CalendarRoutine(
            rule.id,
            rule.title,
            from,
            rule.cadence,
            rule.minute,
            rule.duration,
          ),
          stop: true,
        );
      }
    }
    return routines.writeIn(tx, rule);
  }
}
