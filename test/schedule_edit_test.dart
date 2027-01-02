import 'dart:convert';
import 'dart:io';
import 'package:crows_nest/screens/crew_chat.dart';
import 'package:crows_nest/services/activity_log.dart';
import 'package:crows_nest/services/crew_store.dart';
import 'package:crows_nest/services/database_service.dart';
import 'package:crows_nest/services/reminders.dart';
import 'package:crows_nest/services/routine_store.dart';
import 'package:crows_nest/services/schedule_book.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

DateTime future(int n) {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day + n);
}

class _Chat extends CrewStore {
  final rule = CalendarRoutine(
    'r',
    'Morning walk',
    future(2),
    Cadence.daily,
    420,
    20,
  );
  final bool saved;
  _Chat(this.saved);
  @override
  Future<Activity?> timer() async => null;
  @override
  Future<MessageRow?> openChat(DateTime now) async => null;
  @override
  Future<ScheduleBook> schedules() async =>
      ScheduleBook([ScheduleBook.data(rule)], []);
  @override
  Future<List<MessageRow>> page({int? before}) async => [
    {
      'sender': 'scheduler',
      'id': 1,
      'sent': 1,
      'body': 'Morning walk at 7',
      'draft': jsonEncode({
        ...ScheduleBook.data(rule),
        'series': saved ? 'r' : '',
      }),
      'decision': saved ? 'Saved to calendar' : null,
    },
  ];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Database db;
  late Directory dir;
  final store = CrewStore();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  int alarms = 0;
  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    dir = await Directory.systemTemp.createTemp('crew-edit');
    await databaseFactory.setDatabasesPath(dir.path);
    db = await DatabaseService().database;
    messenger.setMockMethodCallHandler(Reminders.channel, (call) async {
      alarms++;
      return {'allowed': true, 'enabled': true, 'exact': true, 'next': 0};
    });
  });
  tearDownAll(() async {
    messenger.setMockMethodCallHandler(Reminders.channel, null);
    await db.close();
    await dir.delete(recursive: true);
  });

  test(
    'A revised draft stays unscheduled until confirmed and only saves once',
    () async {
      await store.send('/schedule Read tomorrow at 7 am');
      final first = (await store.page()).first;
      final update = CalendarRoutine(
        '',
        'Books',
        future(2),
        Cadence.once,
        485,
        20,
      );
      final second = await store.reviewEdit(update, draft: first);
      expect(second['id'], first['id']);
      expect(second['body'], contains('Books'));
      await expectLater(store.decide(first, true), throwsFormatException);
      expect(await db.query('routine_versions'), isEmpty);
      expect(alarms, 0);
      final saved = await store.decide(second, true);
      final id = jsonDecode(saved['draft'] as String)['series'];
      expect(id, isNotEmpty);
      await expectLater(store.decide(second, true), throwsFormatException);
      expect((await db.query('routine_versions')).single['series'], id);
      expect(alarms, 1);
    },
  );

  test(
    'Same titles keep independent IDs and a moved reminder leaves no duplicate',
    () async {
      final orig = (await store.schedules())
          .list('schedules', DateTime.now())
          .single;
      final id = orig.rule.id;
      await store.send('/schedule Books tomorrow at 9 am');
      await store.decide((await store.page()).first, true);
      final before = alarms;
      final newer = CalendarRoutine(
        id,
        'Library',
        future(4),
        Cadence.weekly,
        600,
        25,
      );
      final cancelled = await store.reviewEdit(newer, saved: orig);
      await store.decide(cancelled, false);
      expect((await RoutineStore().load(future(2))).single.title, 'Books');
      expect(alarms, before);
      final stale = await store.reviewEdit(newer, saved: orig);
      final draft = await store.reviewEdit(newer, saved: orig);
      final result = await store.decide(draft, true);
      expect(jsonDecode(result['draft'] as String)['series'], id);
      expect((await RoutineStore().load(future(1))).single.title, 'Books');
      expect(await RoutineStore().load(future(2)), isEmpty);
      expect((await RoutineStore().load(future(4))).single.title, 'Library');
      expect((await RoutineStore().load(future(11))).single.title, 'Library');
      await expectLater(store.decide(stale, true), throwsFormatException);
      expect(alarms, before + 1);
      expect(
        (await store.schedules()).list('schedules', DateTime.now()),
        hasLength(2),
      );
    },
  );

  test(
    'A saved repeat offer keeps exact links for each chosen weekday',
    () async {
      await store.send('/log Tea');
      await store.chooseActivity((await store.page()).first, 'now');
      final offer = (await store.page()).first;
      final activity = await store.offered(offer);
      final saved = await store.repeatActivity(
        offer,
        activity,
        'custom',
        minute: 480,
        duration: 15,
        weekdays: {1, 4},
      );
      final ids = jsonDecode(saved['draft'] as String)['ids'] as List;
      expect(ids.toSet(), hasLength(2));
      final rows = (await store.schedules()).list('recurring', DateTime.now());
      expect(
        rows
            .where((r) => ids.contains(r.rule.id))
            .map((r) => r.date.weekday)
            .toSet(),
        {1, 4},
      );
    },
  );

  test(
    'List groups repeats and excludes recorded, superseded and stopped dates',
    () {
      final now = DateTime(2027, 1, 6, 10);
      final a = CalendarRoutine(
        'a',
        'Walk',
        DateTime(2026, 12, 1),
        Cadence.daily,
        420,
        30,
      );
      final b = CalendarRoutine(
        'b',
        'Leap',
        DateTime(2096, 2, 29),
        Cadence.yearly,
        900,
        15,
      );
      final c = CalendarRoutine(
        'c',
        'Once',
        DateTime(2027, 1, 9),
        Cadence.once,
        600,
        10,
      );
      final book = ScheduleBook(
        [
          ScheduleBook.data(a),
          ScheduleBook.data(b),
          ScheduleBook.data(c),
          {
            ...ScheduleBook.data(c),
            'cadence': 'stopped',
            'effective': '2027-01-08',
          },
        ],
        [
          {'series': 'a', 'day': '2027-01-07'},
          {'series': 'a', 'day': '2027-01-06'},
        ],
      );
      expect(book.list('schedules', now).map((r) => r.rule.id), ['a', 'b']);
      expect(book.list('upcoming', now).first.date, DateTime(2027, 1, 8));
      expect(book.list('pending', now).single.date, DateTime(2027, 1, 5));
      expect(book.list('week', now), hasLength(5));
      expect(book.list('month', now), hasLength(29));
      expect(
        book.list('upcoming', DateTime(2096, 3)).last.date,
        DateTime(2104, 2, 29),
      );
    },
  );

  testWidgets(
    'The Schedules shortcut opens the list and loads the selected series',
    (tester) async {
      await tester.pumpWidget(MaterialApp(home: CrewChat(store: _Chat(true))));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Schedules'));
      await tester.pumpAndSettle();
      expect(find.text('Schedules'), findsOneWidget);
      expect(find.text('Morning walk'), findsOneWidget);
      await tester.tap(
        find.descendant(of: find.byType(ListTile), matching: find.text('Edit')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Edit schedule'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  for (final saved in [true, false]) {
    testWidgets(
      'Edit on ${saved ? "saved" : "draft"} card opens details and cancel keeps chat',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(340, 580));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(
          MaterialApp(home: CrewChat(store: _Chat(saved))),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Edit'));
        await tester.pumpAndSettle();
        expect(find.text('Edit schedule'), findsOneWidget);
        expect(find.text('Morning walk'), findsOneWidget);
        expect(find.text('Review'), findsOneWidget);
        await tester.tap(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.text('Cancel'),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Morning walk at 7'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
