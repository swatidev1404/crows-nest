import 'package:crows_nest/screens/reminder_settings.dart';
import 'package:crows_nest/services/reminders.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(Reminders.channel, null));

  testWidgets('Shows timing warning and independently opts into speech', (
    tester,
  ) async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(Reminders.channel, (call) async {
      calls.add(call);
      return {
        'enabled': true,
        'allowed': true,
        'exact': false,
        'speak': call.arguments['speak'] ?? false,
        'next': 0,
      };
    });
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: ReminderSettings())),
    );
    await tester.pumpAndSettle();
    expect(find.text('Allow precise timing'), findsOneWidget);
    expect(calls.single.arguments['ask'], false);
    await tester.tap(find.text('Speak reminders aloud'));
    await tester.pumpAndSettle();
    expect(calls.last.method, 'configure');
    expect(calls.last.arguments['speak'], true);
    expect(calls.last.arguments['enabled'], isNull);
  });

  testWidgets('Blocked notifications link to Android controls', (tester) async {
    final calls = <String>[];
    messenger.setMockMethodCallHandler(Reminders.channel, (call) async {
      calls.add(call.method);
      return {
        'enabled': true,
        'allowed': false,
        'exact': true,
        'speak': false,
        'next': 0,
      };
    });
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: ReminderSettings())),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Allow notifications'));
    await tester.pumpAndSettle();
    expect(calls, ['refresh', 'notifications']);
  });

  testWidgets('Alarm errors do not throw after saving the routine', (
    tester,
  ) async {
    messenger.setMockMethodCallHandler(Reminders.channel, (call) async {
      throw PlatformException(code: 'alarms');
    });
    expect(await Reminders.refresh(ask: true), isNull);
  });

  testWidgets(
    'Chat points to the missing permission and can be dismissed for today',
    (tester) async {
      var allowed = false;
      var exact = false;
      var dismissed = false;
      var upcoming = true;
      var enabled = true;
      final calls = <String>[];
      messenger.setMockMethodCallHandler(Reminders.channel, (call) async {
        calls.add(call.method);
        if (call.method == 'dismiss') dismissed = true;
        return {
          'enabled': enabled,
          'allowed': allowed,
          'exact': exact,
          'speak': false,
          'next': 0,
          'upcoming': upcoming,
          'dismissed': dismissed,
        };
      });
      await Reminders.refresh();
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: ReminderPermissionCard())),
      );
      await tester.tap(find.text('Allow notifications'));
      expect(calls.last, 'notifications');
      allowed = true;
      await Reminders.refresh();
      await tester.pump();
      await tester.tap(find.text('Allow Alarms & reminders'));
      expect(calls.last, 'exact');
      await tester.tap(find.byTooltip('Dismiss for today'));
      await tester.pumpAndSettle();
      expect(find.byType(Card), findsNothing);
      dismissed = false;
      await Reminders.refresh();
      await tester.pump();
      expect(find.byType(Card), findsOneWidget);
      exact = true;
      await Reminders.refresh();
      await tester.pump();
      expect(find.byType(Card), findsNothing);
      exact = false;
      enabled = false;
      await Reminders.refresh();
      await tester.pump();
      expect(find.byType(Card), findsNothing);
      enabled = true;
      upcoming = false;
      await Reminders.refresh();
      await tester.pump();
      expect(find.byType(Card), findsNothing);
    },
  );
}
