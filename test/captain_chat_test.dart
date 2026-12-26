import 'package:crows_nest/services/crew_store.dart';
import 'package:crows_nest/services/activity_log.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('captain keeps scheduling aliases and plain activity commands', () {
    for (final prefix in ['', '@Scheduler ', '@Redscarf ', '@Captain Redscarf ']) {
      final text = CrewStore.commandFor('${prefix}Start reading');
      expect(ActivityCommand.parse(text)!.action, ActivityAction.start);
    }
  });

  test('retired mentions cannot trigger timers or scheduled tasks', () {
    for (final handle in ['coach', 'tutor', 'finance']) {
      expect(() => CrewStore.commandFor('@$handle Start reading'), throwsFormatException);
    }
  });
}
