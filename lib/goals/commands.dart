import 'dart:math' as math;
import 'package:sqflite/sqflite.dart';
import '../models/journal_note.dart';
import 'language.dart';
import 'model.dart';
import 'store.dart';

class GoalCommands {
  static const verbs = {
    'goal',
    'goals',
    'progress',
    'review',
    'breakdown',
    'rebalance',
    'link',
    'unlink',
    'step',
    'carry',
    'idea',
    'note',
    'ideas',
    'notes',
    'undo',
  };
  static const intro =
      'What would you love to do? Try /goal Read 24 books this year. Then use /log Read 1 when you finish a book.';

  static Future<String> journal(
    Transaction tx,
    String verb,
    String text,
    DateTime now,
  ) async {
    final tag = verb.startsWith('idea') ? 'Idea' : 'Note';
    if (verb.endsWith('s')) {
      final found = await tx.query(
        'journal_notes',
        where: 'tag=? AND instr(lower(content), ?) > 0',
        whereArgs: [tag, text.toLowerCase()],
        orderBy: 'timestamp DESC, id DESC',
        limit: 21,
      );
      if (found.isEmpty)
        return 'No matching ${verb} yet. Try /${tag.toLowerCase()} followed by your text.';
      return [
        for (final r in found.take(20))
          '${(r["timestamp"] as String).split("T").first} · ${r["content"]}',
        if (found.length > 20)
          'Showing 20 newest. Add a keyword to /$verb to narrow this down.',
      ].join('\n');
    }
    if (text.trim().isEmpty)
      throw FormatException('What should I save as a ${tag.toLowerCase()}?');
    final note = JournalNote(
      date: Horizon.day.start(now),
      timestamp: now,
      content: text.trim(),
      tag: tag,
    );
    await tx.insert('journal_notes', note.toMap());
    return '$tag saved. Find it in /${tag.toLowerCase()}s.';
  }

  static Future<String?> run(
    Transaction tx,
    String verb,
    String args,
    DateTime now,
  ) async {
    if (const {'idea', 'note', 'ideas', 'notes'}.contains(verb))
      return journal(tx, verb, args, now);
    if (verb == 'goal') {
      final g = GoalLanguage.parse(args, now);
      if ((await tx.query(
        'crew_goals',
        where: 'nameKey=?',
        whereArgs: [key(g.title)],
      )).isNotEmpty) {
        throw FormatException(
          'You already have a goal called ${g.title}. Use /progress ${g.title}.',
        );
      }
      await tx.insert('crew_goals', g.record);
      final hint = switch (g.metric) {
        Metric.project => '/step ${g.title} 30 Design',
        Metric.avoid => '/log ${g.title} clear or /log ${g.title} missed',
        Metric.value => '/log ${g.title} ${qty(g.base)}',
        Metric.duration =>
          '/link ${g.title} to ${g.title} to count future timers',
        _ => '/log ${g.title} 1',
      };
      return 'Got it! ${g.label} / ${g.period.name}.\nTry $hint.\nSee your plan with /progress ${g.title}.';
    }
    if (verb == 'review') return review(await GoalStore.all(tx), args, now);
    if (verb == 'goals' || (verb == 'progress' && args.isEmpty)) {
      final goals = await GoalStore.all(tx);
      if (goals.isEmpty) return intro;
      return [
        for (final p in goals)
          '${p.goal.title} · ${p.goal.period.name}\n${p.score(p.goal.period, now).text} · ${p.pace(now)}',
      ].join('\n\n');
    }
    if (verb == 'log') return log(tx, args, now);
    if (verb == 'link') return link(tx, args, now);
    if (verb == 'step') {
      final m = RegExp(r'^(.+?) (\d+(?:\.\d+)?)%? (.+)$').firstMatch(args);
      if (m == null) throw const FormatException('Try /step Launch 30 Design.');
      final p = await GoalStore.get(tx, m[1]!);
      final weight = GoalLanguage.number(m[2]!);
      final label = GoalLanguage.title(m[3]!);
      if (p.goal.metric != Metric.project)
        throw const FormatException('Add milestones to a project goal.');
      if (p.steps.any((e) => key(e.label) == key(label)))
        throw const FormatException('That milestone already exists.');
      final total = weight + p.steps.fold<double>(0, (a, e) => a + e.value);
      if (total > 100.000001)
        throw const FormatException('Milestone weights must fit within 100%.');
      await GoalStore.event(tx, p.goal, now, 'step', weight, label: label);
      return 'Added $label · ${qty(weight)}%. ${qty(100 - total)}% left to assign. Finish it with /log ${p.goal.title} | $label.';
    }
    if (verb == 'rebalance' || verb == 'breakdown')
      return plan(tx, args, now, verb == 'rebalance');
    final toggle = verb == 'carry'
        ? RegExp(r'^(.+) (on|off)$', caseSensitive: false).firstMatch(args)
        : null;
    if (verb == 'carry' && toggle == null)
      throw const FormatException('Try /carry Read on or /carry Read off.');
    final p = await GoalStore.get(tx, toggle?[1] ?? args);
    final g = p.goal;
    switch (verb) {
      case 'progress':
        return p.detail(now);
      case 'pause':
      case 'resume':
        await tx.update(
          'crew_goals',
          {'paused': verb == 'pause' ? 1 : 0},
          where: 'id=?',
          whereArgs: [g.id],
        );
        return '${g.title} ${verb == 'pause' ? 'paused' : 'resumed'}. Your timer is unchanged.';
      case 'carry':
        if (!g.plannable)
          throw const FormatException(
            'Only totals and session targets can carry forward.',
          );
        final enabled = key(toggle![2]!) == 'on';
        await tx.update(
          'crew_goals',
          {'carry': enabled ? 1 : 0},
          where: 'id=?',
          whereArgs: [g.id],
        );
        return enabled
            ? 'Missed amounts from past ${g.period.name}s now count towards ${g.title}.'
            : '${g.title} resets each ${g.period.name}.';
      case 'unlink':
        await tx.delete(
          'goal_events',
          where: "goal=? AND kind IN ('link:activity','link:routine')",
          whereArgs: [g.id],
        );
        return 'Unlinked ${g.title}. Earlier progress stays in your history.';
      case 'undo':
        final last = await tx.query(
          'goal_events',
          where: "goal=? AND kind='log' AND origin IS NULL",
          whereArgs: [g.id],
          orderBy: 'id DESC',
          limit: 1,
        );
        if (last.isEmpty)
          throw const FormatException('No manual goal entry to undo.');
        await tx.delete(
          'goal_events',
          where: 'id=?',
          whereArgs: [last.first['id']],
        );
        return 'Undid your last manual entry for ${g.title} from ${last.first["day"]}.';
      default:
        throw const FormatException('Try /goals.');
    }
  }

  static Future<String?> log(Transaction tx, String args, DateTime now) async {
    final parts = args.split('|');
    if (parts.length > 2)
      throw const FormatException('Try /log Launch | Design.');
    final match = RegExp(
      r'^(.+) ([0-9]+(?:\.[0-9]+)?|clear|missed)$',
      caseSensitive: false,
    ).firstMatch(args);
    if (parts.length == 1 && match == null)
      return null; // Regular activity log.
    final name = parts.length == 2 ? parts.first : match![1]!;
    final raw = parts.length == 2 ? parts.last.trim() : match![2]!;
    if (parts.length == 1 &&
        (await tx.query(
          'crew_goals',
          where: 'nameKey=?',
          whereArgs: [key(name)],
        )).isEmpty)
      return null;
    final p = await GoalStore.get(tx, name);
    final g = p.goal;
    if (g.paused)
      throw FormatException('Resume this goal with /resume ${g.title}.');
    double amount;
    String label = '';
    if (g.metric == Metric.project) {
      final step = p.steps.where((e) => key(e.label) == key(raw)).firstOrNull;
      if (step == null)
        throw FormatException('Choose a milestone from /progress ${g.title}.');
      if (p.logs.any(
        (e) =>
            key(e.label) == key(raw) &&
            g.period.start(e.day) == g.period.start(now),
      )) {
        throw const FormatException('That milestone is already complete.');
      }
      amount = step.value;
      label = step.label;
    } else if (g.metric == Metric.avoid) {
      if (!['clear', 'missed'].contains(key(raw)))
        throw const FormatException('Use clear or missed for this check-in.');
      amount = key(raw) == 'clear' ? 1 : 0;
    } else {
      amount = GoalLanguage.number(raw, zero: !g.plannable);
      if (g.metric == Metric.frequency && amount % 1 != 0)
        throw const FormatException('Use a whole number of sessions.');
    }
    await GoalStore.event(tx, g, now, 'log', amount, label: label);
    final next = Progress(g, [
      ...p.entries,
      Entry(Horizon.day.start(now), 'log', amount, label),
    ]);
    return '${g.title} · ${next.score(g.period, now).text} this ${g.period.name}.\n${next.pace(now)}';
  }

  static Future<String> link(Transaction tx, String args, DateTime now) async {
    final m = RegExp(
      r'^(.+?) (?:to|\|) (?:(routine|activity) )?(.+)$',
      caseSensitive: false,
    ).firstMatch(args);
    if (m == null)
      throw const FormatException(
        'Try /link Study to Reading or /link Walks to routine Walk.',
      );
    final p = await GoalStore.get(tx, m[1]!);
    final g = p.goal;
    final kind = m[2]?.toLowerCase() ?? 'activity';
    final label = GoalLanguage.title(m[3]!);
    if (!g.plannable || (kind == 'routine' && g.metric == Metric.duration)) {
      throw const FormatException(
        'Link sessions or totals to a completion, or hours and minutes to a timer.',
      );
    }
    if (p.links.isNotEmpty)
      throw FormatException('Already linked. Use /unlink ${g.title} first.');
    var source = label;
    if (kind == 'routine') {
      final rows = await tx.rawQuery(
        """SELECT v.series FROM routine_versions v WHERE v.cadence!='stopped'
        AND NOT EXISTS(SELECT 1 FROM routine_versions x WHERE x.series=v.series AND x.effective>v.effective)
        AND v.title=? COLLATE NOCASE""",
        [label],
      );
      if (rows.length != 1)
        throw const FormatException(
          'Choose one uniquely named calendar routine.',
        );
      source = rows.single['series'] as String;
    }
    await GoalStore.event(
      tx,
      g,
      now,
      'link:$kind',
      0,
      label: label,
      origin: 'link:$kind:${key(source)}',
    );
    return '${g.title} will count ${g.metric == Metric.duration ? "active ${g.unit} from finished timers" : "one per future completion"} for $label.';
  }

  // This runs inside the once-a-day greeting. No notification or alarm.
  static Future<String> reviewHint(Transaction tx, DateTime now) async {
    final active = await tx.query(
      'crew_goals',
      columns: ['created'],
      where: 'paused=0',
      orderBy: 'created',
      limit: 1,
    );
    if (active.isEmpty) return '';
    const setting = 'crew.goalReview';
    final rows = await tx.query(
      'app_settings',
      where: 'key=?',
      whereArgs: [setting],
    );
    final previous = DateTime.tryParse(
      (rows.firstOrNull?['value'] ?? active.first['created']) as String,
    );
    await tx.insert('app_settings', {
      'key': setting,
      'value': keyOf(now),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    if (previous == null) return '';
    for (final h in [
      Horizon.year,
      Horizon.quarter,
      Horizon.month,
      Horizon.week,
    ]) {
      if (previous.isBefore(h.start(now)) &&
          !previous.isBefore(h.start(now, -1))) {
        return '\nWant to see how last ${h.name} went? Try /review last ${h.name}.';
      }
    }
    return '';
  }

  static String review(List<Progress> goals, String args, DateTime now) {
    final last = key(args).startsWith('last ');
    final h = args.isEmpty
        ? Horizon.week
        : Horizon.parse(key(args).replaceFirst(RegExp('^last '), ''));
    final date = last ? h.start(now, -1) : now;
    final prior = h.start(date, -1);
    final lines = <String>[];
    for (final p in goals) {
      final g = p.goal;
      if (!g.created.isBefore(h.start(date, 1))) continue;
      final current = p.score(h, date);
      final older = p.score(h, prior);
      final compare = g.created.isBefore(h.start(date))
          ? ' · previous ${older.text}'
          : '';
      lines.add(
        '${g.title} · ${current.text}$compare${g.paused ? " · paused" : ""}',
      );
    }
    return lines.isEmpty
        ? 'No goals for this ${h.name}. $intro'
        : '${last ? "Last" : "This"} ${h.name} · from ${keyOf(h.start(date))}\n${lines.join("\n")}';
  }

  static Future<String> plan(
    Transaction tx,
    String args,
    DateTime now,
    bool rebalance,
  ) async {
    final apply = rebalance && key(args).endsWith(' apply');
    final custom = rebalance
        ? null
        : RegExp(
            r'^(.+) (daily|weekly|monthly|quarterly|day|week|month|quarter) (\d+(?:\.\d+)?)$',
            caseSensitive: false,
          ).firstMatch(args);
    final name = apply
        ? args.substring(0, args.length - 6)
        : custom?[1] ?? args;
    final p = await GoalStore.get(tx, name);
    final g = p.goal;
    final h = g.period;
    if (!rebalance && custom == null) return p.detail(now);
    if (!g.plannable || h == Horizon.day)
      throw const FormatException(
        'Choose a weekly or longer total, duration or frequency goal.',
      );
    final child = custom != null
        ? Horizon.parse(custom[2]!)
        : h.index >= Horizon.quarter.index
        ? Horizon.month
        : Horizon.day;
    if (child.index >= h.index)
      throw const FormatException(
        'Pick a shorter target period than the main goal.',
      );
    final from = child.start(now);
    final stop = h.start(now, 1);
    final dates = <DateTime>[];
    for (var d = from; d.isBefore(stop); d = child.start(d, 1)) {
      dates.add(d);
    }
    final completed = p.sum(h.start(now), from);
    final remaining = math.max(0.0, p.mainTarget(now) - completed);
    final fixed = custom == null ? null : GoalLanguage.number(custom[3]!);
    if (fixed == null && p.score(h, now).actual >= p.mainTarget(now))
      return 'Target reached! Nothing to redistribute.';
    final values = <double>[];
    for (var i = 0; i < dates.length; i++) {
      final share = remaining / dates.length;
      final amount =
          fixed ??
          (g.divisible || remaining % 1 != 0
              ? share
              : (share * (i + 1)).ceilToDouble() - (share * i).ceilToDouble());
      values.add(amount);
      if (apply || custom != null) {
        await GoalStore.event(
          tx,
          g,
          dates[i],
          'plan:${child.name}',
          amount,
          label: keyOf(h.start(now)),
        );
      }
    }
    final preview = [
      for (var i = 0; i < math.min(5, dates.length); i++)
        '${keyOf(dates[i])} · ${qty(values[i])} ${g.unit}',
    ];
    return [
      '${g.title} · ${apply || custom != null ? "Updated" : "Proposed"} ${child.name} targets through ${keyOf(Horizon.day.start(stop, -1))}',
      ...preview,
      if (dates.length > 5) '… ${dates.length - 5} more',
      'Includes work already logged this ${child.name}. Main target unchanged.',
      if (!apply && custom == null)
        'To accept, send /rebalance ${g.title} apply',
    ].join('\n');
  }
}
