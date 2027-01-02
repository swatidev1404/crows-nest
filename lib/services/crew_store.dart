import 'schedule_book.dart';
import '../goals/commands.dart';
import '../goals/language.dart';
import '../goals/store.dart';
import '../goals/model.dart' show Progress;
import 'dart:convert';

import 'package:intl/intl.dart';
import 'package:sqflite/sqflite.dart';
import 'reminders.dart';

import 'activity_log.dart';
import 'crew_language.dart';
import 'gemma_planner.dart';
import 'greetings.dart';
import 'database_service.dart';
import 'routine_store.dart';
import 'day_context.dart';
import 'slash_commands.dart';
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
       WHERE l.member=? AND l.messageId < ? AND m.sender IN ('me','scheduler','greeting')
       ORDER BY l.messageId DESC LIMIT ?''',
      ['scheduler', limit, pageSize],
    );
  }

  Future<List<Progress>> goals() async {
    final db = await _db.database;
    return db.transaction((tx) => GoalStore.all(tx));
  }

  Future<MessageRow?> openChat(DateTime now) async {
    final db = await _db.database;
    return db.transaction<MessageRow?>((tx) async {
      final body = await Greetings.take(tx, now);
      if (body == null) return null;
      final hint = await GoalCommands.reviewHint(tx, now);
      return _append(tx, '$body$hint', greetingAt: now);
    });
  }

  Future<MessageRow> _append(
    Transaction tx,
    String body, {
    bool mine = false,
    DateTime? greetingAt,
    CalendarRoutine? draft,
    String? offer,
    String? actionPrompt,
  }) async {
    final row = <String, Object?>{
      'audience': captainName,
      'sender': mine ? 'me' : greetingAt == null ? 'scheduler' : 'greeting',
      'body': body,
      'sent': (greetingAt ?? DateTime.now()).millisecondsSinceEpoch,
      'draft': actionPrompt ?? (offer != null ? 'activity:$offer' : draft == null
          ? null
          : jsonEncode({
              ...ScheduleBook.data(draft),
              if(draft.id.isNotEmpty)...{
                'revision':await ScheduleBook.revision(tx,draft.id),
                'replaceFrom':dayKey(draft.effective),
              },
            })),
    };
    final id = await tx.insert('crew_messages', row);
    await tx.insert('crew_links', {'messageId': id, 'member': 'scheduler'});
    return {...row, 'id': id};
  }

  // Narrow grammar by design. Never send private messages to a remote model.
  static final _mention = RegExp(
    r'@(captain\s+redscarf\b|\w+)',
    caseSensitive: false,
  );

  Future<_Reply> _reply(String command, DateTime now, DateTime? selected, CalendarRoutine? original, {SlashRequest? slash}) async {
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
      if (items.isEmpty && activities.isEmpty) {
        return say('No $label for ${DateFormat.MMMd().format(date)}.');
      }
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
    final parsed = slash != null ? slash.schedule(now) : selected == null ? CrewLanguage.parse(command, now)
        : CrewLanguage.onDay(command, selected, original);
    final draft = parsed ?? await GemmaPlanner.propose(command, now);
    if (draft == null) {
      return say(
        'Try “Start reading”, “Log drink water” or “$scheduleExample”.',
      );
    }
    final intro = parsed == null ? 'Gemma draft · Check before saving\n'
        : original == null ? '' : 'Replace this and all later occurrences?\n';
    return say(await _summary(draft,intro),draft);
  }

  Future<String> _summary(CalendarRoutine draft,String intro) async {
    final date = draft.effective;
    final start = DateTime(date.year, date.month, date.day, 0, draft.minute);
    final end = start.add(Duration(minutes: draft.duration));
    final entries = await _routines.load(date);
    final blocks = await _db.getBlocksForDate(date);
    final overlaps = [
      for (final b in blocks)
        if (b.startTime.isBefore(end) && b.endTime.isAfter(start)) b.title,
      for (final e in entries)
        if (e.slot.seriesId != draft.id && e.outcome != 'skipped' &&
            e.slot.start.isBefore(end) &&
            e.slot.end.isAfter(start))
          e.title,
    ];
    final detail = overlaps.isEmpty
        ? 'No overlap found on the first day.'
        : 'First day overlaps with ${overlaps.join(", ")}.';
    return '$intro${draft.title}\n${DateFormat.yMMMd().add_jm().format(start)} · ${draft.duration} min · ${draft.cadence.name}\n$detail';
  }

  Future<ScheduleBook> schedules() => ScheduleBook.load();

  // A draft edit updates the same message. A saved edit produces a new
  // confirmation card, so Cancel never changes the active calendar.
  Future<MessageRow> reviewEdit(CalendarRoutine rule,{MessageRow? draft,ScheduledItem? saved})async{
    if((draft==null)==(saved==null))throw const FormatException('Choose a schedule to edit.');
    final previous=draft==null?null:jsonDecode(draft['draft'] as String) as Map<String,dynamic>;
    if(rule.id!=(previous?['series']??saved?.rule.id))throw const FormatException('Schedule mismatch.');
    final now=DateTime.now();
    final today=DateTime(now.year,now.month,now.day);
    final from=saved==null?previous!['replaceFrom'] as String?:
        dayKey(saved.date.isBefore(today)?today:saved.date);
    final encoded=jsonEncode({
      ...ScheduleBook.data(rule),
      if(rule.id.isNotEmpty)...{
        'revision':previous?['revision']??saved?.revision,'replaceFrom':from,
      },
    });
    final intro=rule.id.isEmpty?'Updated draft · Check before saving\n':
      'Replace the schedule from $from onward, including later edits?\n';
    final body=await _summary(rule,intro);
    final db=await _db.database;
    return db.transaction((tx) async{
      if(draft==null)return _append(tx,body,actionPrompt:encoded);
      final updates={'body':body,'draft':encoded};
      final count=await tx.update('crew_messages',updates,
        where:'id=? AND draft=? AND decision IS NULL',whereArgs:[draft['id'],draft['draft']]);
      if(count!=1)throw const FormatException('That draft changed. Reopen it to edit.');
      return {...draft,...updates};
    });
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

  Future<String> _exchange(String text, String reply, {DayRoutine? done}) async {
    final db = await _db.database;
    await db.transaction((tx) async {
      if (done != null) await _routines.recordIn(tx, done, complete: true);
      await _append(tx, text, mine: true);
      await _append(tx, reply);
    });
    if (done != null) await Reminders.refresh();
    return reply;
  }

  Future<String> _completeToday(String text, String name, DateTime now) async {
    final items = await _routines.load(now);
    final matches = items.where((e) => name.isEmpty ||
        e.title.toLowerCase().trim() == name.toLowerCase()).toList();
    final due = matches.where((e) => e.outcome == null && !e.slot.start.isAfter(now)).toList();
    if (name.isEmpty) {
      if (due.isEmpty) return _exchange(text, 'No active timer or due tasks. Use /log to record an activity.');
      return _exchange(text, 'Which task did you finish? Type its name after /done.\n' +
          due.map((e) => '/done ${e.title}').join('\n'));
    }
    if (matches.isEmpty) {
      throw const FormatException('No matching task today. Check /today or use /log for a separate activity.');
    }
    if (due.isEmpty) {
      throw const FormatException('That task is not due or was already handled. Check /today.');
    }
    if (due.length > 1) {
      throw const FormatException('Several tasks have that name. Choose the right time in /calendar.');
    }
    return _exchange(text, 'Completed ${due.single.title}.', done: due.single);
  }

  Future<String> send(String text, {DateTime? selected, CalendarRoutine? original}) async {
    final direct = text.trim();
    // Capture notes verbatim. Mentions and times in them are plain content.
    final input = selected == null ? GoalLanguage.natural(direct) ?? direct : direct;
    final raw = RegExp(r'^/(idea|note)s?\s', caseSensitive: false).hasMatch(input) ? input : commandFor(input);
    final slash = SlashRegistry.shared.parse(raw);
    final now = DateTime.now();
    if (selected == null && slash != null &&
        (GoalCommands.verbs.contains(slash.name) || slash.name == 'log' ||
          (slash.args.isNotEmpty && {'pause','resume'}.contains(slash.name)))) {
      final db = await _db.database;
      final result = await db.transaction((tx) async {
        final reply = await GoalCommands.run(tx, slash.name, slash.args, now);
        if (reply != null) {
          await _append(tx, text, mine: true);
          await _append(tx, reply);
        }
        return reply;
      });
      if (result != null) return result;
    }
    if (selected == null) {
      final name = slash?.name == 'name' ? slash!.args
          : slash == null ? Greetings.introduction(raw) : null;
      final toggle = slash?.name == 'greetings' ? slash!.args : null;
      if (name != null || toggle != null || Greetings.isHello(raw)) {
        final db = await _db.database;
        return db.transaction((tx) async {
          final reply = await Greetings.reply(tx, raw, now, name: name, toggle: toggle);
          await _append(tx, text, mine: true);
          await _append(tx, reply);
          return reply;
        });
      }
    }
    if (slash != null) {
      if (selected != null || slash.spec.opensPanel) {
        throw const FormatException('Use this command from the main chat.');
      }
      final handler = slash.spec.handler;
      if (handler != null) return _exchange(text, await handler(slash.args, now));
      if (slash.name == 'done') {
        final current = await timer();
        if (current == null || (slash.args.isNotEmpty && current.key != slash.args.toLowerCase())) {
          return _completeToday(text, slash.args, now);
        }
      }
    }
    final command = slash?.name ?? raw;
    if (selected == null && DayContext.accepts(command)) {
      await DayContext.save(command, DateTime.now());
      const message = 'Day Context updated. Check My Day.';
      final db = await _db.database;
      await db.transaction((tx) async { await _append(tx, message); });
      return message;
    }
    final activity = slash != null ? slash.activity
        : selected == null ? ActivityCommand.parse(command) : null;
    final db = await _db.database;
    // Query the agenda before opening the write transaction.
    final plan = activity == null ? await _reply(command, now, selected, original, slash: slash) : null;
    final running = activity != null &&
        (activity.action == ActivityAction.finish || activity.action == ActivityAction.completed)
        ? await ActivityLog.current(db) : null;
    final matchesTimer = running != null && activity != null &&
        (activity.title.isEmpty || activity.title.toLowerCase().trim() == running.key);
    final needsEnd = matchesTimer &&
        (activity.action == ActivityAction.finish || activity.action == ActivityAction.completed);
    final needsTime = activity != null && (needsEnd || activity.action == ActivityAction.start ||
        (activity.action == ActivityAction.instant && activity.minutes == 0) ||
        (activity.action == ActivityAction.completed && !matchesTimer));
    final needsChoice = activity == null && selected == null && plan?.draft == null &&
        CrewLanguage.agenda(command) == null && command.isNotEmpty && command.length <= 240;
    return db.transaction((tx) async {
      await _append(tx, text, mine: true);
      if (needsTime) {
        final kind = needsEnd ? 'end' : activity.action == ActivityAction.start ? 'start' : 'done';
        final title = needsEnd ? running.title : activity.title;
        final prompt = timePrompt(kind);
        await _append(tx, prompt, actionPrompt: 'activity-time:$kind:$title');
        return prompt;
      }
      if (needsChoice) {
        const prompt = 'How should I save this? Pick a goal, idea, note or log, or start a timer.';
        await _append(tx, prompt, actionPrompt: 'activity-choice:$command');
        return prompt;
      }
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

  static String timePrompt(String kind) => switch (kind) {
    'start' => 'Did you start now or earlier?',
    'end' => 'Did you finish the timer now or earlier?',
    _ => 'Was it done now or earlier?',
  };

  // A bare clock time refers to today; yesterday must be explicit.
  static DateTime earlierTime(String text, DateTime now) {
    final match = RegExp(
      r'^(?:(today|yesterday)\s+(?:at\s+)?)?(?:at\s+)?(\d{1,2})(?::(\d{2}))?\s*(am|pm)?$',
      caseSensitive: false,
    ).firstMatch(text.trim());
    if (match == null) throw const FormatException('Enter a time such as 8:30 am, 14:00 or yesterday at 9 pm.');
    var hour = int.parse(match[2]!);
    final minute = int.tryParse(match[3] ?? '') ?? 0;
    final suffix = match[4]?.toLowerCase();
    if (minute > 59 || (suffix != null && (hour < 1 || hour > 12)) ||
        (suffix == null && (hour > 23 || match[3] == null))) {
      throw const FormatException('Choose a valid time, for example 8:30 am or 14:00.');
    }
    if (suffix != null) hour = hour % 12 + (suffix == 'pm' ? 12 : 0);
    final date = DateTime(now.year, now.month, now.day - (match[1]?.toLowerCase() == 'yesterday' ? 1 : 0), hour, minute);
    if (date.isAfter(now)) throw const FormatException('That time is in the future. If you mean yesterday, say so.');
    return date;
  }

  Future<String> chooseActivity(MessageRow row, String choice, {String? enteredTime}) async {
    final draft = row['draft'] as String;
    final initial = draft.startsWith('activity-choice:');
    final match = RegExp(r'^activity-(time|earlier):(done|start|end):(.*)$', dotAll: true).firstMatch(draft);
    if (!initial && match == null) throw const FormatException('This activity choice is no longer available.');
    final stage = initial ? 'choice' : match![1]!;
    final kind = initial ? choice : match![2]!;
    final title = initial ? draft.substring('activity-choice:'.length) : match![3]!;
    final now = DateTime.now();
    final db = await _db.database;
    return db.transaction((tx) async {
      Future<void> resolve(String label) async {
        final changed = await tx.update('crew_messages', {'decision': label},
            where: 'id = ? AND draft = ? AND decision IS NULL', whereArgs: [row['id'], draft]);
        if (changed != 1) throw const FormatException('Already handled.');
      }
      if (choice == 'cancel') {
        await resolve('Cancelled');
        const prompt = 'Cancelled.';
        await _append(tx, prompt);
        return prompt;
      }
      if (!(initial && (choice == 'idea' || choice == 'note')) && kind != 'done' && kind != 'start' && kind != 'end') throw const FormatException('Choose Done or Start timer.');
      if (stage == 'choice' && (choice == 'idea' || choice == 'note')) {
        final reply = await GoalCommands.journal(tx, choice, title, now);
        await resolve(reply);
        await _append(tx, reply);
        return reply;
      }
      if (stage == 'choice' && (choice == 'done' || choice == 'start')) {
        await resolve(choice == 'done' ? 'Done' : 'Start timer');
        final prompt = timePrompt(kind);
        await _append(tx, prompt, actionPrompt: 'activity-time:$kind:$title');
        return prompt;
      }
      if (stage == 'time' && choice == 'earlier') {
        await resolve('Earlier time');
        const example = 'For example, 8:30 am or yesterday at 9 pm.';
        final prompt = kind == 'start' ? 'What time did you start? $example' : 'What time did you finish? $example';
        await _append(tx, prompt, actionPrompt: 'activity-earlier:$kind:$title');
        return prompt;
      }
      if (!(stage == 'time' && choice == 'now') && !(stage == 'earlier' && choice == 'time')) {
        throw const FormatException('Choose now or enter an earlier time.');
      }
      final eventAt = stage == 'earlier' ? earlierTime(enteredTime ?? '', now) : now;
      final timer = await ActivityLog.current(tx);
      if (kind == 'start' && timer != null) {
        throw const FormatException('Finish the existing timer before starting another.');
      }
      if (kind == 'end' && (timer == null || timer.key != title.toLowerCase().trim())) {
        throw const FormatException('That timer is no longer running.');
      }
      if (kind == 'end' && eventAt.isBefore(DateTime.fromMillisecondsSinceEpoch(timer!.spans.last.last))) {
        throw const FormatException('Finish time must be after the last start, pause or resume.');
      }
      await resolve(stage == 'earlier' ? DateFormat.yMMMd().add_jm().format(eventAt) : 'Now');
      if (stage == 'earlier') await _append(tx, enteredTime!, mine: true);
      final result = await ActivityLog.apply(tx,
          ActivityCommand(switch (kind) {
            'start' => ActivityAction.start,
            'end' => ActivityAction.finish,
            _ => ActivityAction.instant,
          }, title),
          now, occurredAt: eventAt);
      await _append(tx, result.text, offer: result.offer);
      return result.text;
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

  Future<MessageRow> repeatActivity(MessageRow row, Activity item, String choice, {
    required int minute, required int duration, Set<int> weekdays = const {},
  }) async {
    final db = await _db.database;
    final decision = await db.transaction((tx) async {
      final now = DateTime.now();
      final ids=<String>[];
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
          ids.add(await _routines.writeIn(tx, CalendarRoutine('', item.title, date, cadence, minute, duration)));
        }
        final names = times.map((day) => DateFormat.E().format(DateTime(2024, 1, day))).join(', ');
        final time = DateFormat.jm().format(DateTime(2024, 1, 1, 0, minute));
        label = 'Scheduled ${times.isEmpty ? choice : names} at $time.';
      }
      final patch={'decision':label,if(!skip)'draft':jsonEncode({'ids':ids})};
      final changed = await tx.update('crew_messages', patch,
          where: 'id = ? AND draft = ? AND decision IS NULL',
          whereArgs: [row['id'], 'activity:${item.id}']);
      if (changed != 1) throw const FormatException('Already handled.');
      await tx.insert('app_settings', {
        'key': 'repeat:${item.key}', 'value': skip ? choice : 'scheduled',
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      return {...row,...patch};
    });
    if (choice != 'later' && choice != 'never') await Reminders.refresh(ask: true);
    return decision;
  }

  Future<MessageRow> decide(MessageRow row, bool save) async {
    final db = await _db.database;
    final result=await db.transaction<MessageRow>((tx) async {
      final patch={'decision':save?'Saved to calendar':'Cancelled'};
      if(save){
        final data=jsonDecode(row['draft'] as String) as Map<String,dynamic>;
        final draft=CalendarRoutine.read(data);
        final id=await ScheduleBook.commit(tx,draft,data);
        patch['draft']=jsonEncode({...ScheduleBook.data(draft),'series':id});
      }
      final changed = await tx.update(
        'crew_messages',patch,
        where: 'id = ? AND decision IS NULL AND draft = ?',
        whereArgs: [row['id'],row['draft']],
      );
      if(changed!=1) throw const FormatException('This request changed or was already handled.');
      return {...row,...patch};
    });
    if(save) await Reminders.refresh(ask:true);
    return result;
  }
}
