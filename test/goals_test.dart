import 'dart:io';
import 'dart:convert';
import 'package:crows_nest/goals/commands.dart';
import 'package:crows_nest/goals/language.dart';
import 'package:crows_nest/goals/model.dart' hide Row;
import 'package:crows_nest/goals/store.dart';
import 'package:crows_nest/services/activity_log.dart';
import 'package:crows_nest/services/crew_store.dart';
import 'package:crows_nest/services/database_service.dart';
import 'package:crows_nest/services/routine_store.dart';
import 'package:crows_nest/screens/crew_chat.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _Fake extends CrewStore {
  @override
  Future<List<Progress>> goals() async => [];
  @override
  Future<Activity?> timer() async => null;
  @override
  Future<List<MessageRow>> page({int? before}) async => [];
  @override
  Future<MessageRow?> openChat(DateTime now) async => null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final date = DateTime(2027, 2, 10);
  final jan = DateTime(2027, 1, 30);
  final crew = CrewStore();
  late Directory dir;
  late Database db;
  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    dir = await Directory.systemTemp.createTemp('goals-lab');
    await databaseFactory.setDatabasesPath(dir.path);
    db = await DatabaseService().database;
  });
  tearDownAll(() async {
    await db.close();
    await dir.delete(recursive: true);
  });
  Future<String?> run(String verb, String text, DateTime at) =>
      db.transaction((tx) => GoalCommands.run(tx, verb, text, at));

  test(
    'Five calendar windows with Monday, leap day and quarter boundaries',
    () {
      expect(Horizon.week.start(DateTime(2027, 1, 1)), DateTime(2026, 12, 28));
      expect(
        Horizon.month.start(DateTime(2028, 2, 29), 1),
        DateTime(2028, 3, 1),
      );
      expect(Horizon.quarter.start(DateTime(2027, 12, 31), 1), DateTime(2028));
      final g = GoalLanguage.parse('Publish 48 videos yearly', date);
      final p = Progress(g, [Entry(jan, 'log', 1), Entry(date, 'log', 1)]);
      expect(
        [for (final h in Horizon.values) p.score(h, date).actual],
        [1, 1, 1, 2, 2],
      );
      expect(p.score(Horizon.quarter, date).target, 12);
      expect(p.score(Horizon.month, date).target, 4);
      expect(p.score(Horizon.year, date).fraction, closeTo(2 / 48, 0.0001));
    },
  );
  test(
    'Natural goal and journal bypass ambiguous activity and scheduling prompts',
    () async {
      expect(
        await crew.send('I want to read 24 books this year.'),
        contains('24 books'),
      );
      await expectLater(
        crew.send('/goal Read 18 books yearly'),
        throwsFormatException,
      );
      await crew.send('/log Read 1');
      expect(await crew.send('/progress read'), contains('1 / 24 books'));
      await crew.send('/undo Read');
      expect(await crew.send('/progress read'), contains('0 / 24'));
      await crew.send('/idea Meet @friend tomorrow at 7 pm');
      await crew.send('Note: Project notes\nKeep  spacing');
      expect(await crew.send('/ideas friend'), contains('@friend'));
      expect(await crew.send('/notes'), contains('Keep  spacing'));
      expect(await db.query('routine_versions'), isEmpty);
      expect(await db.query('activities'), isEmpty);
      await crew.send('A spare thought');
      await crew.chooseActivity((await crew.page()).first, 'idea');
      expect(await crew.send('/ideas spare'), contains('A spare thought'));
    },
  );
  test(
    'Rebalance needs confirmation, preserves past periods and main budget',
    () async {
      await run('goal', 'Books 24 books yearly', jan);
      await run('log', 'Books 1', jan);
      await run('rebalance', 'Books', date);
      expect(
        (await GoalStore.get(db, 'Books')).targetAt(Horizon.month, date),
        2,
      );
      await run('rebalance', 'Books apply', date);
      final p = await GoalStore.get(db, 'Books');
      expect(p.targetAt(Horizon.month, jan), 2);
      expect(p.targetAt(Horizon.month, date), 3);
      expect(
        [
          for (var m = 2; m <= 12; m++)
            p.targetAt(Horizon.month, DateTime(2027, m))!,
        ].reduce((a, b) => a + b),
        23,
      );
      expect(p.targetAt(Horizon.year, date), 24);
      await run('breakdown', 'Books weekly 1', date);
      expect(
        (await GoalStore.get(db, 'Books')).targetAt(Horizon.week, date),
        1,
      );
      expect(await run('review', 'last month', date), contains('1 / 2 books'));
    },
  );
  test(
    'Reset and carry record different targets without copying logs',
    () async {
      await run('goal', 'Draw 4 times a week', jan);
      await run('log', 'Draw 1', jan);
      final next = DateTime(2027, 2, 1);
      expect((await GoalStore.get(db, 'Draw')).mainTarget(next), 4);
      await run('carry', 'Draw on', next);
      final p = await GoalStore.get(db, 'Draw');
      expect(p.mainTarget(next), 7);
      expect(p.score(Horizon.week, next).actual, 0);
      expect(p.score(Horizon.week, jan).actual, 1);
    },
  );
  test(
    'Timer credits finished spans once and splits midnight without pauses',
    () async {
      await crew.send('/goal Study 100 hours yearly');
      await crew.send('/link Study to Reading');
      await expectLater(
        crew.send('/link Study to Reading'),
        throwsFormatException,
      );
      final spans = [
        [
          DateTime(2027, 1, 31, 23, 30).millisecondsSinceEpoch,
          DateTime(2027, 2, 1, 0, 30).millisecondsSinceEpoch,
        ],
        [
          DateTime(2027, 2, 1, 1).millisecondsSinceEpoch,
          DateTime(2027, 2, 1, 2).millisecondsSinceEpoch,
        ],
      ];
      for (int i = 0; i < 2; i++) {
        await db.transaction(
          (tx) => GoalStore.activity(tx, 'same', 'reading', spans),
        );
      }
      final p = await GoalStore.get(db, 'Study');
      expect(p.score(Horizon.month, date).actual, 1.5);
      expect(p.score(Horizon.year, date).actual, 2);
      await crew.send('/start Reading');
      await crew.chooseActivity((await crew.page()).first, 'now');
      await crew.send('/pause Study');
      expect((await crew.timer())!.running, isTrue);
      await crew.send('/pause');
      expect((await crew.timer())!.running, isFalse);
      await crew.send('/resume Study');
      await crew.send('/done');
      await crew.chooseActivity((await crew.page()).first, 'now');
      await crew.send('Spent 30 minutes on Reading');
      expect(
        (await GoalStore.get(
          db,
          'Study',
        )).logs.fold<double>(0, (a, e) => a + e.value),
        closeTo(2.5, 0.01),
      );
    },
  );
  test(
    'Completion only, no credit for routine creation or skipped sessions',
    () async {
      final today = Horizon.day.start(DateTime.now());
      await RoutineStore().save(
        CalendarRoutine('walking', 'Walk', today, Cadence.daily, 0, 1),
      );
      await crew.send('/goal Fitness 4 times weekly');
      await crew.send('/link Fitness to routine Walk');
      expect((await GoalStore.get(db, 'Fitness')).logs, isEmpty);
      await crew.send('/done Walk');
      expect((await GoalStore.get(db, 'Fitness')).logs.single.value, 1);
      await expectLater(crew.send('/done Walk'), throwsFormatException);
      await crew.send('/unlink Fitness');
      await crew.send('/link Fitness to Stretch');
      await crew.send('/log Stretch');
      await crew.chooseActivity((await crew.page()).first, 'now');
      expect((await GoalStore.get(db, 'Fitness')).logs.length, 2);
    },
  );
  test(
    'Milestone weights, latest values, average, limits and daily check-ins',
    () async {
      await crew.send('/goal project Launch quarterly');
      await crew.send('/step Launch 30 Design');
      await expectLater(
        crew.send('/step Launch 80 Build'),
        throwsFormatException,
      );
      expect(await crew.send('/log Launch | Design'), contains('30%'));
      await expectLater(
        crew.send('/log Launch | Design'),
        throwsFormatException,
      );
      await crew.send('/goal Chess 1000 to 1500 yearly');
      await crew.send('/log Chess 1100');
      await crew.send('/log Chess 1250');
      expect(await crew.send('/progress Chess'), contains('50%'));
      await crew.send('/goal average Sleep 7 hours weekly');
      await crew.send('/log Sleep 6');
      expect(await crew.send('/log Sleep 8'), contains('avg 7 / 7'));
      await crew.send('/goal limit Spend 2000 rupees monthly');
      expect(
        await crew.send('/log Spend 2100'),
        contains('100 rupees over limit'),
      );
      await crew.send('/goal avoid Soda weekly');
      await crew.send('/log Soda missed');
      expect(await crew.send('/log Soda clear'), contains('1 / 1 clear days'));
    },
  );
  test(
    'New backup round trip, rejects broken goal refs and supports v4',
    () async {
      await crew.send('/goal Backup 2 tasks daily');
      await crew.send('/log Backup 1');
      final svc = DatabaseService();
      final file =
          jsonDecode(jsonEncode(await svc.exportAllDataAsJson()))
              as Map<String, dynamic>;
      expect(file['version'], 5);
      await svc.restoreBackup(file);
      expect((await GoalStore.get(db, 'Backup')).logs.single.value, 1);
      final data = file['data'] as Map;
      data['goal_events'][0]['goal'] = -2;
      expect(() => DatabaseService.checkedBackup(file), throwsFormatException);
      for (final t in GoalStore.tables) {
        data.remove(t);
      }
      file['version'] = 4;
      expect(DatabaseService.checkedBackup(file)['crew_goals'], isEmpty);
    },
  );
  testWidgets('Prompts and goal examples stay editable on a small phone', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 520));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home: CrewChat(store: _Fake())));
    await tester.pumpAndSettle();
    for (final label in ['Goals', 'Idea', 'Note', 'Log']) {
      expect(find.text(label), findsOneWidget);
    }
    await tester.tap(find.text('Goals'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Read 24 books this year'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      '/goal Read 24 books this year',
    );
    expect(tester.takeException(), isNull);
  });
}
