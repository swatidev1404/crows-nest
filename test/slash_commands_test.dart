import 'package:crows_nest/screens/crew_chat.dart';
import 'package:crows_nest/services/activity_log.dart';
import 'package:crows_nest/services/crew_store.dart';
import 'package:crows_nest/services/gemma_planner.dart';
import 'package:crows_nest/services/reminders.dart';
import 'package:crows_nest/services/routine_store.dart';
import 'package:crows_nest/services/slash_commands.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Store extends CrewStore {
  final sent = <String>[];
  @override
  Future<MessageRow?> openChat(DateTime now) async => null;

  @override
  Future<Activity?> timer() async => null;
  @override
  Future<List<MessageRow>> page({int? before}) async => [];
  @override
  Future<String> send(
    String text, {
    DateTime? selected,
    CalendarRoutine? original,
  }) async {
    sent.add(text);
    return 'Received';
  }
}

void main() {
  final registry = SlashRegistry();
  final now = DateTime(2027, 1, 1, 10);
  test('Only a leading slash is special and command names ignore case', () {
    expect(registry.parse('Take a walk/run tomorrow at 7 pm'), isNull);
    expect(
      registry.parse('  /START   Writing Code ')!.activity!.title,
      'Writing Code',
    );
    expect(registry.parse('/done')!.activity!.action, ActivityAction.finish);
    expect(
      registry.parse('/log Coffee')!.activity!.action,
      ActivityAction.instant,
    );
    for (final text in [
      '/oops',
      '/start',
      '/today extra',
      '/voice on',
      '/repeat',
    ]) {
      expect(() => registry.parse(text), throwsFormatException);
    }
  });
  test('All examples parse, and scheduling requires a valid draft', () {
    for (final spec in registry.search('')) {
      expect(registry.parse(spec.usage)!.name, spec.name);
    }
    expect(
      registry.parse('/schedule Walk tomorrow at 7 am')!.schedule(now).minute,
      420,
    );
    final recurring = registry
        .parse('/repeat Read weekdays at 8 pm for 20 min')!
        .schedule(now);
    expect(recurring.cadence, Cadence.weekdays);
    expect(recurring.duration, 20);
    for (final text in [
      '/repeat Walk tomorrow at 7 pm',
      '/schedule Walk today at 8 am',
      '/schedule nonsense',
    ]) {
      expect(() => registry.parse(text)!.schedule(now), throwsFormatException);
    }
  });
  test('Local commands are searchable and cannot replace built-ins', () async {
    final custom = SlashRegistry();
    custom.register(
      SlashCommand(
        'tables',
        'Practise multiplication',
        handler: (args, now) async => 'Ready',
      ),
    );
    expect(custom.search('multiplication').single.name, 'tables');
    expect(await custom.parse('/tables')!.spec.handler!('', now), 'Ready');
    expect(
      () => custom.register(
        SlashCommand('done', 'Override', handler: (_, _) async => ''),
      ),
      throwsArgumentError,
    );
  });

  testWidgets(
    'Small phone menu filters, inserts examples and sends only on request',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 440));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final store = _Store();
      await tester.pumpWidget(MaterialApp(home: CrewChat(store: store)));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Slash commands'));
      await tester.pumpAndSettle();
      expect(find.text('Commands'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '/sch');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('slash-schedule')));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        '/schedule ',
      );
      await tester.tap(find.text('Try /schedule Walk tomorrow at 7 am'));
      await tester.pumpAndSettle();
      expect(store.sent, isEmpty);
      await tester.tap(find.byTooltip('Send'));
      await tester.pumpAndSettle();
      expect(store.sent, ['/schedule Walk tomorrow at 7 am']);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('Help, unknown commands and controls do not leak into chat', (
    tester,
  ) async {
    final store = _Store();
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      GemmaPlanner.channel,
      (call) async => 'missing',
    );
    messenger.setMockMethodCallHandler(
      Reminders.channel,
      (call) async => {
        'enabled': true,
        'allowed': true,
        'exact': true,
        'next': 0,
        'speak': false,
      },
    );
    addTearDown(() {
      messenger.setMockMethodCallHandler(GemmaPlanner.channel, null);
      messenger.setMockMethodCallHandler(Reminders.channel, null);
    });
    await tester.pumpWidget(MaterialApp(home: CrewChat(store: store)));
    await tester.pumpAndSettle();
    Future<void> send(String command) async {
      await tester.enterText(find.byType(TextField), command);
      await tester.tap(find.byTooltip('Send'));
      await tester.pumpAndSettle();
    }

    await send('/help');
    expect(find.text('Commands'), findsOneWidget);
    await tester.tap(find.byTooltip('Close commands'));
    await tester.pumpAndSettle();
    await send('/voice');
    expect(find.text('Speak reminders aloud'), findsOneWidget);
    Navigator.pop(tester.element(find.text('Speak reminders aloud')));
    await tester.pumpAndSettle();
    await send('/gemma');
    expect(find.text('Import model'), findsOneWidget);
    Navigator.pop(tester.element(find.text('Import model')));
    await tester.pumpAndSettle();
    await send('/typo');
    expect(find.textContaining('Unknown command.'), findsOneWidget);
    expect(store.sent, isEmpty);
  });
}
