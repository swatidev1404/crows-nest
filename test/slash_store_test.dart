import 'dart:io';
import 'package:crows_nest/services/crew_store.dart';
import 'package:crows_nest/services/database_service.dart';
import 'package:crows_nest/services/gemma_planner.dart';
import 'package:crows_nest/services/reminders.dart';
import 'package:crows_nest/services/routine_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final store = CrewStore();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  var drafts = 0, alarms = 0;
  late Directory dir;
  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    dir = await Directory.systemTemp.createTemp('crew-commands');
    await databaseFactory.setDatabasesPath(dir.path);
    messenger.setMockMethodCallHandler(GemmaPlanner.channel, (call) async {
      drafts++;
      return 'Walk';
    });
    messenger.setMockMethodCallHandler(Reminders.channel, (call) async {
      alarms++;
      return {
        'enabled': true,
        'allowed': true,
        'next': 0,
        'exact': true,
        'speak': false,
      };
    });
  });
  tearDownAll(() async {
    messenger.setMockMethodCallHandler(GemmaPlanner.channel, null);
    messenger.setMockMethodCallHandler(Reminders.channel, null);
    await (await DatabaseService().database).close();
    await dir.delete(recursive: true);
  });

  test(
    'Slash drafts require confirmation, refresh alarms and never use Gemma',
    () async {
      final db = await DatabaseService().database;
      expect(
        await store.send('/schedule Read tomorrow at 7 pm'),
        contains('Read'),
      );
      expect(await db.query('routine_versions'), isEmpty);
      await store.decide((await store.page()).first, false);
      expect(alarms, 0);
      expect(await store.send('/repeat Walk daily at 8 am'), contains('daily'));
      final draft = (await store.page()).first;
      await store.decide(draft, true);
      expect(alarms, 1);
      expect((await db.query('routine_versions')).single['title'], 'Walk');
      expect(await store.send('/tomorrow'), contains('Walk'));
      await expectLater(
        store.send('/schedule not a valid slot'),
        throwsFormatException,
      );
      await expectLater(
        store.send('/repeat Read tomorrow at 9 am'),
        throwsFormatException,
      );
      await expectLater(store.send('/oops'), throwsFormatException);
      expect(drafts, 0);
      expect(
        await store.send('Kal subah 8 baje walk yaad dilana'),
        contains('Gemma draft'),
      );
      expect(drafts, 1);
    },
  );

  test(
    'Start, pause, resume, finish and log keep existing time choices',
    () async {
      expect(await store.send('/start Writing'), contains('start now'));
      await store.chooseActivity((await store.page()).first, 'now');
      expect(await store.send('/pause'), contains('paused'));
      expect(await store.send('/status'), contains('Writing'));
      expect(await store.send('/resume'), contains('resumed'));
      expect(await store.send('/done'), contains('finish the timer'));
      await store.chooseActivity((await store.page()).first, 'now');
      expect(await store.timer(), isNull);
      await store.send('/log Coffee');
      await store.chooseActivity((await store.page()).first, 'now');
      expect(await store.send('/today'), contains('Coffee'));
    },
  );

  test(
    'Done marks a due calendar entry only once and rejects ambiguous names',
    () async {
      final now = DateTime.now();
      final date = DateTime(now.year, now.month, now.day);
      for (final name in ['Stretch', 'Read', 'Read']) {
        await RoutineStore().save(
          CalendarRoutine('', name, date, Cadence.once, 0, 1),
        );
      }
      expect(await store.send('/done'), contains('/done Stretch'));
      await expectLater(store.send('/done Read'), throwsFormatException);
      final before = alarms;
      expect(await store.send('/done stretch'), contains('Completed Stretch'));
      expect(alarms, before + 1);
      await expectLater(store.send('/done stretch'), throwsFormatException);
      expect(
        (await (await DatabaseService().database).query(
          'routine_results',
        )).single['title'],
        'Stretch',
      );
    },
  );
  test(
    'Named greetings persist once per day, with no alarms or inference',
    () async {
      final before = (drafts, alarms);
      final now = DateTime.now();
      final jan = DateTime(now.year + 1, 1, 1);
      expect(await store.openChat(now), isNull);
      expect(await store.send('Call me Sam!'), contains('Sam'));
      expect(await store.openChat(now), isNull);
      expect(await store.send('Hi Redscarf!'), 'Hey, Sam! What’s up?');
      expect(await store.send('Happy New Year!'), contains('you too, Sam'));
      expect(await store.send('Thank you'), 'Anytime, Sam!');
      await expectLater(store.send('/name 123'), throwsFormatException);
      await expectLater(store.send('/greetings soon'), throwsFormatException);

      final rows = await Future.wait([
        store.openChat(jan),
        CrewStore().openChat(jan),
      ]);
      final wish = rows.whereType<MessageRow>().single;
      expect(wish['body'], startsWith('Happy New Year, Sam!'));
      expect(wish['body'], contains(jan.year.toString()));
      expect((await store.page()).first['id'], wish['id']);
      expect(await store.openChat(DateTime(jan.year, 1, 1, 23, 59)), isNull);
      final morning = await store.openChat(DateTime(jan.year, 1, 2, 7));
      expect(morning!['body'], startsWith('Morning, Sam!'));
      expect(morning['draft'], isNull);
      await store.send('/greetings off');
      final next = DateTime(jan.year, 1, 3, 18);
      expect(await store.openChat(next), isNull);
      await store.send('/name Ana María');
      expect(await store.openChat(next), isNull);
      await store.send('/greetings on');
      expect(
        (await store.openChat(next))!['body'],
        startsWith('Evening, Ana María!'),
      );
      expect((drafts, alarms), before);
    },
  );

  test('Date changes at midnight and failed writes can retry', () async {
    final db = await DatabaseService().database;
    await store.send('/name Robin');
    final late = DateTime(2042, 12, 31, 23, 59);
    expect((await store.openChat(late))!['body'], contains('Still up?'));
    await db.execute(
      """CREATE TEMP TRIGGER fail_greeting BEFORE INSERT ON crew_messages
      WHEN NEW.sender = 'greeting' BEGIN SELECT RAISE(ABORT, 'test'); END""",
    );
    final jan = DateTime(2043, 1, 1);
    try {
      await expectLater(store.openChat(jan), throwsA(isA<DatabaseException>()));
    } finally {
      await db.execute('DROP TRIGGER fail_greeting');
    }
    expect(
      (await store.openChat(jan))!['body'],
      contains('Happy New Year, Robin!'),
    );
  });
}
