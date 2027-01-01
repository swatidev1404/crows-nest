import 'package:crows_nest/screens/crew_chat.dart';
import 'package:crows_nest/services/activity_log.dart';
import 'package:crows_nest/services/crew_store.dart';
import 'package:crows_nest/services/routine_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _ChatStore extends CrewStore {
  final rows = <MessageRow>[];
  final choices = <String>[];
  String? enteredTime;

  void add(String body, {String? draft, bool mine = false}) {
    rows.insert(0, {'id': rows.length + 1, 'body': body, 'draft': draft,
      'sender': mine ? 'me' : 'scheduler', 'sent': DateTime.now().millisecondsSinceEpoch});
  }

  @override
  Future<MessageRow?> openChat(DateTime now) async => null;

  @override
  Future<Activity?> timer() async => null;

  @override
  Future<List<MessageRow>> page({int? before}) async => List.of(rows);

  @override
  Future<String> send(String text, {DateTime? selected, CalendarRoutine? original}) async {
    add(text, mine: true);
    add('Is this done or a timer?', draft: 'activity-choice:$text');
    return 'Is this done or a timer?';
  }

  @override
  Future<String> chooseActivity(MessageRow row, String choice, {String? enteredTime}) async {
    choices.add(choice);
    this.enteredTime = enteredTime;
    row['decision'] = choice;
    if (choice == 'done' || choice == 'start') {
      add('Now or earlier?', draft: 'activity-time:$choice:Had lunch');
    } else if (choice == 'earlier') {
      add('What time?', draft: 'activity-earlier:${choices.first}:Had lunch');
    } else {
      add('Saved.');
    }
    return rows.first['body'] as String;
  }
}

void main() {
  test('Earlier time accepts local clock times and rejects future times', () {
    final now = DateTime(2027, 1, 10, 15, 45);
    expect(CrewStore.earlierTime('8:30 am', now), DateTime(2027, 1, 10, 8, 30));
    expect(CrewStore.earlierTime('14:00', now), DateTime(2027, 1, 10, 14));
    expect(CrewStore.earlierTime('yesterday at 9 pm', now), DateTime(2027, 1, 9, 21));
    expect(() => CrewStore.earlierTime('8 pm', now), throwsFormatException);
    expect(() => CrewStore.earlierTime('12:99', now), throwsFormatException);
  });

  test('Earlier finish uses the supplied time rather than the current clock', () {
    final start = DateTime(2027, 1, 10, 8);
    final end = DateTime(2027, 1, 10, 8, 30);
    final timer = Activity('test', 'Reading', 'running', [[start.millisecondsSinceEpoch]]);
    final finished = timer.change(ActivityAction.finish, end);
    expect(finished.elapsed(DateTime(2027, 1, 10, 9)), const Duration(minutes: 30));
  });

  for (final first in ['Done', 'Start timer']) {
    testWidgets('$first choices only appear after send and accept earlier time', (tester) async {
      final store = _ChatStore();
      await tester.pumpWidget(MaterialApp(home: CrewChat(store: store)));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Had lunch');
      await tester.pumpAndSettle();
      expect(find.text('Done'), findsNothing);
      expect(find.text('Start timer'), findsNothing);
      await tester.tap(find.byTooltip('Send'));
      await tester.pumpAndSettle();
      expect(find.text('Done'), findsOneWidget);
      expect(find.text('Start timer'), findsOneWidget);
      await tester.tap(find.text(first));
      await tester.pumpAndSettle();
      expect(find.text('Now'), findsOneWidget);
      expect(find.text('Earlier time'), findsOneWidget);
      await tester.tap(find.text('Earlier time'));
      await tester.pumpAndSettle();
      expect(find.text('What time?'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '8:30 am');
      await tester.tap(find.byTooltip('Send'));
      await tester.pumpAndSettle();
      expect(store.choices, [first == 'Done' ? 'done' : 'start', 'earlier', 'time']);
      expect(store.enteredTime, '8:30 am');
      expect(find.text('Saved.'), findsOneWidget);
    });
  }
}
