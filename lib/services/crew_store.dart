import 'dart:convert';

import 'package:intl/intl.dart';
import 'package:sqflite/sqflite.dart';

import 'activity_log.dart';
import 'crew_language.dart';
import 'database_service.dart';
import 'routine_store.dart';
import 'day_context.dart';
const captainName = 'Captain Redscarf';
const scheduleExample = 'Remind me to read every day at 8 pm for 20 minutes';

typedef MessageRow = Map<String, Object?>;
typedef _Reply = ({String body, CalendarRoutine? draft});

class CrewStore {
  final _db = DatabaseService();
  final _routines = RoutineStore();
  static const pageSize = 40;

  // Retain the existing channel ID so older backups still show the captain's chat.
  Future<List<MessageRow>> page({int? before}) async {
    final db = await _db.database;
    final limit = before ?? 9007199254740991;
    return db.rawQuery(
      '''SELECT m.* FROM crew_links l
       JOIN crew_messages m ON m.id=l.messageId
       WHERE l.member=? AND l.messageId < ? AND m.sender IN ('me','scheduler')
       ORDER BY l.messageId DESC LIMIT ?''',
      ['scheduler', limit, pageSize],
    );
  }

  Future<void> _append(
    Transaction tx,
    String body, {
    bool mine = false,
    CalendarRoutine? draft,
    String? offer,
  }) async {
    final id = await tx.insert('crew_messages', {
      'audience': captainName,
      'sender': mine ? 'me' : 'scheduler',
      'body': body,
      'sent': DateTime.now().millisecondsSinceEpoch,
      'draft': offer != null ? 'activity:$offer' : draft == null
          ? null
          : jsonEncode({
              'series': draft.id,
              'effective': dayKey(draft.effective),
              'title': draft.title,
              'cadence': draft.cadence.name,
              'minute': draft.minute,
              'duration': draft.duration,
            }),
    });
    await tx.insert('crew_links', {'messageId': id, 'member': 'scheduler'});
  }

  // Narrow grammar by design. Never send private messages to a remote model.
  static final _mention = RegExp(
    r'@(captain\s+redscarf\b|\w+)',
    caseSensitive: false,
  );

  Future<_Reply> _reply(String command, DateTime now, DateTime? selected, CalendarRoutine? original) async {
    _Reply say(String body, [CalendarRoutine? draft]) => (body: body, draft: draft);
    final agenda = CrewLanguage.agenda(command);
    if (agenda != null && selected == null) {
      final date = DateTime(
        now.year,
        now.month,
        now.day +
            (agenda == 'tomorrow'
                ? 1
                : agenda == 'yesterday'
                ? -1
                : 0),
      );
      final items = await _routines.load(date);
      const label = 'routines';
      final activities = await ActivityLog.day(date);
      if (items.isEmpty && activities.isEmpty)
        return say('No $label for ${DateFormat.MMMd().format(date)}.');
      return say(
        [
          '${DateFormat.MMMd().format(date)} · $label',
          if (activities.isNotEmpty) ...[
            'Logged',
            for (final a in activities) a.label,
            if (items.isNotEmpty) 'Planned',
          ],
          for (final item in items)
            '${DateFormat.jm().format(item.slot.start)}  ${item.title}${item.outcome != null
                ? ' · ${item.outcome}'
                : item.conflict
                ? ' · conflict'
                : ''}',
        ].join('\n'),
      );
    }
    final draft = selected == null ? CrewLanguage.parse(command, now)
        : CrewLanguage.onDay(command, selected, original);
    if (draft == null)
      return say(
        'Try “Start reading”, “Log drink water” or “$scheduleExample”.',
      );
    final date = draft.effective;
    final start = DateTime(date.year, date.month, date.day, 0, draft.minute);
    final end = start.add(Duration(minutes: draft.duration));
    final entries = await _routines.load(date);
    final blocks = await _db.getBlocksForDate(date);
    final overlaps = [
      for (final b in blocks)
        if (b.startTime.isBefore(end) && b.endTime.isAfter(start)) b.title,
      for (final e in entries)
        if (e.slot.seriesId != original?.id && e.outcome != 'skipped' &&
            e.slot.start.isBefore(end) &&
            e.slot.end.isAfter(start))
          e.title,
    ];
    final detail = overlaps.isEmpty
        ? 'No overlap found on the first day.'
        : 'First day overlaps with ${overlaps.join(", ")}.';
    final intro = original == null ? '' : 'Replace this and all later occurrences?\n';
    return say(
      '$intro${draft.title}\n${DateFormat.yMMMd().add_jm().format(start)} · ${draft.duration} min · ${draft.cadence.name}\n$detail',
      draft,
    );
  }

  static String commandFor(String text) {
    for (final mention in _mention.allMatches(text)) {
      final name = mention[1]!.toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
      if (!const ['scheduler', 'redscarf', 'captain redscarf'].contains(name)) {
        throw const FormatException('Just tell Captain Redscarf what you want to do.');
      }
    }
    return text.replaceAll(_mention, '').trim();
  }

  Future<String> send(String text, {DateTime? selected, CalendarRoutine? original}) async {
    final command = commandFor(text);
    if (selected == null && DayContext.accepts(command)) {
      await DayContext.save(command, DateTime.now());
      const message = 'Day Context updated. Check My Day.';
      final db = await _db.database;
      await db.transaction((tx) async { await _append(tx, message); });
      return message;
    }
    final activity = selected == null ? ActivityCommand.parse(command) : null;
    final now = DateTime.now();
    final db = await _db.database;
    // Query the agenda before opening the write transaction.
    final plan = activity == null ? await _reply(command, now, selected, original) : null;
    return db.transaction((tx) async {
      await _append(tx, text, mine: true);
      if (activity != null) {
        final response = await ActivityLog.apply(tx, activity, now);
        await _append(tx, response.text, offer: response.offer);
        return response.text;
      }
      final reply = plan!;
      await _append(tx, reply.body, draft: reply.draft);
      return reply.body;
    });
  }

  Future<Activity?> timer() async => ActivityLog.current(await _db.database);

  Future<Activity> offered(MessageRow row) async {
    final db = await _db.database;
    final id = (row['draft'] as String).substring('activity:'.length);
    final rows = await db.query('activities', where: 'id = ?', whereArgs: [id]);
    if (rows.isEmpty) throw const FormatException('This log is no longer available.');
    return Activity.read(rows.single);
  }

  Future<String> repeatActivity(MessageRow row, Activity item, String choice, {
    required int minute, required int duration, Set<int> weekdays = const {},
  }) async {
    final db = await _db.database;
    return db.transaction((tx) async {
      final now = DateTime.now();
      final skip = choice == 'later' || choice == 'never';
      var label = choice == 'never' ? 'Won’t ask again.' : 'Just logged.';
      if (!skip) {
        if (minute < 0 || duration <= 0 || minute + duration > 1440) {
          throw const FormatException('Choose a time and duration that fit within one day.');
        }
        final times = weekdays.toList()..sort();
        final cadence = times.isEmpty ? Cadence.values.byName(choice) : Cadence.weekly;
        for (final weekday in times.isEmpty ? [0] : times) {
          var date = DateTime(now.year, now.month, now.day + 1);
          while ((weekday != 0 && date.weekday != weekday) ||
              (cadence == Cadence.weekdays && date.weekday > 5)) {
            date = DateTime(date.year, date.month, date.day + 1);
          }
          await _routines.writeIn(tx, CalendarRoutine('', item.title, date, cadence, minute, duration));
        }
        final names = times.map((day) => DateFormat.E().format(DateTime(2024, 1, day))).join(', ');
        final time = DateFormat.jm().format(DateTime(2024, 1, 1, 0, minute));
        label = 'Scheduled ${times.isEmpty ? choice : names} at $time.';
      }
      final changed = await tx.update('crew_messages', {'decision': label},
          where: 'id = ? AND draft = ? AND decision IS NULL',
          whereArgs: [row['id'], 'activity:${item.id}']);
      if (changed != 1) throw const FormatException('Already handled.');
      await tx.insert('app_settings', {
        'key': 'repeat:${item.key}', 'value': skip ? choice : 'scheduled',
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      return label;
    });
  }

  Future<void> decide(MessageRow row, bool save) async {
    final db = await _db.database;
    await db.transaction((tx) async {
      final changed = await tx.update(
        'crew_messages',
        {'decision': save ? 'Saved to calendar' : 'Cancelled'},
        where: 'id = ? AND decision IS NULL AND draft IS NOT NULL',
        whereArgs: [row['id']],
      );
      if (changed != 1)
        throw const FormatException('This request has already been handled.');
      if (save) {
        final draft = CalendarRoutine.read(
          jsonDecode(row['draft'] as String) as Map<String, dynamic>,
        );
        if (dayKey(draft.effective).compareTo(dayKey(DateTime.now())) < 0) {
          throw const FormatException(
            'That day has passed. Send a new request.',
          );
        }
        await _routines.writeIn(tx, draft);
      }
    });
  }
}
