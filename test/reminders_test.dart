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

  testWidgets('A muted channel has a shortcut in chat and in voice settings', (
    tester,
  ) async {
    final calls = <String>[];
    messenger.setMockMethodCallHandler(Reminders.channel, (call) async {
      calls.add(call.method);
      if (call.method == 'channel') return null;
      return {
        'enabled': true,
        'allowed': true,
        'exact': true,
        'speak': true,
        'upcoming': true,
        'next': 0,
        'speechBlock': 'channel',
      };
    });
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: ReminderSettings())),
    );
    await tester.pumpAndSettle();
    expect(Reminders.status.value?.missingPermission, 'channel');
    await tester.tap(find.text('Reminder sound settings'));
    await tester.pumpAndSettle();
    expect(calls.last, 'channel');
  });

  testWidgets('Speech test shows offline voice failures and can be retried', (
    tester,
  ) async {
    var count = 0;
    messenger.setMockMethodCallHandler(Reminders.channel, (call) async {
      if (call.method == 'testSpeech') {
        expect(call.arguments, isNull);
        return count++ == 0 ? 'voice' : 'done';
      }
      return {
        'enabled': true,
        'allowed': true,
        'exact': true,
        'speak': true,
        'next': 0,
        'lastSpeech': 'volume',
      };
    });
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: ReminderSettings())),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Turn up media volume'), findsOneWidget);
    await tester.tap(find.text('Test reminder voice'));
    await tester.pumpAndSettle();
    expect(find.text('Speech settings'), findsOneWidget);
    await tester.tap(find.text('Test reminder voice'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Android finished playback'), findsOneWidget);
    expect(find.text('Speech settings'), findsNothing);
  });
}
