import 'dart:math' as math;

// These are reporting windows, independent of the reminder engine's recurrence
// rules. Use local calendar boundaries and UTC date arithmetic for day counts.
enum Horizon {
  day,
  week,
  month,
  quarter,
  year;

  static Horizon parse(String text) {
    final key = text.toLowerCase().replaceFirst(
      RegExp(r'^(per |this |a |each |every )'),
      '',
    );
    if (key == 'daily') return day;
    return values.firstWhere(
      (h) => key == h.name || key == '${h.name}ly',
      orElse: () => throw const FormatException(
        'Choose day, week, month, quarter or year.',
      ),
    );
  }

  DateTime start(DateTime d, [int offset = 0]) => switch (this) {
    day => DateTime(d.year, d.month, d.day + offset),
    week => DateTime(d.year, d.month, d.day + 1 - d.weekday + 7 * offset),
    month => DateTime(d.year, d.month + offset),
    quarter => DateTime(d.year, 1 + 3 * ((d.month - 1) ~/ 3 + offset)),
    year => DateTime(d.year + offset),
  };
}

int days(DateTime a, DateTime b) => DateTime.utc(
  b.year,
  b.month,
  b.day,
).difference(DateTime.utc(a.year, a.month, a.day)).inDays;

String keyOf(DateTime d) => d.toIso8601String().substring(0, 10);
String qty(num n) => n.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
String clean(String s) => s.trim().replaceAll(RegExp(r'\s+'), ' ');
String key(String s) => clean(s).toLowerCase();

enum Metric {
  count,
  frequency,
  duration,
  value,
  average,
  limit,
  avoid,
  project,
}

typedef Row = Map<String, Object?>;

class Goal {
  final int id;
  final String title, unit;
  final Horizon period;
  final Metric metric;
  final double target, base;
  final DateTime created;
  final bool paused, carry;

  Goal(
    this.title,
    this.unit,
    this.period,
    this.metric,
    this.target,
    this.created, {
    this.id = 0,
    this.base = 0,
    this.paused = false,
    this.carry = false,
  });

  factory Goal.read(Row row) => Goal(
    row['title'] as String,
    row['unit'] as String,
    Horizon.values.byName(row['period'] as String),
    Metric.values.byName(row['metric'] as String),
    (row['target'] as num).toDouble(),
    DateTime.parse(row['created'] as String),
    id: row['id'] as int,
    base: (row['base'] as num).toDouble(),
    paused: row['paused'] == 1,
    carry: row['carry'] == 1,
  );

  Row get record => {
    'title': title,
    'nameKey': key(title),
    'unit': unit,
    'period': period.name,
    'metric': metric.name,
    'target': target,
    'base': base,
    'created': keyOf(created),
    'paused': paused ? 1 : 0,
    'carry': carry ? 1 : 0,
  };

  bool get sums => const {
    Metric.count,
    Metric.frequency,
    Metric.duration,
    Metric.limit,
  }.contains(metric);
  bool get divisible =>
      metric == Metric.duration || metric == Metric.limit || target % 1 != 0;
  bool get plannable => sums && metric != Metric.limit;
  String get label => switch (metric) {
    Metric.avoid => 'Avoid $title · check in each day',
    Metric.project => '$title · milestones',
    Metric.value => '$title · ${qty(base)} → ${qty(target)}',
    _ =>
      '$title · ${metric == Metric.limit
          ? "≤ "
          : metric == Metric.average
          ? "avg "
          : ""}${qty(target)} $unit',
  };
}

class Entry {
  final DateTime day;
  final String kind, label;
  final double value;
  Entry(this.day, this.kind, this.value, [this.label = '']);
  factory Entry.read(Row r) => Entry(
    DateTime.parse(r['day'] as String),
    r['kind'] as String,
    (r['amount'] as num).toDouble(),
    r['label'] as String,
  );
}

class Score {
  final double actual;
  final double? target;
  final String text;
  final double? fraction;
  final int samples;
  Score(this.actual, this.target, this.text, this.fraction, this.samples);
}

class Progress {
  final Goal goal;
  final List<Entry> entries; // insertion order breaks ties within one day
  Progress(this.goal, this.entries);

  Iterable<Entry> get logs => entries.where((e) => e.kind == 'log');
  List<Entry> get steps => entries.where((e) => e.kind == 'step').toList();
  List<Entry> get links =>
      entries.where((e) => e.kind.startsWith('link:')).toList();

  double sum(DateTime from, DateTime to) => logs
      .where((e) => !e.day.isBefore(from) && e.day.isBefore(to))
      .fold<double>(0, (n, e) => n + e.value);

  // Base periods reset. Optional carry only transfers a deficit, never a surplus.
  double mainTarget(DateTime at) {
    if (!goal.carry || !goal.plannable) return goal.target;
    final h = goal.period;
    final start = h.start(at);
    var debt = 0.0;
    final buckets = <DateTime, double>{};
    for (final e in logs) {
      buckets.update(
        h.start(e.day),
        (v) => v + e.value,
        ifAbsent: () => e.value,
      );
    }
    for (var d = h.start(goal.created); d.isBefore(start); d = h.start(d, 1)) {
      debt = math.max(0.0, debt + goal.target - (buckets[d] ?? 0));
    }
    return goal.target + debt;
  }

  double? targetAt(Horizon h, DateTime at) {
    final parent = goal.period;
    final total = mainTarget(at);
    if (h == parent) return total;
    if (h.index > parent.index || !goal.sums) return null;
    final start = parent.start(at), end = parent.start(at, 1);
    final from = h.start(at), until = h.start(at, 1);
    final custom = entries
        .where(
          (e) =>
              e.kind == 'plan:${h.name}' &&
              e.day == from &&
              e.label == keyOf(start),
        )
        .lastOrNull;
    if (custom != null) return custom.value;
    if (h == Horizon.month || h == Horizon.quarter) {
      final months = parent == Horizon.year ? 12 : 3;
      if (h == Horizon.quarter) {
        return List.generate(
          3,
          (i) => targetAt(Horizon.month, DateTime(from.year, from.month + i))!,
        ).fold<double>(0, (n, v) => n + v);
      }
      if (!goal.divisible) {
        final i = from.month - start.month;
        return (total * (i + 1) / months).roundToDouble() -
            (total * i / months).roundToDouble();
      }
      return total / months;
    }
    final lo = from.isBefore(start) ? start : from;
    final hi = until.isAfter(end) ? end : until;
    final share = total * days(lo, hi) / days(start, end);
    // Show actuals only for indivisible work without a meaningful subtarget.
    return !goal.divisible && share % 1 != 0 ? null : share;
  }

  Score score(Horizon h, DateTime at) {
    final start = h.start(at), end = h.start(at, 1);
    // A straddling week is clipped when viewed under a month, quarter or year.
    final clip = h.index < goal.period.index;
    final lo = clip && start.isBefore(goal.period.start(at))
        ? goal.period.start(at)
        : start;
    final hi = clip && end.isAfter(goal.period.start(at, 1))
        ? goal.period.start(at, 1)
        : end;
    final list = logs
        .where((e) => !e.day.isBefore(lo) && e.day.isBefore(hi))
        .toList();
    final n = list.length;
    final t = targetAt(h, at);
    final total = list.fold<double>(0, (s, e) => s + e.value);
    final u = goal.unit;
    final unit = u.isEmpty ? '' : ' $u';
    switch (goal.metric) {
      case Metric.value:
        final latest = logs
            .where((e) => e.day.isBefore(hi))
            .fold<Entry?>(
              null,
              (prev, e) => prev == null || !e.day.isBefore(prev.day) ? e : prev,
            );
        final value = latest?.value ?? goal.base;
        return Score(
          value,
          t,
          '${qty(value)}${t == null ? "" : " → ${qty(t)}"}$unit',
          t == null ? null : (value - goal.base) / (t - goal.base),
          n,
        );
      case Metric.average:
        final a = n == 0 ? 0.0 : total / n;
        return Score(
          a,
          t,
          n == 0
              ? 'No check-ins'
              : 'avg ${qty(a)}${t == null ? "" : " / ${qty(t)}"}$unit · $n logged',
          t == null || n == 0 ? null : a / t,
          n,
        );
      case Metric.avoid:
        final distinct = {for (final e in list) e.day: e.value};
        final wins = distinct.values.where((v) => v == 1).length;
        return Score(
          wins.toDouble(),
          null,
          distinct.isEmpty
              ? 'No check-ins'
              : '$wins / ${distinct.length} clear days',
          distinct.isEmpty ? null : wins / distinct.length,
          distinct.length,
        );
      case Metric.project:
        final finished = list.map((e) => key(e.label)).toSet();
        final pct = steps
            .where((s) => finished.contains(key(s.label)))
            .fold<double>(0, (s, e) => s + e.value);
        return Score(
          pct,
          t,
          '${qty(pct)}% · ${finished.length} milestones',
          pct / 100,
          n,
        );
      default:
        final ratio = t == null || t == 0 ? null : total / t;
        return Score(
          total,
          t,
          '${qty(total)}${t == null ? "" : " / ${qty(t)}"}$unit${goal.metric == Metric.limit ? " used" : ""}',
          ratio,
          n,
        );
    }
  }

  String pace(DateTime now) {
    if (goal.paused) return 'Paused';
    final h = goal.period;
    final s = score(h, now);
    if (goal.metric == Metric.limit) {
      final left = goal.target - s.actual;
      return '${qty(left.abs())} ${goal.unit} ${left < 0 ? "over limit" : "left"}';
    }
    if (goal.metric == Metric.avoid || goal.metric == Metric.average)
      return 'Based on logged check-ins only';
    if ((s.fraction ?? 0) >= 1) return 'Target reached';
    final start = h.start(now), end = h.start(now, 1);
    final t = s.target!;
    final time =
        (days(start, now) + (now.hour * 60 + now.minute) / 1440) /
        days(start, end);
    final expected = goal.base + (t - goal.base) * time;
    final status = (s.fraction ?? 0) + 0.00001 >= time
        ? 'On pace'
        : 'Behind pace';
    return '$status · expected ${qty(expected)} · ${qty((t - s.actual).abs())} left';
  }

  String detail(DateTime at) {
    final h = goal.period;
    final s = score(h, at);
    final lines = [
      '${goal.label} / ${h.name}',
      '${s.text}${s.fraction == null || goal.metric == Metric.project ? "" : " · ${qty(s.fraction! * 100)}%"}',
      pace(at),
      for (final p in Horizon.values.reversed)
        if (p != h) '${p.name} · ${score(p, at).text}',
      if (goal.plannable && h != Horizon.day)
        'Smaller targets show pace. Weeks start Monday.',
      if (goal.carry) 'Missed amounts carry forward.',
      for (final e in steps)
        '${logs.any((v) => key(v.label) == key(e.label) && h.start(v.day) == h.start(at)) ? "✓" : "○"} ${e.label} · ${qty(e.value)}%',
      for (final e in links) 'Linked ${e.kind.substring(5)} · ${e.label}',
    ];
    return lines.join('\n');
  }
}
