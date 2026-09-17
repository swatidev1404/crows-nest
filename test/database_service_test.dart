import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:crows_nest/services/backup_data.dart';
import 'package:crows_nest/services/database_service.dart';

Map<String, dynamic> backup() => {
  'app': 'crows_nest',
  'version': 1,
  'data': {
    for (final table in BackupData.tables) table: <Map<String, dynamic>>[],
  },
};
Map<String, dynamic> note(int id, String content) => {
  'id': id,
  'date': '2026-09-16',
  'timestamp': '2026-09-16T12:00:00',
  'content': content,
  'tag': 'Thought',
};

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late DatabaseService service;
  late Database db;
  setUp(() async {
    service = await DatabaseService.openForTesting(inMemoryDatabasePath);
    db = await service.database;
    await db.insert('journal_notes', note(1, 'Keep me'));
  });
  tearDown(() async => db.close());

  test('Invalid envelopes cannot erase existing records', () async {
    for (final input in [
      {},
      {'app': 'other', 'version': 1},
      {...backup(), 'version': 2},
      {...backup(), 'data': {}},
    ]) {
      await expectLater(
        service.importAllDataFromJson(Map<String, dynamic>.from(input)),
        throwsFormatException,
      );
      expect((await db.query('journal_notes')).single['content'], 'Keep me');
    }
  });
  test('Malformed rows cannot erase existing records', () async {
    final input = backup();
    input['data']['journal_notes'] = [
      {'id': 2, 'content': 'Incomplete'},
    ];
    await expectLater(
      service.importAllDataFromJson(input),
      throwsFormatException,
    );
    expect((await db.query('journal_notes')).single['content'], 'Keep me');
  });
  test('Duplicate IDs are rejected before restore', () async {
    final input = backup();
    input['data']['journal_notes'] = [note(2, 'A'), note(2, 'B')];
    await expectLater(
      service.importAllDataFromJson(input),
      throwsFormatException,
    );
    expect((await db.query('journal_notes')).single['id'], 1);
  });
  test('Replace restores complete data and removes stale settings', () async {
    await service.setSetting('old', 'value');
    final input = backup();
    input['data']['journal_notes'] = [note(2, 'Restored')];
    await service.importAllDataFromJson(input);
    expect((await db.query('journal_notes')).single['content'], 'Restored');
    expect(await db.query('app_settings'), isEmpty);
  });
  test(
    'Merge adds nonconflicting records without deleting existing ones',
    () async {
      final input = backup();
      input['data']['journal_notes'] = [note(2, 'New')];
      await service.importAllDataFromJson(input, replaceExisting: false);
      expect(await db.query('journal_notes'), hasLength(2));
    },
  );
  test('Conflicting merge rolls back earlier inserts', () async {
    final input = backup();
    input['data']['journal_notes'] = [note(2, 'New'), note(1, 'Overwrite')];
    await expectLater(
      service.importAllDataFromJson(input, replaceExisting: false),
      throwsFormatException,
    );
    expect((await db.query('journal_notes')).single['content'], 'Keep me');
  });
  test('Merging an identical exported backup is idempotent', () async {
    final input = await service.exportAllDataAsJson();
    final counts = await service.importAllDataFromJson(
      input,
      replaceExisting: false,
    );
    expect(counts.values.every((count) => count == 0), isTrue);
    expect(await db.query('journal_notes'), hasLength(1));
  });
  test('Broken parent references are rejected', () async {
    final input = backup();
    input['data']['execution_sessions'] = [
      {
        'id': 1,
        'blockId': 999,
        'startTime': '2026-09-16T12:00:00',
        'endTime': null,
      },
    ];
    await expectLater(
      service.importAllDataFromJson(input),
      throwsFormatException,
    );
    expect(await db.query('journal_notes'), hasLength(1));
  });
  test('Version 1 upgrade creates the current schema only once', () async {
    final dir = await Directory.systemTemp.createTemp('crows-migration-');
    final path = '${dir.path}/legacy.db';
    try {
      final legacy = await openDatabase(
        path,
        version: 1,
        onCreate: (db, _) async {
          await db.execute('CREATE TABLE blocks (id INTEGER PRIMARY KEY)');
          await db.execute('CREATE TABLE tasks (id INTEGER PRIMARY KEY)');
          await db.execute(
            'CREATE TABLE execution_sessions (id INTEGER PRIMARY KEY)',
          );
        },
      );
      await legacy.close();
      final upgraded = await DatabaseService.openForTesting(path);
      final upgradedDb = await upgraded.database;
      try {
        expect(await upgradedDb.getVersion(), 5);
        expect(
          (await upgradedDb.rawQuery(
            'PRAGMA table_info(blocks)',
          )).where((row) => row['name'] == 'recurrence'),
          hasLength(1),
        );
        expect(await upgradedDb.query('journal_notes'), isEmpty);
      } finally {
        await upgradedDb.close();
      }
    } finally {
      await dir.delete(recursive: true);
    }
  });
}
