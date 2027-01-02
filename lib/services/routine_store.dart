import '../goals/store.dart';
import 'dart:math';

import 'package:sqflite/sqflite.dart';
import 'reminders.dart';

import '../scheduling/recurrence.dart';
import '../scheduling/planner.dart';
import '../scheduling/execution.dart';
import 'database_service.dart';

String dayKey(DateTime date) => date.toIso8601String().split('T').first;

enum Cadence { once, daily, weekdays, weekly, fortnightly, monthly, yearly }

class CalendarRoutine {
  final String id, title;
  final DateTime effective;
  final Cadence cadence;
  final int minute, duration;

  CalendarRoutine(
    this.id,
    this.title,
    this.effective,
    this.cadence,
    this.minute,
    this.duration,
  );

  factory CalendarRoutine.read(Map<String, Object?> row) => CalendarRoutine(
    row['series'] as String,
    row['title'] as String,
    DateTime.parse(row['effective'] as String),
    Cadence.values.byName(row['cadence'] as String),
    row['minute'] as int,
    row['duration'] as int,
  );

  Routine get schedule {
    final rule = switch (cadence) {
      Cadence.once => Rule.dates([effective]),
      Cadence.daily => Rule.daily(),
      Cadence.weekdays => Rule.weekly(weekdays: [1, 2, 3, 4, 5]),
      Cadence.weekly => Rule.weekly(),
      Cadence.fortnightly => Rule.weekly(every: 2),
      Cadence.monthly => Rule.monthly(),
      Cadence.yearly => Rule.yearly(),
    };
    return Routine(
      id: id,
      eligible: Recurrence(rule: rule, start: effective),
      period: Period.day,
      target: 1,
      windows: [TimeWindow(minute, minute + duration)],
      preferredMinutes: duration,
    );
  }
}

typedef DayRoutine = ({
  CalendarRoutine? rule,
  String title,
  Booking slot,
  String? outcome,
  DateTime? recorded,
  bool conflict,
});

/// Only definitions and explicit outcomes are stored. Viewing a day never
/// writes speculative tasks or closes unfinished work.
class RoutineStore {
  Future<void> stop(CalendarRoutine r, DateTime day) => _write(
    CalendarRoutine(r.id, r.title, day, r.cadence, r.minute, r.duration),
    true,
  );

  Future<void> save(CalendarRoutine r) => _write(r, false);

  Future<void> _write(CalendarRoutine r, bool stop) async {
    final db = await DatabaseService().database;
    await db.transaction((txn) => writeIn(txn, r, stop: stop));
    await Reminders.refresh(ask: !stop);
  }

  Future<String> writeIn(
    Transaction txn,
    CalendarRoutine r, {
    bool stop = false,
  }) async {
    final day = dayKey(r.effective);
    if (day.compareTo(dayKey(DateTime.now())) < 0 ||
        r.title.trim().isEmpty ||
        r.minute < 0 ||
        r.duration <= 0 ||
        r.minute + r.duration > 1440) {
      throw ArgumentError('Invalid routine date or duration');
    }
    final id = r.id.isEmpty
        ? List.generate(
            16,
            (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
          ).join()
        : r.id;
    // Changing this and following occurrences supersedes future revisions.
    await txn.delete(
      'routine_versions',
      where: 'series = ? AND effective >= ?',
      whereArgs: [id, day],
    );
    await txn.insert('routine_versions', {
      'series': id,
      'effective': day,
      'title': r.title.trim(),
      'cadence': stop ? 'stopped' : r.cadence.name,
      'minute': r.minute,
      'duration': r.duration,
    });
    return id;
  }

  static final _random = Random.secure();

  Future<List<DayRoutine>> load(DateTime date) async {
    final db = await DatabaseService().database;
    final day = DateTime(date.year, date.month, date.day);
    final key = dayKey(day);
    final next = dayKey(DateTime(date.year, date.month, date.day + 1));
    final rows = await db.transaction((txn) async {
      final versions = await txn.rawQuery(
        '''SELECT v.* FROM routine_versions v
        WHERE v.effective <= ? AND v.cadence <> 'stopped' AND NOT EXISTS (
          SELECT 1 FROM routine_versions newer WHERE newer.series = v.series
          AND newer.effective > v.effective AND newer.effective <= ?)''',
        [key, key],
      );
      final results = await txn.query(
        'routine_results',
        where: 'day = ?',
        whereArgs: [key],
      );
      final blocks = await txn.query(
        'blocks',
        columns: ['startTime', 'endTime'],
        where: 'startTime < ? AND endTime > ?',
        whereArgs: [next, day.toIso8601String()],
      );
      return (versions: versions, results: results, blocks: blocks);
    });
    final entries = <DayRoutine>[];
    final busy = <Booking>[];
    final recorded = <String>{};
    for (final b in rows.blocks) {
      final start = DateTime.parse(b['startTime'] as String).toLocal();
      final end = DateTime.parse(b['endTime'] as String).toLocal();
      if (end.isAfter(start)) busy.add(Booking(start, end));
    }
    for (final row in rows.results) {
      final id = row['series'] as String;
      recorded.add(id);
      final slot = Booking(
        DateTime.parse(row['plannedStart'] as String),
        DateTime.parse(row['plannedEnd'] as String),
        seriesId: id,
      );
      final outcome = row['outcome'] as String;
      if (outcome == 'completed') busy.add(slot);
      entries.add((
        rule: null,
        title: row['title'] as String,
        slot: slot,
        outcome: outcome,
        recorded: DateTime.parse(row['recordedAt'] as String).toLocal(),
        conflict: false,
      ));
    }
    final definitions = {
      for (final row in rows.versions)
        if (!recorded.contains(row['series']))
          row['series'] as String: CalendarRoutine.read(row),
    };
    final plan = planRoutines(
      routines: definitions.values.map((r) => r.schedule),
      from: day,
      through: day,
      existing: busy,
    );
    for (final slot in plan.proposed) {
      final rule = definitions[slot.seriesId]!;
      entries.add((
        rule: rule,
        title: rule.title,
        slot: slot,
        outcome: null,
        recorded: null,
        conflict: false,
      ));
    }
    for (final missing in plan.shortfalls) {
      final rule = definitions[missing.id]!;
      final start = DateTime(day.year, day.month, day.day, 0, rule.minute);
      final slot = Booking(
        start,
        start.add(Duration(minutes: rule.duration)),
        seriesId: rule.id,
      );
      entries.add((
        rule: rule,
        title: rule.title,
        slot: slot,
        outcome: null,
        recorded: null,
        conflict: true,
      ));
    }
    return entries..sort((a, b) => a.slot.start.compareTo(b.slot.start));
  }

  Future<void> record(DayRoutine entry, {required bool complete}) async {
    final db = await DatabaseService().database;
    await db.transaction((tx) => recordIn(tx, entry, complete: complete));
    await Reminders.refresh();
  }

  Future<void> recordIn(Transaction tx, DayRoutine entry, {required bool complete}) async {
    final now = DateTime.now();
    final slot = entry.slot;
    if (entry.outcome != null || now.isBefore(slot.start)) {
      throw StateError('Only started dates can be recorded');
    }
    final id = slot.seriesId!;
    final engine = ExecutionEngine(slot.start);
    engine.add(id, slot, ExecutionPolicy(MissPolicy.accumulate));
    engine.advance(now);
    if (complete) {
      engine.complete(id);
    } else {
      engine.skip(id);
    }
    final result = engine.history.last;
    // The day/series primary key prevents a stale view overwriting history.
    await tx.insert('routine_results', {
      'day': dayKey(slot.start),
      'series': id,
      'title': entry.title,
      'plannedStart': slot.start.toIso8601String(),
      'plannedEnd': slot.end.toIso8601String(),
      'outcome': result.kind.name,
      'recordedAt': result.at.toUtc().toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.abort);
    if (complete) await GoalStore.routine(tx, id, dayKey(slot.start), now);
  }
}
