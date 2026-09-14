import 'dart:convert';
import 'package:intl/intl.dart';

enum WeatherRuleType {
  none,
  monthPeriod,
  monthDays,
  weekdays,
  nthWeekday,
  intervalWeeks,
  quarterly,
}

enum MonthPeriodType {
  firstWeek, // Days 1 to 7
  lastWeek,  // Last 7 days of the month
  midMonth,  // Days 10 to 20
  lastNDays, // Last N days (e.g. last 3 days)
  firstNDays,// First N days (e.g. first 5 days)
  customRange, // Days startDay to endDay
}

class WeatherTagRule {
  final WeatherRuleType type;
  
  // Month Period parameters
  final MonthPeriodType? periodType;
  final int? periodParamN; // e.g. N for lastNDays
  final int? periodStartDay; // for customRange
  final int? periodEndDay;   // for customRange

  // Month Days parameters (e.g. 1st, 15th, last day)
  final List<int> specificDays;
  final bool isLastDayOfMonth;

  // Weekdays parameters (1 = Monday, 7 = Sunday)
  final List<int> weekdays;

  // Nth Weekday parameters (e.g. 1st Monday = ordinal: 1, weekday: 1; last Friday = ordinal: -1, weekday: 5)
  final int? ordinal; // 1 = 1st, 2 = 2nd, 3 = 3rd, 4 = 4th, -1 = Last
  final int? nthWeekday; // 1 = Mon ... 7 = Sun

  // Interval Weeks parameters
  final int? intervalWeeks; // e.g. every 2 weeks
  final DateTime? anchorDate;

  // Months filter (1 = Jan ... 12 = Dec, empty = all months)
  final List<int> allowedMonths;

  const WeatherTagRule({
    this.type = WeatherRuleType.none,
    this.periodType,
    this.periodParamN,
    this.periodStartDay,
    this.periodEndDay,
    this.specificDays = const [],
    this.isLastDayOfMonth = false,
    this.weekdays = const [],
    this.ordinal,
    this.nthWeekday,
    this.intervalWeeks,
    this.anchorDate,
    this.allowedMonths = const [],
  });

  /// Evaluates whether a given date matches this weather rule
  bool matches(DateTime date) {
    if (type == WeatherRuleType.none) return false;

    // Filter by allowed months if specified
    if (allowedMonths.isNotEmpty && !allowedMonths.contains(date.month)) {
      return false;
    }

    final year = date.year;
    final month = date.month;
    final day = date.day;
    final weekday = date.weekday;
    final totalDaysInMonth = _getDaysInMonth(year, month);

    switch (type) {
      case WeatherRuleType.none:
        return false;

      case WeatherRuleType.monthPeriod:
        final pType = periodType ?? MonthPeriodType.firstWeek;
        switch (pType) {
          case MonthPeriodType.firstWeek:
            return day >= 1 && day <= 7;
          case MonthPeriodType.lastWeek:
            return day > (totalDaysInMonth - 7);
          case MonthPeriodType.midMonth:
            return day >= 10 && day <= 20;
          case MonthPeriodType.lastNDays:
            final n = periodParamN ?? 3;
            return day > (totalDaysInMonth - n);
          case MonthPeriodType.firstNDays:
            final n = periodParamN ?? 5;
            return day >= 1 && day <= n;
          case MonthPeriodType.customRange:
            final start = periodStartDay ?? 1;
            final end = periodEndDay ?? 7;
            return day >= start && day <= end;
        }

      case WeatherRuleType.monthDays:
        if (isLastDayOfMonth && day == totalDaysInMonth) {
          return true;
        }
        if (specificDays.contains(day)) {
          return true;
        }
        return false;

      case WeatherRuleType.weekdays:
        return weekdays.contains(weekday);

      case WeatherRuleType.nthWeekday:
        if (nthWeekday == null || ordinal == null) return false;
        if (weekday != nthWeekday) return false;

        if (ordinal == -1) {
          // Last occurrence of this weekday in the month
          return (day + 7) > totalDaysInMonth;
        } else {
          // 1st, 2nd, 3rd, 4th occurrence
          final targetOccurrence = ordinal!;
          final actualOccurrence = ((day - 1) ~/ 7) + 1;
          return actualOccurrence == targetOccurrence;
        }

      case WeatherRuleType.intervalWeeks:
        if (intervalWeeks == null || intervalWeeks! <= 0 || anchorDate == null) return false;
        if (weekdays.isNotEmpty && !weekdays.contains(weekday)) return false;
        
        final diffDays = date.difference(DateTime(anchorDate!.year, anchorDate!.month, anchorDate!.day)).inDays;
        if (diffDays < 0) return false;
        final weekDiff = diffDays ~/ 7;
        return (weekDiff % intervalWeeks!) == 0;

      case WeatherRuleType.quarterly:
        // Jan 1, Apr 1, Jul 1, Oct 1 (or specific days in quarter start months)
        final isQuarterMonth = [1, 4, 7, 10].contains(month);
        if (!isQuarterMonth) return false;
        if (specificDays.isNotEmpty) {
          return specificDays.contains(day);
        }
        return day >= 1 && day <= 7; // First week of quarter
    }
  }

  /// Calculates next N matching dates starting from a given date for live forecast preview
  List<DateTime> getNextOccurrences({DateTime? from, int count = 5}) {
    if (type == WeatherRuleType.none) return [];

    final results = <DateTime>[];
    DateTime cursor = from ?? DateTime.now();
    cursor = DateTime(cursor.year, cursor.month, cursor.day);

    int daysChecked = 0;
    const maxSearchDays = 730; // 2 years limit

    while (results.length < count && daysChecked < maxSearchDays) {
      if (matches(cursor)) {
        results.add(cursor);
      }
      cursor = cursor.add(const Duration(days: 1));
      daysChecked++;
    }

    return results;
  }

  /// Human readable summary
  String get description {
    switch (type) {
      case WeatherRuleType.none:
        return 'Manual selection only';

      case WeatherRuleType.monthPeriod:
        switch (periodType ?? MonthPeriodType.firstWeek) {
          case MonthPeriodType.firstWeek:
            return 'First week of month (Days 1–7)';
          case MonthPeriodType.lastWeek:
            return 'Last week of month (Last 7 days)';
          case MonthPeriodType.midMonth:
            return 'Mid-month (Days 10–20)';
          case MonthPeriodType.lastNDays:
            return 'Last ${periodParamN ?? 3} days of month';
          case MonthPeriodType.firstNDays:
            return 'First ${periodParamN ?? 5} days of month';
          case MonthPeriodType.customRange:
            return 'Days ${periodStartDay ?? 1} to ${periodEndDay ?? 7} of month';
        }

      case WeatherRuleType.monthDays:
        final parts = <String>[];
        if (specificDays.isNotEmpty) {
          parts.add('Days: ${specificDays.join(", ")}');
        }
        if (isLastDayOfMonth) {
          parts.add('Last day of month');
        }
        return parts.isEmpty ? 'Specific days' : parts.join(' & ');

      case WeatherRuleType.weekdays:
        if (weekdays.length == 5 &&
            weekdays.contains(1) &&
            weekdays.contains(2) &&
            weekdays.contains(3) &&
            weekdays.contains(4) &&
            weekdays.contains(5)) {
          return 'Every Weekday (Mon–Fri)';
        }
        if (weekdays.length == 2 && weekdays.contains(6) && weekdays.contains(7)) {
          return 'Every Weekend (Sat–Sun)';
        }
        const names = ['', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
        return 'Every ${weekdays.map((w) => names[w]).join(", ")}';

      case WeatherRuleType.nthWeekday:
        const ordNames = {-1: 'Last', 1: '1st', 2: '2nd', 3: '3rd', 4: '4th'};
        const dayNames = ['', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
        final ord = ordNames[ordinal] ?? '${ordinal}th';
        final dayName = dayNames[nthWeekday ?? 1];
        return '$ord $dayName of every month';

      case WeatherRuleType.intervalWeeks:
        return 'Every ${intervalWeeks ?? 2} weeks';

      case WeatherRuleType.quarterly:
        return 'Quarterly (Jan, Apr, Jul, Oct)';
    }
  }

  static int _getDaysInMonth(int year, int month) {
    return DateTime(year, month + 1, 0).day;
  }

  Map<String, dynamic> toMap() {
    return {
      'type': type.name,
      if (periodType != null) 'periodType': periodType!.name,
      if (periodParamN != null) 'periodParamN': periodParamN,
      if (periodStartDay != null) 'periodStartDay': periodStartDay,
      if (periodEndDay != null) 'periodEndDay': periodEndDay,
      'specificDays': specificDays,
      'isLastDayOfMonth': isLastDayOfMonth,
      'weekdays': weekdays,
      if (ordinal != null) 'ordinal': ordinal,
      if (nthWeekday != null) 'nthWeekday': nthWeekday,
      if (intervalWeeks != null) 'intervalWeeks': intervalWeeks,
      if (anchorDate != null) 'anchorDate': anchorDate!.toIso8601String(),
      'allowedMonths': allowedMonths,
    };
  }

  factory WeatherTagRule.fromMap(Map<String, dynamic> map) {
    WeatherRuleType parseType(String? name) {
      if (name == null) return WeatherRuleType.none;
      return WeatherRuleType.values.firstWhere(
        (e) => e.name == name,
        orElse: () => WeatherRuleType.none,
      );
    }

    MonthPeriodType? parsePeriodType(String? name) {
      if (name == null) return null;
      return MonthPeriodType.values.firstWhere(
        (e) => e.name == name,
        orElse: () => MonthPeriodType.firstWeek,
      );
    }

    return WeatherTagRule(
      type: parseType(map['type']),
      periodType: parsePeriodType(map['periodType']),
      periodParamN: map['periodParamN'] as int?,
      periodStartDay: map['periodStartDay'] as int?,
      periodEndDay: map['periodEndDay'] as int?,
      specificDays: (map['specificDays'] as List<dynamic>?)?.map((e) => e as int).toList() ?? const [],
      isLastDayOfMonth: map['isLastDayOfMonth'] == true,
      weekdays: (map['weekdays'] as List<dynamic>?)?.map((e) => e as int).toList() ?? const [],
      ordinal: map['ordinal'] as int?,
      nthWeekday: map['nthWeekday'] as int?,
      intervalWeeks: map['intervalWeeks'] as int?,
      anchorDate: map['anchorDate'] != null ? DateTime.tryParse(map['anchorDate']) : null,
      allowedMonths: (map['allowedMonths'] as List<dynamic>?)?.map((e) => e as int).toList() ?? const [],
    );
  }

  String toJson() => jsonEncode(toMap());

  factory WeatherTagRule.fromJson(String jsonStr) {
    try {
      if (jsonStr.isEmpty || jsonStr == '{}') {
        return const WeatherTagRule(type: WeatherRuleType.none);
      }
      final map = jsonDecode(jsonStr) as Map<String, dynamic>;
      return WeatherTagRule.fromMap(map);
    } catch (_) {
      return const WeatherTagRule(type: WeatherRuleType.none);
    }
  }
}
