import 'dart:collection';

import 'planner.dart';

enum MissPolicy { skip, carry, accumulate, retry, expire, reschedule }

enum EditScope { occurrence, following, series }

enum Trigger { start, completion }

enum Phase {
  waiting,
  scheduled,
  ready,
  running,
  pending,
  done,
  skipped,
  expired,
  merged,
}

enum ActionKind {
  created,
  unlocked,
  opened,
  started,
  completed,
  skipped,
  expired,
  missed,
  postponed,
  retryScheduled,
  rescheduled,
  noSlot,
  merged,
  edited,
}

typedef Dependency = ({String id, Trigger trigger, Duration delay});
typedef ExecutionEvent = ({
  String id,
  ActionKind kind,
  DateTime at,
  Booking slot,
  ExecutionPolicy policy,
  String? relatedId,
});

/// Times are local, as in Booking. A retry waits once after the missed
/// window, then stays pending. A reschedule searches within one horizon.
class ExecutionPolicy {
  final MissPolicy onMiss;
  final Duration retryAfter;
  final Routine? replacement;
  final int searchDays;

  ExecutionPolicy(
    this.onMiss, {
    this.retryAfter = const Duration(minutes: 30),
    this.replacement,
    this.searchDays = 7,
  }) {
    if (retryAfter <= Duration.zero ||
        searchDays < 1 ||
        (onMiss == MissPolicy.reschedule && replacement == null)) {
      throw ArgumentError('Invalid retry delay or replacement settings');
    }
  }
}

/// Identity and original booking never change, even after postponement.
class Occurrence {
  final String id;
  final Booking original;
  final List<Dependency> dependencies;
  Booking _slot;
  ExecutionPolicy _policy;
  Phase _phase = Phase.waiting;
  DateTime? _started, _completed, _wake;
  bool _retry = false, _locked = false;
  String? _mergedInto;

  Occurrence._(this.id, this.original, this._policy, this.dependencies)
    : _slot = original;

  String get series => original.seriesId!;
  Booking get slot => _slot;
  ExecutionPolicy get policy => _policy;
  Phase get phase => _phase;
  DateTime? get started => _started;
  DateTime? get completed => _completed;
  String? get mergedInto => _mergedInto;
}

/// A local wall-clock edit keeps each original calendar date intact.
class ScheduleEdit {
  final ExecutionPolicy? policy;
  final int? startMinute;
  final Duration? duration;

  ScheduleEdit({this.policy, this.startMinute, this.duration}) {
    if (policy == null && startMinute == null && duration == null) {
      throw ArgumentError('Specify an edit');
    }
    if (startMinute != null)
      RangeError.checkValueInInterval(startMinute!, 0, 1439);
    if (duration != null && duration! <= Duration.zero) {
      throw ArgumentError('Expected a positive duration');
    }
  }

  Booking _apply(Booking slot) {
    final d = slot.start;
    final start = startMinute == null
        ? d
        : DateTime(
            d.year,
            d.month,
            d.day,
            startMinute! ~/ 60,
            startMinute! % 60,
          );
    return Booking(
      start,
      start.add(duration ?? slot.end.difference(d)),
      seriesId: slot.seriesId,
    );
  }
}

typedef _Revision = ({DateTime from, ScheduleEdit edit});

/// In-memory execution for a bounded calendar projection. Register prerequisites
/// first, then advance the clock. Pass unrelated fixed commitments separately.
/// No timers or system clock reads. The caller can wake at nextChange.
class ExecutionEngine {
  final List<Booking> _fixed;
  // Index single-day occurrences by local date, with a separate set for
  // overnight and multi-day bookings. Long absences cost one entry each.
  final _days = SplayTreeMap<DateTime, Set<Occurrence>>();
  final _spanning = <Occurrence>{};
  final _order = <Occurrence, int>{};
  final _items = <String, Occurrence>{};
  final _bySeries = <String, Set<Occurrence>>{};
  final _dependents = <String, Set<Occurrence>>{};
  final _revisions = <String, List<_Revision>>{};
  final _queue = SplayTreeMap<DateTime, Set<Occurrence>>();
  final _open = <Occurrence>{};
  final _visible = <Occurrence>{};
  final _carry = <String, Occurrence>{};
  final _log = <ExecutionEvent>[];
  DateTime _now;

  ExecutionEngine(DateTime now, {Iterable<Booking> fixed = const []})
    : _now = now,
      _fixed = List.unmodifiable(fixed) {
    if (now.isUtc) throw ArgumentError('Use local time');
  }

  DateTime? get nextChange => _queue.firstKey();
  Iterable<Occurrence> get visible => UnmodifiableSetView(_visible);
  List<ExecutionEvent> get history => UnmodifiableListView(_log);
  Occurrence operator [](String id) =>
      _items[id] ?? (throw ArgumentError('Unknown occurrence $id'));

  /// Calendar queries include hidden, future and finished occurrences.
  Iterable<Occurrence> calendar(DateTime from, DateTime until) sync* {
    if (!from.isBefore(until)) return;
    final first = _localDate(from);
    final last = _localDate(until.subtract(const Duration(microseconds: 1)));
    final results = <Occurrence>[];
    void collect(Iterable<Occurrence> group) {
      for (final o in group) {
        if (o.slot.start.isBefore(until) && o.slot.end.isAfter(from)) {
          results.add(o);
        }
      }
    }

    DateTime? day = _days.containsKey(first)
        ? first
        : _days.firstKeyAfter(first);
    while (day != null && !day.isAfter(last)) {
      collect(_days[day]!);
      day = _days.firstKeyAfter(day);
    }
    collect(_spanning);
    // Preserve the registration order of the original calendar API.
    results.sort((a, b) => _order[a]!.compareTo(_order[b]!));
    yield* results;
  }

  DateTime _localDate(DateTime instant) {
    final d = instant.toLocal();
    return DateTime.utc(d.year, d.month, d.day);
  }

  void _index(Occurrence o) {
    final day = _localDate(o.slot.start);
    final last = _localDate(
      o.slot.end.subtract(const Duration(microseconds: 1)),
    );
    if (day != last) {
      _spanning.add(o);
    } else {
      (_days[day] ??= <Occurrence>{}).add(o);
    }
  }

  void _replaceSlot(Occurrence o, Booking next) {
    if (!_spanning.remove(o)) {
      final day = _localDate(o.slot.start);
      final group = _days[day]!;
      group.remove(o);
      if (group.isEmpty) _days.remove(day);
    }
    o._slot = next;
    _index(o);
  }

  void _record(Occurrence o, ActionKind kind, {String? related}) {
    _log.add((
      id: o.id,
      kind: kind,
      at: _now,
      slot: o.slot,
      policy: o.policy,
      relatedId: related,
    ));
  }

  void _wakeAt(Occurrence o, DateTime? time) {
    final old = o._wake;
    if (old != null) {
      final group = _queue[old]!;
      group.remove(o);
      if (group.isEmpty) _queue.remove(old);
    }
    o._wake = time;
    if (time != null) (_queue[time] ??= <Occurrence>{}).add(o);
  }

  void add(
    String id,
    Booking slot,
    ExecutionPolicy policy, {
    Iterable<Dependency> requires = const [],
  }) {
    final series = slot.seriesId;
    if (id.isEmpty ||
        _items.containsKey(id) ||
        slot.completed ||
        series == null ||
        series.isEmpty) {
      throw ArgumentError('Expected a unique id and a planned series booking');
    }
    final deps = List<Dependency>.unmodifiable(requires);
    for (final d in deps) {
      if (!_items.containsKey(d.id) || d.delay.isNegative) {
        throw ArgumentError(
          'Register prerequisites first and use positive or zero delays',
        );
      }
    }
    final original = slot;
    for (final rev in _revisions[series] ?? const <_Revision>[]) {
      if (!original.start.isBefore(rev.from)) {
        policy = rev.edit.policy ?? policy;
        slot = rev.edit._apply(slot);
      }
    }
    final o = Occurrence._(id, original, policy, deps).._slot = slot;
    _order[o] = _items.length;
    _items[id] = o;
    _index(o);
    _open.add(o);
    (_bySeries[series] ??= <Occurrence>{}).add(o);
    for (final d in deps) {
      final source = this[d.id].mergedInto ?? d.id;
      (_dependents[source] ??= <Occurrence>{}).add(o);
    }
    _record(o, ActionKind.created);
    _unlock(o);
  }

  void _unlock(Occurrence o) {
    if (o.phase != Phase.waiting) return;
    var start = o.slot.start;
    for (final d in o.dependencies) {
      var parent = this[d.id];
      if (parent.mergedInto != null) parent = this[parent.mergedInto!];
      // A check-off without a recorded start still proves the task ran.
      final event = d.trigger == Trigger.start
          ? (parent.started ?? parent.completed)
          : parent.completed;
      if (event == null) return;
      final ready = event.add(d.delay);
      if (ready.isAfter(start)) start = ready;
    }
    if (start.isAfter(o.slot.start)) _move(o, start);
    o._phase = Phase.scheduled;
    _wakeAt(o, start);
    if (o.dependencies.isNotEmpty) _record(o, ActionKind.unlocked);
  }

  void _move(Occurrence o, DateTime start) {
    _replaceSlot(
      o,
      Booking(
        start,
        start.add(o.slot.end.difference(o.slot.start)),
        seriesId: o.series,
      ),
    );
  }

  /// Only process transitions due by now. A long absence does not replay
  /// a chain of stale reschedules. Search from the actual return time.
  void advance(DateTime now) {
    if (now.isUtc || now.isBefore(_now)) throw ArgumentError('Invalid clock');
    _now = now;
    while (_queue.isNotEmpty) {
      final time = _queue.firstKey()!;
      if (time.isAfter(now)) break;
      final o = _queue[time]!.first;
      _wakeAt(o, null);
      if (o.phase == Phase.scheduled) {
        o._phase = o._retry ? Phase.pending : Phase.ready;
        _visible.add(o);
        _record(o, ActionKind.opened);
        if (!o._retry) _wakeAt(o, o.slot.end);
      } else if (o.phase == Phase.ready) {
        _miss(o);
      }
    }
  }

  void _finish(Occurrence o, Phase phase, ActionKind kind) {
    _wakeAt(o, null);
    _visible.remove(o);
    if (_carry[o.series] == o) _carry.remove(o.series);
    _open.remove(o);
    o._phase = phase;
    _record(o, kind, related: o.mergedInto);
  }

  void _miss(Occurrence o) {
    o._locked = true;
    _record(o, ActionKind.missed);
    switch (o.policy.onMiss) {
      case MissPolicy.skip:
        _finish(o, Phase.skipped, ActionKind.skipped);
      case MissPolicy.expire:
        _finish(o, Phase.expired, ActionKind.expired);
      case MissPolicy.carry:
        final prior = _carry.putIfAbsent(o.series, () => o);
        if (prior != o) {
          o._mergedInto = prior.id;
          _finish(o, Phase.merged, ActionKind.merged);
          for (final child in _dependents.remove(o.id) ?? <Occurrence>{}) {
            (_dependents[prior.id] ??= <Occurrence>{}).add(child);
            _unlock(child);
          }
        } else {
          o._phase = Phase.pending;
        }
      case MissPolicy.accumulate:
        o._phase = Phase.pending;
      case MissPolicy.retry:
        _visible.remove(o);
        o._retry = true;
        o._phase = Phase.scheduled;
        _move(o, o.slot.end.add(o.policy.retryAfter));
        _wakeAt(o, o.slot.start);
        _record(o, ActionKind.retryScheduled);
      case MissPolicy.reschedule:
        final slot = _replacement(o);
        if (slot == null) {
          o._phase = Phase.pending;
          _record(o, ActionKind.noSlot);
        } else {
          _visible.remove(o);
          _replaceSlot(o, slot);
          o._phase = Phase.scheduled;
          _wakeAt(o, slot.start);
          _record(o, ActionKind.rescheduled);
        }
    }
  }

  Booking? _replacement(Occurrence o) {
    final template = o.policy.replacement!;
    final through = DateTime(
      _now.year,
      _now.month,
      _now.day + o.policy.searchDays - 1,
    );
    final routine = Routine(
      id: o.series,
      eligible: template.eligible,
      period: template.period,
      target: template.target,
      windows: template.windows,
      preferredMinutes: template.preferredMinutes,
      minimumMinutes: template.minimumMinutes,
      preferredStart: template.preferredStart,
      restDays: template.restDays,
      minimumGap: template.minimumGap,
    );
    final busy = <Booking>[..._fixed];
    // Only the affected series needs historical completions for quota,
    // spacing and completion-based recurrence. Other series need live locks.
    for (final other in _open) {
      if (other == o || other.phase == Phase.pending) continue;
      if (other.phase == Phase.running && !other.slot.end.isAfter(_now)) {
        // End time is unknown. Avoid promising a slot while busy.
        return null;
      }
      if (other.series == o.series || other.slot.end.isAfter(_now)) {
        busy.add(other.slot);
      }
    }
    for (final other in _bySeries[o.series]!) {
      final end = other.completed;
      if (end == null) continue;
      final start = other.started ?? other.slot.start;
      busy.add(
        Booking(
          start.isBefore(end)
              ? start
              : end.subtract(const Duration(microseconds: 1)),
          end,
          seriesId: other.series,
          completed: true,
        ),
      );
    }
    return firstReplacement(routine, _now, through, busy);
  }

  Occurrence _actionable(String id) {
    advance(_now);
    final o = this[id];
    if (!_visible.contains(o)) throw StateError('Occurrence is not active');
    return o;
  }

  void _notify(Occurrence o) {
    for (final child in _dependents[o.id] ?? const <Occurrence>{}) {
      _unlock(child);
    }
    advance(_now);
  }

  void start(String id) {
    final o = _actionable(id);
    if (o.started != null) throw StateError('Already started');
    _wakeAt(o, null);
    if (_carry[o.series] == o) _carry.remove(o.series);
    o._started = _now;
    o._phase = Phase.running;
    _record(o, ActionKind.started);
    _notify(o);
  }

  void complete(String id) {
    final o = _actionable(id);
    o._completed = _now;
    _finish(o, Phase.done, ActionKind.completed);
    _notify(o);
  }

  void skip(String id) {
    final o = this[id];
    if (!_visible.contains(o) &&
        o.phase != Phase.scheduled &&
        o.phase != Phase.waiting) {
      throw StateError('Already closed');
    }
    _finish(o, Phase.skipped, ActionKind.skipped);
  }

  void postpone(String id, DateTime until) {
    final o = this[id];
    if (until.isUtc ||
        !until.isAfter(_now) ||
        o.started != null ||
        (!_visible.contains(o) && o.phase != Phase.scheduled)) {
      throw StateError('Expected an unstarted task and a future local time');
    }
    _visible.remove(o);
    o._locked = true;
    _move(o, until);
    o._retry = false;
    o._phase = Phase.scheduled;
    _wakeAt(o, until);
    _record(o, ActionKind.postponed);
  }

  /// Occurrence edits override the series. Broader edits leave manual
  /// exceptions, postponed slots, history and active work intact.
  void edit(String id, ScheduleEdit change, EditScope scope) {
    advance(_now);
    final anchor = this[id];
    final from = scope == EditScope.series ? _now : anchor.original.start;
    final effective = from.isBefore(_now) ? _now : from;
    final single = scope == EditScope.occurrence;
    final Iterable<Occurrence> candidates = single
        ? [anchor]
        : _bySeries[anchor.series]!;
    final changes = <Occurrence, Booking>{};
    for (final o in candidates) {
      if (o.phase != Phase.scheduled && o.phase != Phase.waiting) continue;
      if (o._retry ||
          (!single && o._locked) ||
          o.original.start.isBefore(effective) ||
          o.slot.start.isBefore(_now))
        continue;
      final next = change._apply(o.slot);
      if (next.start.isBefore(_now)) {
        throw StateError('Cannot move a future occurrence into the past');
      }
      changes[o] = next;
    }
    if (single && changes.isEmpty)
      throw StateError('Occurrence is no longer editable');
    if (!single) {
      (_revisions[anchor.series] ??= <_Revision>[]).add((
        from: effective,
        edit: change,
      ));
    }
    for (final entry in changes.entries) {
      final o = entry.key;
      _wakeAt(o, null);
      _replaceSlot(o, entry.value);
      o._policy = change.policy ?? o.policy;
      if (single) o._locked = true;
      o._phase = Phase.waiting;
      _record(o, ActionKind.edited);
      _unlock(o);
    }
    advance(_now);
  }
}
