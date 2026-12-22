/// Calendar labels use UTC midnight to avoid daylight-saving arithmetic.
/// Pass dates in the user's calendar zone. No instant conversion is performed.
DateTime _day(DateTime d) => DateTime.utc(d.year, d.month, d.day);

int _positive(int n) {
  if (n < 1) throw RangeError.value(n, "count", "Must be positive");
  return n;
}

Set<int> _days(Iterable<int> values) {
  final days = Set<int>.unmodifiable(values);
  if (days.isEmpty) throw ArgumentError('Select at least one weekday');
  for (final d in days) {
    RangeError.checkValueInInterval(d, 1, 7);
  }
  return days;
}

typedef _Context = ({DateTime day, DateTime start, DateTime? lastDone});

/// A rule returns the number of matching occurrences on one calendar date.
class Rule {
  final int Function(_Context) _count;
  const Rule._(this._count);

  /// Use a pure predicate for day tags, seasons and holidays.
  factory Rule.when(bool Function(DateTime) test) =>
      Rule._((c) => test(c.day) ? 1 : 0);

  factory Rule.dates(Iterable<DateTime> dates) {
    final selected = dates.map(_day).toSet();
    return Rule.when(selected.contains);
  }

  factory Rule.daily({int every = 1}) {
    _positive(every);
    return Rule._((c) => c.day.difference(c.start).inDays % every == 0 ? 1 : 0);
  }

  /// Weeks start on Monday. By default use the start date's weekday.
  factory Rule.weekly({int every = 1, Iterable<int>? weekdays}) {
    _positive(every);
    final days = weekdays == null ? null : _days(weekdays);
    return Rule._((c) {
      final selected =
          days?.contains(c.day.weekday) ?? (c.day.weekday == c.start.weekday);
      final offset = c.day.difference(c.start).inDays + c.start.weekday - 1;
      return selected && (offset ~/ 7) % every == 0 ? 1 : 0;
    });
  }

  /// Missing days (e.g. February 31) are skipped. A selector replaces the
  /// default day of month, e.g. the second-last Friday every three months.
  factory Rule.monthly({int every = 1, Rule? selector}) {
    _positive(every);
    return Rule._((c) {
      final months =
          (c.day.year - c.start.year) * 12 + c.day.month - c.start.month;
      if (months % every != 0) return 0;
      return selector?._count(c) ?? (c.day.day == c.start.day ? 1 : 0);
    });
  }

  factory Rule.yearly({int every = 1, Rule? selector}) =>
      Rule.monthly(every: 12 * _positive(every), selector: selector);

  /// Count matching days within each month, backwards for negative ordinals.
  /// For example, ordinal 2 with [6, 7] selects the second weekend day.
  factory Rule.nth(
    int ordinal, {
    Iterable<int> weekdays = const [1, 2, 3, 4, 5, 6, 7],
  }) {
    final days = _days(weekdays);
    RangeError.checkValueInInterval(ordinal.abs(), 1, 31);
    return Rule.when((d) {
      if (!days.contains(d.weekday)) return false;
      final step = ordinal > 0 ? -1 : 1;
      var rank = 1;
      var cursor = d.add(Duration(days: step));
      while (cursor.month == d.month) {
        if (days.contains(cursor.weekday)) rank++;
        cursor = cursor.add(Duration(days: step));
      }
      return rank == ordinal.abs();
    });
  }

  /// First due on start. Only an actual completion creates another due date.
  factory Rule.afterDays(int days) {
    _positive(days);
    return Rule._((c) {
      final last = c.lastDone;
      final due = last == null
          ? c.day == c.start
          : c.day.difference(last).inDays == days;
      return due ? 1 : 0;
    });
  }

  Rule or(Rule other, {bool allowDuplicates = false}) => Rule._((c) {
    final a = _count(c);
    final b = other._count(c);
    return allowDuplicates ? a + b : (a > b ? a : b);
  });

  Rule and(Rule condition) =>
      Rule._((c) => condition._count(c) > 0 ? _count(c) : 0);

  Rule except(Rule condition) =>
      Rule._((c) => condition._count(c) == 0 ? _count(c) : 0);

  factory Rule.choose(Rule condition, Rule yes, Rule no) =>
      Rule._((c) => (condition._count(c) > 0 ? yes : no)._count(c));
}

/// Project a bounded range without creating tasks or changing past records.
class Recurrence {
  final Rule rule;
  final DateTime start;
  final DateTime? until;
  final int? maxOccurrences;
  final int? maxCompletions;

  Recurrence({
    required this.rule,
    required DateTime start,
    DateTime? until,
    this.maxOccurrences,
    this.maxCompletions,
  }) : start = _day(start),
       until = until == null ? null : _day(until) {
    if (this.until?.isBefore(this.start) ?? false) {
      throw ArgumentError('End precedes start');
    }
    if (maxOccurrences != null) _positive(maxOccurrences!);
    if (maxCompletions != null) _positive(maxCompletions!);
  }

  /// Inclusive bounds. Supply the full completion history for this series,
  /// one entry per completion. Today's completion affects tomorrow onward.
  Iterable<DateTime> between(
    DateTime from,
    DateTime through, {
    Iterable<DateTime> completions = const [],
  }) sync* {
    final first = _day(from);
    final last = _day(through);
    final done = completions.map(_day).where((d) => !d.isBefore(start)).toList()
      ..sort();
    var completed = 0;
    var emitted = 0;
    // Count limits are relative to the entire series, even on later pages.
    var day = maxOccurrences == null && first.isAfter(start) ? first : start;
    while (!day.isAfter(last) && !(until?.isBefore(day) ?? false)) {
      while (completed < done.length && done[completed].isBefore(day)) {
        completed++;
      }
      if (maxCompletions != null && completed >= maxCompletions!) return;
      final count = rule._count((
        day: day,
        start: start,
        lastDone: completed == 0 ? null : done[completed - 1],
      ));
      for (var i = 0; i < count; i++) {
        if (!day.isBefore(first)) yield day;
        emitted++;
        if (emitted == maxOccurrences) return;
      }
      day = day.add(const Duration(days: 1));
    }
  }
}
