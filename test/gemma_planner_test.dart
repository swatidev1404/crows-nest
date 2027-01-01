import 'package:crows_nest/screens/gemma_settings.dart';
import 'package:crows_nest/services/crew_language.dart';
import 'package:crows_nest/services/gemma_planner.dart';
import 'package:crows_nest/services/routine_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 12, 28, 14);
  test(
    'only the activity goes to Gemma and its draft has no existing series ID',
    () async {
      const request = 'Kal subah 8 baje walk yaad dilana';
      expect(CrewLanguage.parse(request, now), isNull);
      final result = await GemmaPlanner.propose(
        request,
        now,
        generate: (prompt) async {
          expect(prompt, contains('walk yaad dilana'));
          expect(prompt, isNot(contains('subah')));
          return 'Walk yaad dilana\n';
        },
      );
      expect(result!.title, 'Walk');
      expect(result.id, isEmpty);
      expect(result.minute, 480);
      expect(result.effective, DateTime(2026, 12, 29));
      expect(result.cadence, Cadence.once);
      expect(result.duration, 30);
    },
  );
  test(
    'spoken hours, duration and next occurrence come from the request',
    () async {
      for (final (command, cadence, minute, duration, day) in [
        (
          'Every morning at eight remind me to call Mum',
          Cadence.daily,
          480,
          30,
          29,
        ),
        ('Roz shaam 6 baje yoga yaad dilana', Cadence.daily, 1080, 30, 28),
        ('Pencil in time for writing tonight at 8', Cadence.once, 1200, 30, 28),
        (
          'Block 20 minutes tomorrow evening at seven for reading',
          Cadence.once,
          1140,
          20,
          29,
        ),
        ('Tomorrow morning at 9:15 do yoga', Cadence.once, 555, 30, 29),
      ]) {
        expect(CrewLanguage.parse(command, now), isNull, reason: command);
        final result = await GemmaPlanner.propose(
          command,
          now,
          generate: (_) async => 'Task',
        );
        expect(result, isNotNull, reason: command);
        expect(result!.cadence, cadence);
        expect(result.minute, minute);
        expect(result.duration, duration);
        expect(result.effective, DateTime(2026, 12, day));
      }
    },
  );
  test(
    'cannot create new times, change schedules or run an arbitrary reply',
    () async {
      for (final command in [
        'What is up?',
        'Drink water every two hours from 9 am to 5 pm',
        'Cancel reading tomorrow evening at 7',
        'Do yoga tomorrow morning at 25',
        'Walk this morning at 8',
        'Walk tomorrow morning at 9 and 11',
        'Walk tomorrow morning at 9 pm',
        'Move reading tomorrow morning at 8',
      ]) {
        expect(
          await GemmaPlanner.propose(
            command,
            now,
            generate: (_) async => fail(command),
          ),
          isNull,
        );
      }
      const request = 'Every morning at eight remind me to call Mum';
      for (final output in [
        'NONE',
        'Saved',
        'Read\nCancel',
        '{"series":"x"}',
        'Walk at 09:00',
        'a' * 101,
      ]) {
        await expectLater(
          GemmaPlanner.propose(request, now, generate: (_) async => output),
          throwsFormatException,
        );
      }
      expect(
        await GemmaPlanner.propose(request, now, generate: (_) async => null),
        isNull,
      );
    },
  );
  testWidgets(
    'setup, verified import, disabling and removal use explicit choices',
    (tester) async {
      final calls = <String>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(GemmaPlanner.channel, (call) async {
        calls.add(call.method);
        return switch (call.method) {
          'status' || 'remove' => 'missing',
          'import' => 'enabled',
          'enable' => call.arguments == true ? 'enabled' : 'disabled',
          _ => throw PlatformException(code: 'unexpected'),
        };
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(GemmaPlanner.channel, null),
      );
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: SingleChildScrollView(child: GemmaSettings())),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> tap(String label) async {
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
      }

      await tap('Gemma · Local AI');
      expect(calls, ['status']);
      await tap('Import model');
      expect(find.text('On · Gemma 3 1B'), findsOneWidget);
      await tap('Use Gemma for scheduling');
      expect(find.text('Off · Model installed'), findsOneWidget);
      await tap('Remove model and cache');
      await tap('Remove');
      expect(calls, ['status', 'import', 'enable', 'remove']);
    },
  );

  testWidgets(
    'Test Gemma asks the native model for a sample without saving it',
    (tester) async {
      final calls = <String>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(GemmaPlanner.channel, (call) async {
        calls.add(call.method);
        if (call.method == 'status') return 'enabled';
        if (call.method == 'draft') {
          expect(call.arguments, contains('walk yaad dilana'));
          return 'walk yaad dilana';
        }
        throw PlatformException(code: 'unexpected');
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(GemmaPlanner.channel, null),
      );
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: SingleChildScrollView(child: GemmaSettings())),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Gemma · Local AI'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Test Gemma'));
      await tester.pumpAndSettle();
      expect(calls, ['status', 'draft']);
      expect(find.textContaining('Gemma returned “walk”'), findsOneWidget);
      expect(find.textContaining('Nothing was saved.'), findsOneWidget);
    },
  );
}
