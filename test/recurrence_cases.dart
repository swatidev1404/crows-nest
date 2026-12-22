import '../lib/scheduling/recurrence.dart';

DateTime jan(int day) => DateTime.utc(2026, 1, day);
final monday = Rule.weekly(weekdays: [DateTime.monday]);
final holiday = Rule.dates([jan(5)]);
final weekdays = Rule.weekly(weekdays: [1, 2, 3, 4, 5]);

void check(
  Rule rule,
  List<int> expected, {
  int start = 1,
  int from = 1,
  int through = 31,
  int? until,
  int? limit,
  int? completedLimit,
  List<int> done = const [],
}) {
  final schedule = Recurrence(
    rule: rule,
    start: jan(start),
    until: until == null ? null : jan(until),
    maxOccurrences: limit,
    maxCompletions: completedLimit,
  );
  final actual = schedule
      .between(jan(from), jan(through), completions: done.map(jan))
      .toList();
  sameDates(actual, expected.map(jan).toList());
}

void sameDates(List<DateTime> actual, List<DateTime> expected) {
  if (actual.length != expected.length ||
      actual.asMap().entries.any((e) => e.value != expected[e.key])) {
    throw StateError('Expected $expected, got $actual');
  }
}

final cases = <String, void Function()>{
  'OR merges overlaps': () => check(monday.or(holiday), [5, 12, 19, 26]),
  'explicit duplicates': () =>
      check(monday.or(holiday, allowDuplicates: true), [5, 5, 12, 19, 26]),
  'AND intersects': () => check(monday.and(holiday), [5]),
  'EXCEPT holiday': () =>
      check(weekdays.except(holiday), [1, 2, 6, 7], through: 7),
  'seasonal switch with rain exclusion': () {
    final summer = Rule.when((d) => d.month == 1);
    final winter = Rule.weekly(weekdays: [1, 4]);
    check(
      Rule.choose(
        summer,
        Rule.daily(every: 2),
        winter,
      ).except(Rule.dates([jan(29)])),
      [27, 31, 33, 36],
      from: 27,
      through: 38,
    );
  },
  'alternate weeks cross month boundaries': () => check(
    Rule.weekly(every: 2, weekdays: [1, 5]),
    [2, 12, 16, 26, 30, 40],
    through: 41,
  ),
  'second-last Friday': () => check(Rule.nth(-2, weekdays: [5]), [23]),
  'first weekday': () =>
      check(Rule.nth(1, weekdays: [1, 2, 3, 4, 5]), [1, 33], through: 40),
  'second weekend day': () => check(Rule.nth(2, weekdays: [6, 7]), [4]),
  'last day': () => check(Rule.nth(-1), [31, 59], through: 60),
  'monthly skips missing dates': () =>
      check(Rule.monthly(), [31, 90], start: 31, through: 90),
  'yearly leap day': () {
    final start = DateTime.utc(2024, 2, 29);
    sameDates(
      Recurrence(
        rule: Rule.yearly(),
        start: start,
      ).between(start, DateTime.utc(2028, 3)).toList(),
      [start, DateTime.utc(2028, 2, 29)],
    );
  },
  'explicit dates ignore time and repeated inputs': () =>
      check(Rule.dates([DateTime(2026, 1, 3, 23), jan(3), jan(9)]), [3, 9]),
  'no invented future completions': () => check(Rule.afterDays(7), [1]),
  'late completion shifts next due date': () =>
      check(Rule.afterDays(7), [1, 11, 19], done: [12, 4]),
  'completion before query window': () =>
      check(Rule.afterDays(7), [11], from: 9, done: [4]),
  'inclusive end': () => check(Rule.daily(), [2, 3], start: 2, until: 3),
  'occurrence cap across calendar pages': () =>
      check(monday, [12], from: 10, limit: 2),
  'completion limit counts actual finishes': () =>
      check(Rule.daily(), [1, 2, 3, 4], done: [2, 4], completedLimit: 2),
  'invalid intervals fail immediately': () {
    for (final create in [
      () => Rule.daily(every: 0),
      () => Rule.nth(0),
      () => Rule.weekly(weekdays: [8]),
      () => Rule.afterDays(-1),
    ]) {
      try {
        create();
      } on ArgumentError {
        continue;
      }
      throw StateError('Accepted invalid rule');
    }
  },
};

/// Run without Flutter using dart test/recurrence_cases.dart.
void main() {
  for (final entry in cases.entries) {
    entry.value();
    print('PASS ${entry.key}');
  }
}
