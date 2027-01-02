import 'package:sqflite/sqflite.dart';
import 'model.dart';

/// A goal event is a quantity or a plan, never a copy per time horizon.
/// All writers share the originating activity/chat/calendar transaction.
class GoalStore {
  static const tables = ['crew_goals', 'goal_events'];
  static Future<void> install(Database db) async {
    await db.execute('''CREATE TABLE crew_goals (
      id INTEGER PRIMARY KEY AUTOINCREMENT, nameKey TEXT UNIQUE NOT NULL,
      title TEXT NOT NULL, unit TEXT NOT NULL, period TEXT NOT NULL,
      metric TEXT NOT NULL, target REAL NOT NULL, base REAL NOT NULL,
      created TEXT NOT NULL, paused INTEGER NOT NULL DEFAULT 0,
      carry INTEGER NOT NULL DEFAULT 0)''');
    await db.execute('''CREATE TABLE goal_events (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      goal INTEGER NOT NULL REFERENCES crew_goals(id) ON DELETE CASCADE,
      day TEXT NOT NULL, kind TEXT NOT NULL, amount REAL NOT NULL,
      label TEXT NOT NULL DEFAULT '', origin TEXT, UNIQUE(goal, origin))''');
    await db.execute(
      'CREATE INDEX goal_events_by_kind ON goal_events(kind, label)',
    );
    await db.execute(
      'CREATE INDEX goal_events_by_day ON goal_events(goal, day)',
    );
  }

  static void validate(Map<String, dynamic> data) {
    const invalid = FormatException('Invalid goal backup.');
    try {
      final ids = <int>{};
      for (final row in data['crew_goals'] as List) {
        final g = Goal.read(Map<String, Object?>.from(row as Map));
        if (!ids.add(g.id) ||
            g.title.trim().isEmpty ||
            key(g.title) != row['nameKey'] ||
            !g.target.isFinite ||
            !g.base.isFinite ||
            g.target < 0 ||
            g.created.year < 1900 ||
            g.created.year > 9999 ||
            (g.metric == Metric.value ? g.target == g.base : g.target == 0) ||
            ![0, 1].contains(row['paused']) ||
            ![0, 1].contains(row['carry']))
          throw invalid;
      }
      for (final row in data['goal_events'] as List) {
        final e = Entry.read(Map<String, Object?>.from(row as Map));
        if (!ids.contains(row['goal']) ||
            !e.value.isFinite ||
            e.value < 0 ||
            !{
              'log',
              'step',
              'link:activity',
              'link:routine',
              for (final h in Horizon.values) 'plan:${h.name}',
            }.contains(e.kind))
          throw invalid;
      }
    } catch (_) {
      throw invalid;
    }
  }

  static Future<List<Progress>> all(DatabaseExecutor db) async {
    final rows = await db.query('crew_goals', orderBy: 'paused, id DESC');
    final events = <int, List<Entry>>{};
    for (final row in await db.query('goal_events', orderBy: 'id')) {
      (events[row['goal'] as int] ??= []).add(Entry.read(row));
    }
    return [
      for (final row in rows) Progress(Goal.read(row), events[row['id']] ?? []),
    ];
  }

  static Future<Progress> get(DatabaseExecutor tx, String title) async {
    final rows = await tx.query(
      'crew_goals',
      where: 'nameKey=?',
      whereArgs: [key(title)],
    );
    if (rows.isEmpty)
      throw const FormatException(
        'I couldn’t find that goal. Check /goals for the exact name.',
      );
    final g = Goal.read(rows.single);
    final events = await tx.query(
      'goal_events',
      where: 'goal=?',
      whereArgs: [g.id],
      orderBy: 'id',
    );
    return Progress(g, events.map(Entry.read).toList());
  }

  static Future<void> event(
    Transaction tx,
    Goal g,
    DateTime date,
    String kind,
    num value, {
    String label = '',
    String? origin,
    bool once = false,
  }) async {
    await tx.insert(
      'goal_events',
      {
        'goal': g.id,
        'day': keyOf(date),
        'kind': kind,
        'amount': value,
        'label': label,
        'origin': origin,
      },
      conflictAlgorithm: once
          ? ConflictAlgorithm.ignore
          : ConflictAlgorithm.abort,
    );
  }

  // A single explicit source per goal prevents a timer and a routine from
  // crediting the same achievement. Past credits survive relinking.
  static Future<List<Goal>> linked(
    Transaction tx,
    String kind,
    String label,
  ) async {
    final rows = await tx.rawQuery(
      '''SELECT g.* FROM crew_goals g JOIN goal_events e ON g.id=e.goal
       WHERE g.paused=0 AND e.kind=? AND e.origin=?''',
      ['link:$kind', 'link:$kind:${key(label)}'],
    );
    return rows.map(Goal.read).toList();
  }

  static Future<void> routine(
    Transaction tx,
    String series,
    String date,
    DateTime recorded,
  ) async {
    for (final g in await linked(tx, 'routine', series)) {
      await event(
        tx,
        g,
        recorded,
        'log',
        1,
        origin: 'routine:$series:$date',
        once: true,
      );
    }
  }

  static Future<void> activity(
    Transaction tx,
    String id,
    String title,
    List<List<int>> spans,
  ) async {
    final goals = await linked(tx, 'activity', title);
    if (goals.isEmpty) return;
    final end = DateTime.fromMillisecondsSinceEpoch(spans.last.last);
    final milliseconds = <DateTime, int>{};
    for (final span in spans) {
      var start = DateTime.fromMillisecondsSinceEpoch(span.first);
      final until = DateTime.fromMillisecondsSinceEpoch(span.last);
      while (start.isBefore(until)) {
        final day = Horizon.day.start(start);
        final next = Horizon.day.start(day, 1);
        final stop = next.isBefore(until) ? next : until;
        milliseconds[day] =
            (milliseconds[day] ?? 0) + stop.difference(start).inMilliseconds;
        start = stop;
      }
    }
    for (final g in goals) {
      if (g.metric == Metric.duration) {
        final scale = key(g.unit).startsWith('h') ? 3600000 : 60000;
        for (final part in milliseconds.entries) {
          await event(
            tx,
            g,
            part.key,
            'log',
            part.value / scale,
            origin: 'time:$id:${keyOf(part.key)}',
            once: true,
          );
        }
      } else {
        await event(tx, g, end, 'log', 1, origin: 'activity:$id', once: true);
      }
    }
  }
}
