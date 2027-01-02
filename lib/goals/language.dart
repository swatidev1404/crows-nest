import 'model.dart';

class GoalLanguage {
  static const example =
      'Try /goal Read 24 books this year or /goal Exercise 4 times a week.';
  static final _period = RegExp(
    r'\s+(?:(?:a|per|this|every|each) )?(day|week|month|quarter|year|daily|weekly|monthly|quarterly|yearly)$',
    caseSensitive: false,
  );

  static double number(String s, {bool zero = false}) {
    final n = double.tryParse(s);
    if (n == null || !n.isFinite || n > 1e12 || n < 0 || (!zero && n == 0)) {
      throw const FormatException('Use a positive number up to one trillion.');
    }
    return n;
  }

  static String title(String s) {
    final result = clean(s);
    if (result.isEmpty ||
        result.length > 80 ||
        result.contains('|') ||
        result.startsWith('/')) {
      throw const FormatException(
        'Use a short name without a slash or vertical bar.',
      );
    }
    return result;
  }

  static Goal parse(String text, DateTime now) {
    var s = clean(text)
        .replaceFirst(RegExp(r'[.!]+$'), '')
        .replaceFirst(
          RegExp(r'^i (?:want|plan|aim) to ', caseSensitive: false),
          '',
        );
    final when = _period.firstMatch(s);
    if (when == null) throw const FormatException(example);
    final period = Horizon.parse(when[1]!);
    s = s.substring(0, when.start);
    final mode = RegExp(
      r'^(project|avoid|limit|average|maintain|rating|value|duration|count|frequency) (.+)$',
      caseSensitive: false,
    ).firstMatch(s);
    final type = mode?[1]?.toLowerCase();
    s = mode?[2] ?? s;
    final day = Horizon.day.start(now);
    if (type == 'project' || type == 'avoid') {
      return Goal(
        title(s),
        type == 'project' ? '%' : 'days',
        period,
        type == 'project' ? Metric.project : Metric.avoid,
        type == 'project' ? 100 : 1,
        day,
      );
    }
    final value = RegExp(
      r'^(.+?) (?:from )?([\d.]+) to ([\d.]+)(?: (.+))?$',
      caseSensitive: false,
    ).firstMatch(s);
    if (value != null &&
        (type == null || type == 'rating' || type == 'value')) {
      final base = number(value[2]!, zero: true),
          target = number(value[3]!, zero: true);
      if (base == target)
        throw const FormatException(
          'Pick a target different from your starting value.',
        );
      return Goal(
        title(value[1]!),
        value[4] ?? '',
        period,
        Metric.value,
        target,
        day,
        base: base,
      );
    }
    if (type == 'rating' || type == 'value')
      throw const FormatException('Try /goal Chess 1000 to 1500 yearly.');
    final m = RegExp(r'^(?:(.+?) )?([\d.]+)(?: (.+))?$').firstMatch(s);
    if (m == null || (m[1] == null && m[3] == null))
      throw const FormatException(example);
    final name = title(m[1] ?? m[3]!);
    final unit = clean(m[3] ?? 'times');
    final amount = number(m[2]!);
    final timed = const [
      'minute',
      'minutes',
      'min',
      'mins',
      'hour',
      'hours',
      'hr',
      'hrs',
    ].contains(key(unit));
    final metric = switch (type) {
      'average' || 'maintain' => Metric.average,
      'limit' => Metric.limit,
      'frequency' => Metric.frequency,
      'count' => Metric.count,
      'duration' => Metric.duration,
      _ =>
        timed
            ? Metric.duration
            : ['time', 'times', 'sessions', 'days'].contains(key(unit))
            ? Metric.frequency
            : Metric.count,
    };
    if (metric == Metric.duration && !timed)
      throw const FormatException('Use minutes or hours for a timer goal.');
    if (metric == Metric.frequency && amount % 1 != 0)
      throw const FormatException('Choose a whole number of sessions.');
    return Goal(name, unit, period, metric, amount, day);
  }

  static String? natural(String raw) {
    final capture = RegExp(
      r'^(idea|note|goal)\s*:\s*(.+)$',
      caseSensitive: false,
      dotAll: true,
    ).firstMatch(raw);
    if (capture != null) return '/${capture[1]!.toLowerCase()} ${capture[2]}';
    if (RegExp(
          r'^i (?:want|plan|aim) to ',
          caseSensitive: false,
        ).hasMatch(raw) &&
        RegExp(r'\d').hasMatch(raw) &&
        _period.hasMatch(raw.replaceFirst(RegExp(r'[.!]+$'), '')) &&
        !RegExp(
          r'\b(remind|schedule|at|am|pm)\b',
          caseSensitive: false,
        ).hasMatch(raw)) {
      return '/goal $raw';
    }
    return null;
  }
}
