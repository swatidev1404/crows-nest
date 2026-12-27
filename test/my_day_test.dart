import 'package:flutter_test/flutter_test.dart';
import 'package:crows_nest/services/day_context.dart';
import 'package:crows_nest/services/crew_language.dart';
import 'package:crows_nest/services/routine_store.dart';

void main() {
  final day = DateTime(2027, 5, 17);
  test('Single dates override ranges, then fall back to weekdays', () {
    final rules = [];
    void add(String text) => DayContext.change(rules,text,day);
    add('Context School: Holiday from 2027-05-15 to 2027-06-30');
    add('Context School: Classes weekdays');
    add('Context School: Exam today');
    add('Context Work: Office tomorrow');
    expect(DayContext.resolve(rules,day), ['School · Exam']);
    add('Clear context school today');
    expect(DayContext.resolve(rules,day), ['School · Holiday']);
    expect(DayContext.resolve(rules,DateTime(2027,5,18)), contains('Work · Office'));
    expect(DayContext.resolve(rules,DateTime(2027,7,1)), ['School · Classes']);
    expect(() => add('Context Work: Office 2027-02-30'), throwsFormatException);
  });
  test('Editing in chat keeps the selected series and date', () {
    final rule = CalendarRoutine('id','Walk',day,Cadence.daily,400,40);
    final edit = CrewLanguage.onDay('Read at 7 pm for 20 min',day,rule);
    expect(edit.id,'id');
    expect(edit.minute,1140);
    expect(edit.duration,20);
    expect(edit.effective,day);
    expect(edit.cadence,Cadence.daily);
    expect(() => CrewLanguage.onDay('Walk tomorrow at 7 pm',day,null), throwsFormatException);
  });
  test('Custom repeat requires valid days and time', () {
    final rule = CrewLanguage.repeatSpec('Mon, Wed, Fri at 7 pm',15);
    expect(rule.days,{1,3,5});
    expect(rule.duration,15);
    expect(rule.minute,1140);
    expect(() => CrewLanguage.repeatSpec('Maybe at noon',15), throwsFormatException);
  });
}
