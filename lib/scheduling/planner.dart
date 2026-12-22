import 'dart:collection';
import 'dart:math' as math;

import 'recurrence.dart';

enum Period { day, week, month, year }

/// Wall-clock minutes from midnight. End is exclusive, 1440 means midnight.
class TimeWindow {
  final int start;
  final int end;

  TimeWindow(this.start, this.end) {
    RangeError.checkValueInInterval(start, 0, 1439);
    RangeError.checkValueInInterval(end, start + 1, 1440);
  }
}

/// Supply times in the local calendar zone. Omit seriesId for unrelated
/// commitments. Give completed sessions their actual start and finish.
class Booking {
  final DateTime start;
  final DateTime end;
  final String? seriesId;
  final bool completed;

  Booking(this.start, this.end, {this.seriesId, this.completed = false}) {
    if (!end.isAfter(start) || start.isUtc || end.isUtc) {
      throw ArgumentError('Expected an increasing pair of local times');
    }
  }
}

class Routine {
  final String id;

  /// Recurrence selects eligible dates. Its limits apply to those dates.
  final Recurrence eligible;
  final Period period;
  final int target;
  final List<TimeWindow> windows;
  final int preferredMinutes;
  final int minimumMinutes;
  final int? preferredStart;
  final int restDays;
  final Duration minimumGap;
  final int priority;

  /// Non-daily targets use distinct dates. A daily target may repeat
  /// within a day. Rest days count whole intervening calendar days.
  Routine({
    required this.id,
    required this.eligible,
    required this.period,
    required this.target,
    required Iterable<TimeWindow> windows,
    required this.preferredMinutes,
    int? minimumMinutes,
    this.preferredStart,
    this.restDays = 0,
    this.minimumGap = Duration.zero,
    this.priority = 0,
  }) : windows = List.unmodifiable(windows),
       minimumMinutes = minimumMinutes ?? preferredMinutes {
    if (id.isEmpty ||
        target < 1 ||
        this.windows.isEmpty ||
        restDays < 0 ||
        minimumGap.isNegative) {
      throw ArgumentError('Invalid routine or spacing');
    }
    RangeError.checkValueInInterval(preferredMinutes, 1, 1440);
    RangeError.checkValueInInterval(this.minimumMinutes, 1, preferredMinutes);
    if (preferredStart != null) {
      RangeError.checkValueInInterval(preferredStart!, 0, 1439);
    }
  }
}

typedef Shortfall = ({String id, DateTime periodStart, int missing});
typedef Plan = ({List<Booking> proposed, List<Shortfall> shortfalls});

// UTC dates are labels, as in Recurrence. Booking times are local instants.
DateTime _date(DateTime d) => DateTime.utc(d.year, d.month, d.day);

DateTime _periodStart(DateTime day, Period period) => switch (period) {
  Period.day => day,
  Period.week => day.subtract(Duration(days: day.weekday - 1)),
  Period.month => DateTime.utc(day.year, day.month),
  Period.year => DateTime.utc(day.year),
};

DateTime _at(DateTime day, int minute) =>
    DateTime(day.year, day.month, day.day, minute ~/ 60, minute % 60);

/// Replan from scratch using only fixed bookings and completed sessions.
/// Supply history and future locks beyond the horizon for spacing and quotas.
/// The horizon starts at [from] and includes the whole [through] date.
/// Shortfalls cover periods with eligible dates in this horizon only.
Plan planRoutines({
  required Iterable<Routine> routines,
  required DateTime from,
  required DateTime through,
  Iterable<Booking> existing = const [],
}) {
  return _plan(routines, from, through, existing, false);
}

/// For a missed occurrence, stop on the first feasible date. Daily packing
/// still accounts for the rest of that day's target before selecting a slot.
Booking? firstReplacement(
  Routine routine,
  DateTime from,
  DateTime through,
  Iterable<Booking> existing,
) => _plan([routine], from, through, existing, true).proposed.firstOrNull;

typedef _Span = ({DateTime start, DateTime end});

/// Clip indexing to the planning horizon. Keep unusually long spans once
/// instead of allocating an entry for every day of a multi-year absence.
class _BusyDays {
  final DateTime first, last;
  final _days = <DateTime, List<_Span>>{};
  final _long = <_Span>[];
  _BusyDays(this.first, this.last);

  void add(Booking booking, [Duration gap = Duration.zero]) {
    final span = (
      start: booking.start.subtract(gap),
      end: booking.end.add(gap),
    );
    var day = _date(span.start);
    var end = _date(span.end.subtract(const Duration(microseconds: 1)));
    if (day.isBefore(first)) day = first;
    if (end.isAfter(last)) end = last;
    if (end.difference(day).inDays > 31) {
      _long.add(span);
      return;
    }
    while (!day.isAfter(end)) {
      (_days[day] ??= []).add(span);
      day = day.add(const Duration(days: 1));
    }
  }

  Iterable<_Span> on(DateTime day) sync* {
    yield* _days[day] ?? const <_Span>[];
    if (_long.isEmpty) return;
    final start = _at(day, 0);
    final end = _at(day, 1440);
    yield* _long.where((s) => s.start.isBefore(end) && s.end.isAfter(start));
  }
}

Plan _plan(
  Iterable<Routine> routines,
  DateTime from,
  DateTime through,
  Iterable<Booking> existing,
  bool firstOnly,
) {
  if (from.isUtc || _date(through).isBefore(_date(from))) {
    throw ArgumentError('Invalid planning horizon or non-local start');
  }
  final queue = routines.toList()
    ..sort((a, b) {
      final order = b.priority.compareTo(a.priority);
      return order == 0 ? a.id.compareTo(b.id) : order;
    });
  final ids = <String>{};
  final busy = _BusyDays(_date(from), _date(through));
  final bySeries = <String, List<Booking>>{};
  for (final b in existing) {
    busy.add(b);
    final id = b.seriesId;
    if (id != null) (bySeries[id] ??= []).add(b);
  }
  final proposed = <Booking>[];
  final shortfalls = <Shortfall>[];

  for (final routine in queue) {
    if (!ids.add(routine.id)) throw ArgumentError('Duplicate routine id');
    final own = bySeries[routine.id] ?? const <Booking>[];
    final daily = routine.period == Period.day;
    final used = <DateTime, int>{};
    final occupied = SplayTreeMap<DateTime, bool>();
    final firstPeriod = _periodStart(busy.first, routine.period);
    final lastPeriod = _periodStart(busy.last, routine.period);
    final spacing = _BusyDays(busy.first, busy.last);
    void reserve(Booking b) {
      final day = _date(b.start);
      if (routine.minimumGap > Duration.zero) {
        spacing.add(b, routine.minimumGap);
      }
      final key = _periodStart(day, routine.period);
      final inPeriod = !key.isBefore(firstPeriod) && !key.isAfter(lastPeriod);
      if (!inPeriod &&
          (busy.first.difference(day).inDays > routine.restDays ||
              day.difference(busy.last).inDays > routine.restDays))
        return;
      if (inPeriod && (daily || !occupied.containsKey(day))) {
        used[key] = (used[key] ?? 0) + 1;
      }
      if (!daily || routine.restDays > 0) occupied[day] = true;
    }

    for (final b in own) {
      reserve(b);
    }

    bool tooClose(DateTime day) {
      if (daily && routine.restDays == 0) return false;
      if (occupied.containsKey(day)) return true;
      if (routine.restDays == 0) return false;
      final before = occupied.lastKeyBefore(day);
      final after = occupied.firstKeyAfter(day);
      return (before != null &&
              day.difference(before).inDays <= routine.restDays) ||
          (after != null && after.difference(day).inDays <= routine.restDays);
    }

    // Recurrence yields ordered dates. Keep one period's remaining quota
    // instead of materializing every eligible day and rescanning history.
    DateTime? period, previous;
    var remaining = 0;
    void closePeriod() {
      if (remaining > 0 && !firstOnly) {
        shortfalls.add((
          id: routine.id,
          periodStart: period!,
          missing: remaining,
        ));
      }
    }

    final dates = routine.eligible.between(
      from,
      through,
      completions: own.where((b) => b.completed).map((b) => b.end),
    );
    for (final day in dates) {
      if (day == previous) continue;
      previous = day;
      final key = _periodStart(day, routine.period);
      if (period != key) {
        closePeriod();
        period = key;
        remaining = routine.target - (used[key] ?? 0);
      }
      if (remaining <= 0 || tooClose(day)) continue;
      final count = daily ? remaining : 1;
      final free = _freeWindows(routine, day, from, [
        ...busy.on(day),
        ...spacing.on(day),
      ]);
      final slots = _placeDay(routine, day, free, count);
      if (firstOnly && slots.isNotEmpty) {
        return (proposed: [slots.first], shortfalls: shortfalls);
      }
      for (final slot in slots) {
        busy.add(slot);
        reserve(slot);
        proposed.add(slot);
        remaining--;
      }
    }
    closePeriod();
  }
  proposed.sort(_byStart);
  return (proposed: proposed, shortfalls: shortfalls);
}

int _byStart(Booking a, Booking b) => a.start.compareTo(b.start);

// Keep each allowed window separate, even if two adjacent windows touch.
List<_Span> _freeWindows(
  Routine r,
  DateTime day,
  DateTime from,
  List<_Span> blocked,
) {
  blocked.sort((a, b) => a.start.compareTo(b.start));
  final free = <_Span>[];
  void add(DateTime start, DateTime end) {
    if (end.difference(start).inMinutes >= r.minimumMinutes) {
      free.add((start: start, end: end));
    }
  }

  for (final window in r.windows) {
    var left = _at(day, window.start);
    if (left.isBefore(from)) left = from;
    final right = _at(day, window.end);
    for (final block in blocked) {
      if (!left.isBefore(right) || !block.start.isBefore(right)) break;
      if (!block.end.isAfter(left)) continue;
      add(left, block.start);
      left = block.end;
    }
    add(left, right);
  }
  return free;
}

List<Booking> _placeDay(Routine r, DateTime day, List<_Span> free, int count) {
  if (free.isEmpty) return [];
  if (count == 1) {
    final ideal = _at(day, r.preferredStart ?? 0);
    Booking? best;
    var bestMinutes = 0;
    var bestDistance = 0;
    for (final span in free) {
      final minutes = math.min(
        r.preferredMinutes,
        span.end.difference(span.start).inMinutes,
      );
      final length = Duration(minutes: minutes);
      final latest = span.end.subtract(length);
      final start = ideal.isBefore(span.start)
          ? span.start
          : (ideal.isAfter(latest) ? latest : ideal);
      final distance = start.difference(ideal).inMicroseconds.abs();
      if (minutes > bestMinutes ||
          (minutes == bestMinutes && distance < bestDistance)) {
        best = Booking(start, start.add(length), seriesId: r.id);
        bestMinutes = minutes;
        bestDistance = distance;
      }
    }
    return [best!];
  }

  // For equal lengths, earliest finish maximizes the session count. A
  // single cursor enforces spacing even when allowed windows overlap.
  free.sort((a, b) => a.start.compareTo(b.start));
  List<Booking> pack(int length) {
    final slots = <Booking>[];
    final duration = Duration(minutes: length);
    var cursor = free.first.start;
    for (final span in free) {
      if (cursor.isBefore(span.start)) cursor = span.start;
      while (!cursor.add(duration).isAfter(span.end)) {
        final end = cursor.add(duration);
        slots.add(Booking(cursor, end, seriesId: r.id));
        if (slots.length == count || r.restDays > 0) return slots;
        cursor = end.add(r.minimumGap);
      }
    }
    return slots;
  }

  var low = r.minimumMinutes;
  var high = r.preferredMinutes;
  var best = pack(high);
  if (best.length == count || low == high) return best;
  final shortest = pack(low);
  if (shortest.length == best.length) return best;
  best = shortest;
  while (high - low > 1) {
    final mid = (low + high) ~/ 2;
    final attempt = pack(mid);
    if (attempt.length == best.length) {
      low = mid;
      best = attempt;
    } else {
      high = mid;
    }
  }
  return best;
}
