import 'package:crows_nest/screens/crew_chat.dart';
import 'package:crows_nest/services/activity_log.dart';
import 'package:crows_nest/services/crew_store.dart';
import 'package:crows_nest/services/greetings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Opening extends CrewStore {
  int checks = 0;
  String? earlier;

  @override
  Future<Activity?> timer() async => null;
  @override
  Future<List<MessageRow>> page({int? before}) async => [
    {
      'id': 1,
      'sender': 'scheduler',
      'sent': 1,
      'body': 'When did you start?',
      'draft': 'activity-earlier:start:Reading',
    },
  ];
  @override
  Future<MessageRow?> openChat(DateTime now) async {
    checks++;
    return {
      'id': 2,
      'sender': 'greeting',
      'body': 'Morning, Sam!',
      'sent': now.millisecondsSinceEpoch,
    };
  }

  @override
  Future<String> chooseActivity(
    MessageRow row,
    String choice, {
    String? enteredTime,
  }) async {
    earlier = enteredTime;
    return 'Started';
  }
}

void main() {
  test('Introductions and hellos are distinct from tasks', () {
    expect(Greetings.introduction('My name is Lee.'), 'Lee');
    expect(Greetings.introduction('Call me आशा'), 'आशा');
    expect(Greetings.introduction('Call me tomorrow'), isNull);
    expect(Greetings.introduction('Call me at 5 pm'), isNull);
    expect(Greetings.introduction('Remind me to call Sam'), isNull);
    expect(Greetings.isHello('Good morning!'), isTrue);
    expect(Greetings.isHello('Hi, schedule reading tomorrow'), isFalse);
    expect(
      Greetings.message(DateTime(2028, 1, 1, 23), 'Max'),
      contains('2028'),
    );
    expect(
      Greetings.message(DateTime(2028, 1, 2, 15), 'Max'),
      isNot(contains('New Year')),
    );
  });

  testWidgets('Opening hello preserves the earlier-time chat flow', (
    tester,
  ) async {
    final store = _Opening();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(MaterialApp(home: CrewChat(store: store)));
    await tester.pumpAndSettle();
    expect(find.text('Morning, Sam!'), findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(store.checks, 1);
    await tester.enterText(find.byType(TextField), '8 am');
    await tester.tap(find.byTooltip('Send'));
    await tester.pumpAndSettle();
    expect(store.earlier, '8 am');
  });
}
