import 'package:flutter_test/flutter_test.dart';
import 'package:crows_nest/services/crew_language.dart';
import 'package:crows_nest/services/routine_store.dart';

void main() {
  final now = DateTime(2026, 12, 24, 18, 40);
  CalendarRoutine? parse(String input) => CrewLanguage.parse(input, now);

  test('spoken command keeps title and converts clock and duration', () {
    final draft = parse('Please remind me to call Mum tomorrow at 6 p.m. for half an hour')!;
    expect(draft.title, 'call Mum');
    expect(draft.effective, DateTime(2026, 12, 25));
    expect(draft.minute, 1080);
    expect(draft.duration, 30);
    expect(draft.cadence, Cadence.once);
  });

  test('day first, recurring weekday and original syntax', () {
    final walk = parse('Every Monday at 7 am, walk')!;
    expect(walk.title, 'walk');
    expect(walk.effective, DateTime(2026, 12, 28));
    expect(walk.cadence, Cadence.weekly);
    expect(parse('Schedule reading daily at 8 pm for 20 min')!.duration, 20);
    expect(parse('Plan lunch at noon tomorrow')!.minute, 720);
    expect(parse('Yoga every weekday at 7 am')!.cadence, Cadence.weekdays);
  });

  test('relative time rolls over midnight', () {
    final draft = parse('Remind me to stretch in 6 hours')!;
    expect(draft.effective, DateTime(2026, 12, 25));
    expect(draft.minute, 40);
  });

  test('invalid and conflicting requests do not become proposals', () {
    for (final text in [
      'Walk tomorrow at 25:00', 'Walk tomorrow at 7:89',
      'Walk tomorrow at 8 am and at 6 pm', 'Walk today tomorrow at 8 am',
      'Walk every Monday except Friday at 8 am', 'Remind me to walk',
      'Walk tomorrow at 11 pm for 2 hours',
    ]) {
      expect(parse(text), isNull, reason: text);
    }
  });

  test('agenda questions and original shortcuts', () {
    expect(CrewLanguage.agenda('What do I have tomorrow?'), 'tomorrow');
    expect(CrewLanguage.agenda('my day'), 'today');
    expect(CrewLanguage.agenda('yesterday'), 'yesterday');
  });
}
