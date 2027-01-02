import '../goals/store.dart';
import 'dart:convert';

import 'package:intl/intl.dart';
import 'package:sqflite/sqflite.dart';

import 'database_service.dart';
import 'routine_store.dart';

enum ActivityAction { instant, completed, start, pause, resume, finish, elapsed, week }

class ActivityCommand {
  final ActivityAction action;
  final String title;
  final int minutes;
  const ActivityCommand(this.action, [this.title = '', this.minutes = 0]);

  static ActivityCommand? parse(String text) {
    final input = text.trim().replaceAll(RegExp(r'\s+'), ' ')
        .replaceFirst(RegExp(r'[.!?]+$'), '')
        .replaceFirst(RegExp(r"^(?:please |i just |i |i['’]m )", caseSensitive: false), '');
    if (input.isEmpty || input.length > 240) return null;
    final lower = input.toLowerCase();
    if (RegExp(r'^(done|stop|end|finish|finished|all done)( tracking| timer| the timer| it)?$').hasMatch(lower)) {
      return const ActivityCommand(ActivityAction.finish);
    }
    if (RegExp(r'^(pause|resume)( tracking| timer| the timer| it)?$').hasMatch(lower)) {
      return ActivityCommand(lower.startsWith('pause') ? ActivityAction.pause : ActivityAction.resume);
    }
    if (['status', 'how long', 'what am i tracking'].contains(lower)) {
      return const ActivityCommand(ActivityAction.elapsed);
    }
    final weekly = RegExp(r'^how much time did i spend (?:on )?(.+?) this week$', caseSensitive: false).firstMatch(input);
    if (weekly != null) return ActivityCommand(ActivityAction.week, weekly[1]!);
    if (RegExp(r'\b(tomorrow|yesterday|daily|weekly|every|weekdays|later|at \d|in \d|next|last night|ago)\b').hasMatch(lower)) return null;
    final past = RegExp(
      r'^(?:spent|logged) (\d{1,4}|an?|one|half an) (hours?|hrs?|minutes?|mins?) (?:on )?(.+)$',
      caseSensitive: false,
    ).firstMatch(input);
    if (past != null) {
      final hours = past[2]!.toLowerCase().startsWith('h');
      final n = past[1]!.toLowerCase();
      final minutes = n == 'half an' && hours ? 30 : (int.tryParse(n) ?? 1) * (hours ? 60 : 1);
      if (minutes < 1 || minutes > 1440) return null;
      return ActivityCommand(ActivityAction.instant, past[3]!, minutes);
    }
    final stop = RegExp(r'^(?:stop|finish|end|finished)(?: tracking)? (?:my )?(.+)$', caseSensitive: false).firstMatch(input);
    if (stop != null) return ActivityCommand(ActivityAction.finish, stop[1]!);
    final start = RegExp(r'^(?:start|started|starting|track|begin)(?: tracking| timing)? (?:my )?(.+)$', caseSensitive: false).firstMatch(input);
    if (start != null && !['tracking', 'timer', 'the timer'].contains(start[1]!.toLowerCase())) {
      return ActivityCommand(ActivityAction.start, start[1]!);
    }
    final started = RegExp(r'^(.+?) (started|done|finished)$', caseSensitive: false).firstMatch(input);
    if (started != null && !lower.startsWith('mark ')) {
      return ActivityCommand(started[2]!.toLowerCase() == 'started' ? ActivityAction.start : ActivityAction.completed, started[1]!);
    }
    final done = RegExp(r'^(?:log|completed|done[:]?|just did|mark) (.+?)(?: (?:as )?done)?$', caseSensitive: false).firstMatch(input);
    final title = done?[1] ?? input;
    final key = title.toLowerCase();
    if (['drink water', 'drank water', 'drank some water', 'had water', 'drinking water'].contains(key)) {
      return const ActivityCommand(ActivityAction.instant, 'Drink water');
    }
    if (key.startsWith('took ') || key.startsWith('take vitamin ')) {
      return ActivityCommand(ActivityAction.instant, 'Take ' + title.substring(5));
    }
    if (done != null) return ActivityCommand(ActivityAction.instant, title);
    return null;
  }
}

String activeTime(Duration duration) {
  final minutes = duration.inMinutes;
  if (minutes == 0) return '${duration.inSeconds} sec';
  if (minutes < 60) return '$minutes min';
  return '${duration.inHours} hr ${minutes % 60} min';
}

class ActivitySlice {
  final String title;
  final DateTime start, end;
  final bool instant, running, open;
  const ActivitySlice(this.title, this.start, this.end, this.instant, this.running, {this.open = false});
  String get label => instant
      ? '${DateFormat.jm().format(start)} · $title'
      : '${DateFormat.jm().format(start)} – ${running ? "now" : DateFormat.jm().format(end)} · $title · ${activeTime(end.difference(start))}';
}

class Activity {
  final String id, title, state;
  // Closed spans are [start, end]. Only the last running span has no end.
  final List<List<int>> spans;
  Activity(this.id, this.title, this.state, this.spans);

  factory Activity.read(Map<String, Object?> row) => Activity(
    row['id'] as String, row['title'] as String, row['state'] as String,
    [for (final span in jsonDecode(row['spans'] as String) as List) List<int>.from(span)],
  );

  DateTime get start => DateTime.fromMillisecondsSinceEpoch(spans.first.first);
  String get key => title.toLowerCase().trim();
  bool get running => state == 'running';
  bool get instant => state == 'instant';
  Map<String, Object?> get record => {
    'id': id, 'title': title, 'nameKey': key, 'state': state,
    'started': spans.first.first,
    'ended': running ? null : spans.last.last, 'spans': jsonEncode(spans),
  };

  Activity change(ActivityAction action, DateTime now) {
    final ms = now.millisecondsSinceEpoch;
    if (ms < spans.last.last) throw const FormatException('Check the device clock before continuing.');
    final updated = [for (final span in spans) [...span]];
    if (action == ActivityAction.resume && state == 'paused') {
      updated.add([ms]);
      return Activity(id, title, 'running', updated);
    }
    if ((action == ActivityAction.pause && running) ||
        (action == ActivityAction.finish && (running || state == 'paused'))) {
      if (running) updated.last.add(ms);
      return Activity(id, title, action == ActivityAction.pause ? 'paused' : 'finished', updated);
    }
    throw FormatException('$title is already $state.');
  }

  Duration elapsed(DateTime now) => Duration(milliseconds: spans.fold<int>(
    0, (n, span) => n + ((span.length == 1 ? now.millisecondsSinceEpoch : span.last) - span.first),
  ));

  Iterable<ActivitySlice> between(DateTime from, DateTime until, DateTime now) sync* {
    for (final span in spans) {
      final begin = DateTime.fromMillisecondsSinceEpoch(span.first);
      final end = span.length == 1 ? now : DateTime.fromMillisecondsSinceEpoch(span.last);
      if (!begin.isBefore(until) || end.isBefore(from) ||
          (end == from && begin.isBefore(from))) continue;
      yield ActivitySlice(title, begin.isBefore(from) ? from : begin,
          end.isAfter(until) ? until : end, instant, span.length == 1 && now.isBefore(until),
          open: running || state == 'paused');
    }
  }
}

typedef ActivityReply = ({String text, String? offer});

class ActivityLog {
  static Future<Activity?> current(DatabaseExecutor db) async {
    final rows = await db.query('activities', where: "state IN ('running','paused')", limit: 1);
    return rows.isEmpty ? null : Activity.read(rows.single);
  }

  static Future<List<ActivitySlice>> day(DateTime date) async {
    final db = await DatabaseService().database;
    final from = DateTime(date.year, date.month, date.day);
    final until = DateTime(date.year, date.month, date.day + 1);
    final now = DateTime.now();
    final rows = await db.query('activities',
        where: 'started < ? AND (ended IS NULL OR ended >= ?)',
        whereArgs: [until.millisecondsSinceEpoch, from.millisecondsSinceEpoch]);
    return [for (final row in rows) ...Activity.read(row).between(from, until, now)]
        ..sort((a, b) => a.start.compareTo(b.start));
  }

  static Future<ActivityReply> apply(Transaction tx, ActivityCommand command, DateTime now, {DateTime? occurredAt}) async {
    ActivityReply say(String text, [String? offer]) => (text: text, offer: offer);
    final action = command.action;
    final ms = now.millisecondsSinceEpoch;
    if (action == ActivityAction.week) {
      final from = DateTime(now.year, now.month, now.day - now.weekday + 1);
      final rows = await tx.query('activities', where: 'nameKey = ? AND (ended IS NULL OR ended >= ?)',
          whereArgs: [command.title.toLowerCase(), from.millisecondsSinceEpoch]);
      var total = Duration.zero;
      for (final row in rows) {
        for (final part in Activity.read(row).between(from, now, now)) {
          total += part.end.difference(part.start);
        }
      }
      return say('${command.title} since Monday: ${activeTime(total)} tracked.');
    }
    final currentTimer = await current(tx);
    late Activity item;
    final namedDone = action == ActivityAction.completed;
    if (action == ActivityAction.start || action == ActivityAction.instant ||
        (namedDone && currentTimer?.key != command.title.toLowerCase())) {
      if (currentTimer != null && action == ActivityAction.start) {
        return say('Still tracking ${currentTimer.title}. Say “Done” before starting another timer.');
      }
      final eventMs = (occurredAt ?? now).millisecondsSinceEpoch;
      if (eventMs > ms) throw const FormatException('Choose a time in the past.');
      final start = eventMs - command.minutes * 60000;
      final running = action == ActivityAction.start;
      item = Activity(now.microsecondsSinceEpoch.toString(), command.title.trim(),
          running ? 'running' : command.minutes == 0 ? 'instant' : 'finished',
          [running ? [eventMs] : [start, eventMs]]);
      await tx.insert('activities', item.record);
      if (running) return say('Started ${item.title} at ${DateFormat.jm().format(item.start)}. Say “Pause” or “Done”.');
    } else {
      if (currentTimer == null) return say('No timer running. Say “Starting my workout” or “Log drink water”.');
      if (action == ActivityAction.finish && command.title.isNotEmpty &&
          command.title.toLowerCase() != currentTimer.key) {
        return say('The running timer is for ${currentTimer.title}. Say “Done” to finish it.');
      }
      if (action == ActivityAction.elapsed) {
        return say('${currentTimer.title} · ${currentTimer.state} · ${activeTime(currentTimer.elapsed(now))}');
      }
      item = currentTimer.change(namedDone ? ActivityAction.finish : action,
          action == ActivityAction.finish || namedDone ? (occurredAt ?? now) : now);
      await tx.update('activities', item.record, where: 'id = ?', whereArgs: [item.id]);
      if (action != ActivityAction.finish && !namedDone) {
        return say('${item.title} ${item.running ? "resumed" : "paused"}. ${activeTime(item.elapsed(now))} so far.');
      }
    }
    await GoalStore.activity(tx, item.id, item.title, item.spans);
    final when = DateFormat.jm().format(item.start);
    final result = item.instant ? 'Logged ${item.title} at $when.' :
        'Logged ${item.title} · ${activeTime(item.elapsed(now))}, starting at $when.';
    final pref = await tx.query('app_settings', where: 'key = ?', whereArgs: ['repeat:${item.key}']);
    final policy = pref.isEmpty ? '' : pref.first['value'] as String;
    if (policy == 'never' || policy == 'scheduled') return say(result);
    if (policy == 'asked' || policy == 'suggested') return say(result);
    final existing = await tx.rawQuery(
      """SELECT 1 FROM routine_versions v WHERE v.title = ? COLLATE NOCASE
         AND v.cadence NOT IN ('once','stopped') AND NOT EXISTS (
           SELECT 1 FROM routine_versions n WHERE n.series = v.series
           AND n.effective > v.effective) LIMIT 1""", [item.title]);
    if (existing.isNotEmpty) return say(result);

    final recent = await tx.query('activities',
        where: "nameKey = ? AND started >= ? AND state IN ('instant','finished')",
        whereArgs: [item.key, DateTime(now.year, now.month, now.day - 6).millisecondsSinceEpoch]);
    final days = <String>{};
    for (final row in recent) {
      final date = DateTime.fromMillisecondsSinceEpoch(row['started'] as int);
      if (((date.hour - item.start.hour) * 60 + date.minute - item.start.minute).abs() <= 45) {
        days.add(dayKey(date));
      }
    }
    final pattern = days.length >= 4;
    if (policy.isNotEmpty && !(policy == 'later' && pattern)) return say(result);
    await tx.insert('app_settings', {'key': 'repeat:${item.key}', 'value': pattern ? 'suggested' : 'asked'},
        conflictAlgorithm: ConflictAlgorithm.replace);
    final question = pattern
        ? 'That’s ${days.length} days around $when in the past week. Make it a routine?'
        : 'Want to make this a routine?';
    return say('$result $question Repeat at $when, or pick days and a time.', item.id);
  }
}
