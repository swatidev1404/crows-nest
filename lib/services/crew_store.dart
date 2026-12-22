import 'dart:convert';

import 'package:intl/intl.dart';
import 'package:sqflite/sqflite.dart';

import 'database_service.dart';
import 'routine_store.dart';

enum Member { scheduler, coach, tutor, finance }

enum CrewMode { active, mentionsOnly, paused, removed }

extension MemberDetails on Member {
  String get label => name[0].toUpperCase() + name.substring(1);
  String get example => switch (this) {
    Member.scheduler => 'Schedule reading daily at 8 pm for 20 min',
    Member.coach => 'Schedule walking weekdays at 7 am for 30 min',
    Member.tutor => 'Table of 17',
    Member.finance => 'Total 125 + 80 + 40',
  };
}

typedef MessageRow = Map<String, Object?>;
typedef _Reply = ({Member author, String body, CalendarRoutine? draft});

class CrewStore {
  final _db = DatabaseService();
  final _routines = RoutineStore();
  static const pageSize = 40;

  Future<Map<Member, CrewMode>> modes() async {
    final saved = jsonDecode(await _db.getSetting('crew.modes') ?? '{}') as Map;
    return {
      for (final m in Member.values)
        m: CrewMode.values.byName(saved[m.name] ?? 'active'),
    };
  }

  Future<void> update(Map<Member, CrewMode> values) => _db.setSetting(
    'crew.modes',
    jsonEncode({for (final e in values.entries) e.key.name: e.value.name}),
  );

  Future<List<MessageRow>> page(Member? filter, {int? before}) async {
    final db = await _db.database;
    final limit = before ?? 9007199254740991;
    if (filter == null)
      return db.query(
        'crew_messages',
        where: 'id < ?',
        whereArgs: [limit],
        orderBy: 'id DESC',
        limit: pageSize,
      );
    return db.rawQuery(
      '''SELECT m.* FROM crew_links l
       JOIN crew_messages m ON m.id=l.messageId
       WHERE l.member=? AND l.messageId < ?
       ORDER BY l.messageId DESC LIMIT ?''',
      [filter.name, limit, pageSize],
    );
  }

  Future<void> _append(
    Transaction tx,
    Member? sender,
    String body,
    Set<Member> audience, {
    CalendarRoutine? draft,
  }) async {
    final id = await tx.insert('crew_messages', {
      'audience': audience.map((m) => m.label).join(', '),
      'sender': sender?.name ?? 'me',
      'body': body,
      'sent': DateTime.now().millisecondsSinceEpoch,
      'draft': draft == null
          ? null
          : jsonEncode({
              'series': '',
              'effective': dayKey(draft.effective),
              'title': draft.title,
              'cadence': draft.cadence.name,
              'minute': draft.minute,
              'duration': draft.duration,
            }),
    });
    for (final m in audience) {
      await tx.insert('crew_links', {'messageId': id, 'member': m.name});
    }
  }

  // Narrow grammar by design. Never send private messages to a remote model.
  static final _mention = RegExp(r'@(\w+)');
  static final _fitness = RegExp(
    r'\b(workouts?|exercise|gym|walk|walking|run|running|yoga)\b',
    caseSensitive: false,
  );
  static final _schedule = RegExp(
    r'^(?:schedule|add)\s+(.+?)\s+(today|tomorrow|daily|weekdays|weekly|fortnightly|monthly|yearly)\s+at\s+(\d{1,2})(?::([0-5]\d))?\s*(am|pm)?(?:\s+for\s+(\d{1,4})\s*(?:min|mins|minutes?))?[.!]?$',
    caseSensitive: false,
  );

  CalendarRoutine? _parse(String input, DateTime now) {
    final match = _schedule.firstMatch(input);
    if (match == null) return null;
    var hour = int.parse(match[3]!);
    final suffix = match[5]?.toLowerCase();
    if (suffix != null) {
      if (hour < 1 || hour > 12) return null;
      hour = hour % 12 + (suffix == 'pm' ? 12 : 0);
    }
    final minute = hour * 60 + int.parse(match[4] ?? '0');
    final duration = int.parse(match[6] ?? '30');
    if (duration < 1 || minute + duration > 1440) return null;
    final when = match[2]!.toLowerCase();
    final cadence = ['today', 'tomorrow'].contains(when)
        ? Cadence.once
        : Cadence.values.byName(when);
    var date = DateTime(
      now.year,
      now.month,
      now.day + (when == 'tomorrow' ? 1 : 0),
    );
    if (cadence == Cadence.weekdays) {
      while (date.weekday > 5) {
        date = DateTime(date.year, date.month, date.day + 1);
      }
    }
    return CalendarRoutine(
      '',
      match[1]!.trim(),
      date,
      cadence,
      minute,
      duration,
    );
  }

  Future<_Reply> _reply(
    Member member,
    String command,
    DateTime now, {
    required bool coordinated,
  }) async {
    _Reply say(String body, [CalendarRoutine? draft]) =>
        (author: member, body: body, draft: draft);
    final lower = command.toLowerCase();
    if (member == Member.tutor) {
      final m = RegExp(r'^table (?:of )?(\d{1,3})$').firstMatch(lower);
      if (m == null)
        return say('Try “${member.example}” for multiplication practice.');
      final n = int.parse(m[1]!);
      return say(
        [for (int i = 1; i <= 10; i++) '$n × $i = ${n * i}'].join('\n'),
      );
    }
    if (member == Member.finance) {
      if (!RegExp(
        r'^total\s+\d{1,9}(?:\.\d{1,2})?(?:\s*\+\s*\d{1,9}(?:\.\d{1,2})?)*$',
      ).hasMatch(lower)) {
        return say('I can add amounts in rupees. Try “${member.example}”.');
      }
      final paise = lower
          .substring(5)
          .split('+')
          .fold<int>(
            0,
            (sum, v) => sum + (double.parse(v.trim()) * 100).round(),
          );
      return say('Total ₹${(paise / 100).toStringAsFixed(2)}');
    }
    if (['today', 'tomorrow', 'yesterday', 'my day'].contains(lower)) {
      final date = DateTime(
        now.year,
        now.month,
        now.day +
            (lower == 'tomorrow'
                ? 1
                : lower == 'yesterday'
                ? -1
                : 0),
      );
      final items = (await _routines.load(date))
          .where((r) => member != Member.coach || _fitness.hasMatch(r.title));
      final label = member == Member.coach ? 'workouts' : 'routines';
      if (items.isEmpty)
        return say('No $label for ${DateFormat.MMMd().format(date)}.');
      return say(
        [
          '${DateFormat.MMMd().format(date)} · $label',
          for (final item in items)
            '${DateFormat.jm().format(item.slot.start)}  ${item.title}${item.outcome != null
                ? ' · ${item.outcome}'
                : item.conflict
                ? ' · conflict'
                : ''}',
        ].join('\n'),
      );
    }
    final draft = _parse(command, now);
    if (draft == null)
      return say(
        'Try “${member.example}” or ask for today, tomorrow or yesterday.',
      );
    if (coordinated && member == Member.coach) {
      if (!_fitness.hasMatch(draft.title)) {
        return say(
          'Scheduler has the plan. I can also show your workouts for today.',
        );
      }
      return say(
        'I’ll include ${draft.title} in your workout list once you confirm it with Scheduler.',
      );
    }
    final date = draft.effective;
    final start = DateTime(date.year, date.month, date.day, 0, draft.minute);
    final end = start.add(Duration(minutes: draft.duration));
    final entries = await _routines.load(date);
    final blocks = await _db.getBlocksForDate(date);
    final overlaps = [
      for (final b in blocks)
        if (b.startTime.isBefore(end) && b.endTime.isAfter(start)) b.title,
      for (final e in entries)
        if (e.outcome != 'skipped' &&
            e.slot.start.isBefore(end) &&
            e.slot.end.isAfter(start))
          e.title,
    ];
    final detail = overlaps.isEmpty
        ? 'No overlap found on the first day.'
        : 'First day overlaps with ${overlaps.join(", ")}.';
    return say(
      '${draft.title}\n${DateFormat.yMMMd().add_jm().format(start)} · ${draft.duration} min · ${draft.cadence.name}\n$detail',
      draft,
    );
  }

  /// Explicit mentions take precedence over automatic routing in All.
  Future<void> send(
    String text,
    Member? filter,
    Map<Member, CrewMode> modes,
  ) async {
    final targets = <Member>{};
    for (final mention in _mention.allMatches(text)) {
      final name = mention[1]!.toLowerCase();
      final m = Member.values.where((e) => e.name == name).firstOrNull;
      if (m == null || modes[m] == CrewMode.removed)
        throw FormatException('Unknown crew member @$name.');
      targets.add(m);
    }
    if (filter != null) {
      if (targets.any((m) => m != filter))
        throw const FormatException('Choose All to message other members.');
      targets.add(filter);
    }
    final command = text.replaceAll(_mention, '').trim();
    if (targets.isEmpty) {
      final lower = command.toLowerCase();
      final primary = lower.startsWith('table ')
          ? Member.tutor
          : lower.startsWith('total ')
          ? Member.finance
          : Member.scheduler;
      if (modes[primary] == CrewMode.active) targets.add(primary);
      if (_fitness.hasMatch(command) && modes[Member.coach] == CrewMode.active)
        targets.add(Member.coach);
    }
    if (targets.isEmpty || targets.any((m) => modes[m] == CrewMode.paused)) {
      throw const FormatException(
        'Select an active member or resume them in Manage crew.',
      );
    }
    final now = DateTime.now();
    final both =
        targets.contains(Member.scheduler) && targets.contains(Member.coach);
    final replies = <_Reply>[];
    for (final member in targets) {
      replies.add(await _reply(member, command, now, coordinated: both));
    }
    final db = await _db.database;
    await db.transaction((tx) async {
      await _append(tx, null, text, targets);
      for (final r in replies) {
        await _append(tx, r.author, r.body, {r.author}, draft: r.draft);
      }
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
