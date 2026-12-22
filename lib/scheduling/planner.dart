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
    if (id.isEmpty || target < 1 || this.windows.isEmpty ||
        restDays < 0 || minimumGap.isNegative) {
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
  if (from.isUtc || _date(through).isBefore(_date(from))) {
    throw ArgumentError('Invalid planning horizon or non-local start');
  }
  final queue = routines.toList()..sort((a, b) {
    final order = b.priority.compareTo(a.priority);
    return order == 0 ? a.id.compareTo(b.id) : order;
  });
  final ids = <String>{};
  final busy = existing.toList();
  final proposed = <Booking>[];
  final shortfalls = <Shortfall>[];

  for (final routine in queue) {
    if (!ids.add(routine.id)) throw ArgumentError('Duplicate routine id');
    final own = busy.where((b) => b.seriesId == routine.id).toList();
    final dates = routine.eligible.between(from, through,
      completions: own.where((b) => b.completed).map((b) => b.end),
    );
    final periods = <DateTime, Set<DateTime>>{};
    for (final day in dates) {
      final key = _periodStart(day, routine.period);
      (periods[key] ??= <DateTime>{}).add(day);
    }

    for (final entry in periods.entries) {
      final booked = own.where((b) =>
          _periodStart(_date(b.start), routine.period) == entry.key);
      final daily = routine.period == Period.day;
      final used = daily ? booked.length :
          booked.map((b) => _date(b.start)).toSet().length;
      var remaining = routine.target - used;
      for (final day in entry.value) {
        if (remaining <= 0) break;
        final count = daily ? remaining : 1;
        final slots = _placeDay(routine, day, from, busy, own, count);
        proposed.addAll(slots);
        own.addAll(slots);
        busy.addAll(slots);
        remaining -= slots.length;
      }
      if (remaining > 0) {
        shortfalls.add((id: routine.id, periodStart: entry.key, missing: remaining));
      }
    }
  }
  proposed.sort(_byStart);
  return (proposed: proposed, shortfalls: shortfalls);
}

int _byStart(Booking a, Booking b) => a.start.compareTo(b.start);

// Try preferred lengths first. Earliest-finish packing maximizes the
// number of equal-duration sessions that fit in the remaining windows.
List<Booking> _placeDay(Routine r, DateTime day, DateTime from,
    List<Booking> busy, List<Booking> own, int count) {
  if (count == 1) {
    final slot = _findSlot(r, day, from, busy, own);
    return slot == null ? [] : [slot];
  }

  List<Booking> pack(int length) {
    final slots = <Booking>[];
    while (slots.length < count) {
      final slot = _findSlot(r, day, from, [...busy, ...slots],
          [...own, ...slots], fixedLength: length);
      if (slot == null) break;
      slots.add(slot);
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

Booking? _findSlot(Routine r, DateTime day, DateTime from,
    List<Booking> busy, List<Booking> own, {int? fixedLength}) {
  final packEarly = fixedLength != null;
  if (r.period != Period.day || r.restDays > 0) {
    for (final session in own) {
      if (day.difference(_date(session.start)).inDays.abs() <= r.restDays) {
        return null;
      }
    }
  }

  Booking? best;
  final ideal = _at(day, r.preferredStart ?? 0);
  int distance(Booking b) => b.start.difference(ideal).inMicroseconds.abs();
  int duration(Booking b) => b.end.difference(b.start).inMinutes;

  // Consider every free interval, including the tail after the last booking.
  void consider(DateTime left, DateTime right) {
    final available = right.difference(left).inMinutes;
    if (available < (fixedLength ?? r.minimumMinutes)) return;
    final minutes = fixedLength ??
        math.min(available, r.preferredMinutes);
    final length = Duration(minutes: minutes);
    final latest = right.subtract(length);
    final start = packEarly || ideal.isBefore(left) ? left :
        (ideal.isAfter(latest) ? latest : ideal);
    final candidate = Booking(start, start.add(length), seriesId: r.id);
    final prior = best;
    if (prior == null || minutes > duration(prior) ||
        (minutes == duration(prior) && (packEarly
            ? start.isBefore(prior.start)
            : distance(candidate) < distance(prior)))) {
      best = candidate;
    }
  }

  // Expand only this routine's bookings. Expansion can reorder intervals.
  final blocked = <({DateTime start, DateTime end})>[];
  final midnight = _at(day, 0);
  final tomorrow = _at(day, 1440);
  for (final b in busy) {
    final gap = b.seriesId == r.id ? r.minimumGap : Duration.zero;
    final start = b.start.subtract(gap);
    final end = b.end.add(gap);
    if (end.isAfter(midnight) && start.isBefore(tomorrow)) {
      blocked.add((start: start, end: end));
    }
  }
  blocked.sort((a, b) => a.start.compareTo(b.start));
  for (final window in r.windows) {
    var left = _at(day, window.start);
    if (left.isBefore(from)) left = from;
    final right = _at(day, window.end);
    for (final block in blocked) {
      if (!left.isBefore(right) || !block.start.isBefore(right)) break;
      if (!block.end.isAfter(left)) continue;
      consider(left, block.start);
      left = block.end;
    }
    consider(left, right);
  }
  return best;
}
