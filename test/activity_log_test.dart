import 'package:crows_nest/services/activity_log.dart';
import 'package:crows_nest/services/database_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final start = DateTime(2026, 12, 24, 23, 50);
  DateTime after(int minutes) => start.add(Duration(minutes: minutes));
  Activity timer() => Activity('one', 'Reading', 'running', [
    [start.millisecondsSinceEpoch],
  ]);

  test('instant commands and duration logs', () {
    expect(ActivityCommand.parse('I drank water.')!.title, 'Drink water');
    expect(ActivityCommand.parse('Took vitamin E')!.title, 'Take vitamin E');
    expect(ActivityCommand.parse('Log stretching')!.minutes, 0);
    final past = ActivityCommand.parse('I spent an hour helping my son')!;
    expect(past.title, 'helping my son');
    expect(past.minutes, 60);
    expect(ActivityCommand.parse('Starting my workout!')!.title, 'workout');
    expect(ActivityCommand.parse('Start tracking JavaScript')!.title, 'JavaScript');
    expect(ActivityCommand.parse('Stop tracking')!.action, ActivityAction.finish);
    expect(ActivityCommand.parse('How much time did I spend on reading this week?')!.title, 'reading');
    expect(ActivityCommand.parse('Remind me to drink water tomorrow at 6 pm'), isNull);
    expect(ActivityCommand.parse('Start yoga every day at 6 am'), isNull);
  });

  test('paused time excluded across restarts and midnight', () {
    final paused = timer().change(ActivityAction.pause, after(5));
    final restored = Activity.read(paused.record);
    expect(restored.elapsed(after(12)).inMinutes, 5);
    final resumed = restored.change(ActivityAction.resume, after(14));
    final finished = resumed.change(ActivityAction.finish, after(22));
    expect(finished.elapsed(after(60)).inMinutes, 13);
    final midnight = DateTime(2026, 12, 25);
    final first = finished.between(start, midnight, after(22)).single;
    final second = finished.between(midnight, after(60), after(22)).single;
    expect(first.end.difference(first.start).inMinutes, 5);
    expect(second.end.difference(second.start).inMinutes, 8);
    expect(() => finished.change(ActivityAction.finish, after(24)), throwsFormatException);
  });

  test('one uninterrupted session splits at midnight', () {
    final midnight = DateTime(2026, 12, 25);
    final first = timer().between(start, midnight, after(42)).single;
    final second = timer().between(midnight, after(120), after(42)).single;
    expect(first.end, midnight);
    expect(second.start, midnight);
    expect(second.end.difference(second.start).inMinutes, 32);
  });

  test('instant log contributes zero time and appears only once', () {
    final t = start.millisecondsSinceEpoch;
    final log = Activity('two', 'Water', 'instant', [[t, t]]);
    expect(log.elapsed(after(10)), Duration.zero);
    expect(log.between(start, after(10), after(10)).single.instant, isTrue);
    expect(log.between(after(10), after(20), after(30)), isEmpty);
  });

  test('v3 restores without activities, v4 retains active timers', () {
    final data = <String, dynamic>{
      for (final table in DatabaseService.backupTables)
        if (table != 'activities') table: [],
      'app_settings': [{'key': 'app_theme', 'value': 'nordicLight'}],
    };
    final file = <String, dynamic>{
      'app': 'crows_nest', 'version': 3, 'exported_at': start.toIso8601String(), 'data': data,
    };
    expect(DatabaseService.checkedBackup(file)['activities'], isEmpty);
    file['version'] = 4;
    expect(() => DatabaseService.checkedBackup(file), throwsFormatException);
    data['activities'] = [timer().record];
    expect(DatabaseService.checkedBackup(file)['activities'], hasLength(1));
  });
}
