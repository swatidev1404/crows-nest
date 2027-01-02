import '../goals/store.dart';
import 'dart:convert';
import 'package:sqflite/sqflite.dart';
import 'reminders.dart';
import 'package:path/path.dart';
import 'package:crows_nest/models/block.dart';
import 'package:crows_nest/models/task.dart';
import 'package:crows_nest/models/execution_session.dart';
import 'package:crows_nest/models/weather_tag.dart';
import 'package:crows_nest/models/day_weather.dart';
import 'package:crows_nest/models/blueprint.dart';
import 'package:crows_nest/models/journal_note.dart';

class DatabaseService {
  static final DatabaseService _instance = DatabaseService._internal();
  factory DatabaseService() => _instance;
  DatabaseService._internal();

  Database? _db;

  Future<Database> get database async {
    if (_db != null) return _db!;
    _db = await _initDB();
    return _db!;
  }

  Future<Database> _initDB() async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, 'crows_nest.db');
    return await openDatabase(
      path,
      version: 9,
      onCreate: _createDB,
      onUpgrade: _upgradeDB,
    );
  }

  Future<void> _upgradeDB(Database db, int oldVersion, int newVersion) async {
    // Upgrade in place so a schema change never drops a user's timeline.
    if (oldVersion < 3) {
      await db.execute('ALTER TABLE blocks ADD COLUMN recurrence TEXT');
    }
    if (oldVersion < 4) {
      await db.execute('''
        CREATE TABLE weather_tags (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          name TEXT NOT NULL,
          icon TEXT NOT NULL,
          recurrenceRule TEXT NOT NULL
        )
      ''');
      await db.execute('''
        CREATE TABLE day_weather (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          date TEXT NOT NULL,
          activeTagIds TEXT NOT NULL
        )
      ''');
      await db.execute('''
        CREATE TABLE block_blueprints (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          title TEXT NOT NULL,
          category TEXT NOT NULL,
          startHour INTEGER NOT NULL,
          startMinute INTEGER NOT NULL,
          endHour INTEGER NOT NULL,
          endMinute INTEGER NOT NULL,
          colorValue INTEGER NOT NULL,
          requiredTagIds TEXT NOT NULL,
          excludedTagIds TEXT NOT NULL
        )
      ''');
      await db.execute('''
        CREATE TABLE task_blueprints (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          blockBlueprintId INTEGER,
          title TEXT NOT NULL,
          requiredTagIds TEXT NOT NULL,
          excludedTagIds TEXT NOT NULL,
          FOREIGN KEY (blockBlueprintId) REFERENCES block_blueprints (id) ON DELETE CASCADE
        )
      ''');
    }
    if (oldVersion < 5) {
      await db.execute('''
        CREATE TABLE journal_notes (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          date TEXT NOT NULL,
          timestamp TEXT NOT NULL,
          content TEXT NOT NULL,
          tag TEXT NOT NULL
        )
      ''');
    }
    if (oldVersion < 6) await _installScheduling(db);
    if (oldVersion < 7) await _installCrew(db);
    if (oldVersion < 8) await _installActivities(db);
    if (oldVersion < 9) await GoalStore.install(db);
  }

  Future<void> _createDB(Database db, int version) async {
    await db.execute('''
      CREATE TABLE blocks (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        title TEXT NOT NULL,
        category TEXT NOT NULL,
        date TEXT NOT NULL,
        startTime TEXT NOT NULL,
        endTime TEXT NOT NULL,
        colorValue INTEGER NOT NULL,
        recurrence TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE tasks (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        blockId INTEGER,
        title TEXT NOT NULL,
        planned INTEGER NOT NULL,
        executed INTEGER NOT NULL,
        completedPlan INTEGER NOT NULL,
        completedExecution INTEGER NOT NULL,
        FOREIGN KEY (blockId) REFERENCES blocks (id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE execution_sessions (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        blockId INTEGER NOT NULL,
        startTime TEXT NOT NULL,
        endTime TEXT,
        FOREIGN KEY (blockId) REFERENCES blocks (id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE weather_tags (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        icon TEXT NOT NULL,
        recurrenceRule TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE day_weather (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        date TEXT NOT NULL,
        activeTagIds TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE block_blueprints (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        title TEXT NOT NULL,
        category TEXT NOT NULL,
        startHour INTEGER NOT NULL,
        startMinute INTEGER NOT NULL,
        endHour INTEGER NOT NULL,
        endMinute INTEGER NOT NULL,
        colorValue INTEGER NOT NULL,
        requiredTagIds TEXT NOT NULL,
        excludedTagIds TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE task_blueprints (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        blockBlueprintId INTEGER,
        title TEXT NOT NULL,
        requiredTagIds TEXT NOT NULL,
        excludedTagIds TEXT NOT NULL,
        FOREIGN KEY (blockBlueprintId) REFERENCES block_blueprints (id) ON DELETE CASCADE
      )
    ''');
    await db.execute('''
      CREATE TABLE journal_notes (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        date TEXT NOT NULL,
        timestamp TEXT NOT NULL,
        content TEXT NOT NULL,
        tag TEXT NOT NULL
      )
    ''');
    await _installScheduling(db);
    await _installCrew(db);
    await _installActivities(db);
    await GoalStore.install(db);
  }

  Future<void> _installActivities(Database db) async {
    await db.execute('CREATE TABLE IF NOT EXISTS app_settings (key TEXT PRIMARY KEY, value TEXT NOT NULL)');
    await db.execute('''CREATE TABLE activities (
      id TEXT PRIMARY KEY NOT NULL, title TEXT NOT NULL, nameKey TEXT NOT NULL,
      started INTEGER NOT NULL, ended INTEGER, spans TEXT NOT NULL,
      state TEXT NOT NULL CHECK(state IN ('running','paused','instant','finished')))''');
    await db.execute('CREATE INDEX activity_day ON activities(started)');
    await db.execute('CREATE INDEX activity_history ON activities(nameKey,started)');
    await db.execute("""CREATE UNIQUE INDEX one_timer ON activities((1))
      WHERE state IN ('running','paused')""");
  }

  Future<void> _installCrew(Database db) async {
    await db.execute('''CREATE TABLE crew_messages (
      id INTEGER PRIMARY KEY AUTOINCREMENT, sender TEXT NOT NULL,
      body TEXT NOT NULL, audience TEXT NOT NULL, sent INTEGER NOT NULL,
      draft TEXT, decision TEXT)''');
    await db.execute('''CREATE TABLE crew_links (
      member TEXT NOT NULL, messageId INTEGER NOT NULL,
      PRIMARY KEY(member, messageId),
      FOREIGN KEY(messageId) REFERENCES crew_messages(id) ON DELETE CASCADE)''');
  }

  Future<void> _installScheduling(Database db) async {
    await db.execute('''CREATE TABLE routine_versions (
      series TEXT NOT NULL, effective TEXT NOT NULL, title TEXT NOT NULL,
      cadence TEXT NOT NULL, minute INTEGER NOT NULL, duration INTEGER NOT NULL,
      PRIMARY KEY(series, effective))''');
    await db.execute('''CREATE TABLE routine_results (
      day TEXT NOT NULL, series TEXT NOT NULL, title TEXT NOT NULL,
      plannedStart TEXT NOT NULL, plannedEnd TEXT NOT NULL,
      outcome TEXT NOT NULL, recordedAt TEXT NOT NULL,
      PRIMARY KEY(day, series))''');
    await db.execute('CREATE INDEX versions_by_day ON routine_versions(effective)');
    await db.execute('CREATE INDEX blocks_by_day ON blocks(date, startTime)');
    await db.execute('CREATE INDEX blocks_by_start ON blocks(startTime)');
    await db.execute('CREATE INDEX sessions_by_start ON execution_sessions(startTime)');
    await db.execute('CREATE INDEX tasks_by_block ON tasks(blockId)');
    await db.execute('CREATE INDEX journal_by_date ON journal_notes(date)');
    await db.execute('CREATE INDEX weather_by_date ON day_weather(date)');
  }

  List<String> _range(DateTime date) => [
    DateTime(date.year,date.month,date.day).toIso8601String().split('T').first,
    DateTime(date.year,date.month,date.day+1).toIso8601String().split('T').first,
  ];

  // CRUD for Journal Notes (Captain's Log)
  Future<int> insertJournalNote(JournalNote note) async {
    final db = await database;
    return await db.insert('journal_notes', note.toMap());
  }

  Future<List<JournalNote>> getJournalNotesForDate(DateTime date) async {
    final db = await database;
    final maps = await db.query(
      'journal_notes',
      where: 'date >= ? AND date < ?',
      whereArgs: _range(date),
      orderBy: 'timestamp ASC',
    );
    return List.generate(maps.length, (i) => JournalNote.fromMap(maps[i]));
  }

  Future<void> updateJournalNote(JournalNote note) async {
    final db = await database;
    await db.update('journal_notes', note.toMap(), where: 'id = ?', whereArgs: [note.id]);
  }

  Future<void> deleteJournalNote(int id) async {
    final db = await database;
    await db.delete('journal_notes', where: 'id = ?', whereArgs: [id]);
  }

  // CRUD for Blocks
  Future<int> insertBlock(Block block) async {
    final db = await database;
    final id = await db.insert('blocks', block.toMap());
    await Reminders.refresh(ask: true);
    return id;
  }

  Future<List<Block>> getBlocksForDate(DateTime date) async {
    final db = await database;
    final range = _range(date);
    final rows = await db.query('blocks',where:'date >= ? AND date < ?',
        whereArgs:range,orderBy:'startTime');
    if (rows.isEmpty) return [];
    final tasks = <int,List<Task>>{};
    final linked = await db.rawQuery('''SELECT t.* FROM tasks t JOIN blocks b
        ON b.id=t.blockId WHERE b.date >= ? AND b.date < ? ORDER BY t.id''',range);
    for (final row in linked) {
      (tasks[row['blockId'] as int] ??= []).add(Task.fromMap(row));
    }
    return [for (final row in rows)
      Block.fromMap(row).copyWith(tasks: tasks[row['id']] ?? <Task>[])];
  }

  Future<void> updateBlock(Block block) async {
    final db = await database;
    await db.update('blocks', block.toMap(), where: 'id = ?', whereArgs: [block.id]);
    await Reminders.refresh();
  }

  Future<void> deleteBlock(int id) async {
    final db = await database;
    await db.delete('blocks', where: 'id = ?', whereArgs: [id]);
    await Reminders.refresh();
  }

  // CRUD for Tasks
  Future<int> insertTask(Task task) async {
    final db = await database;
    return await db.insert('tasks', task.toMap());
  }

  Future<List<Task>> getTasksForBlock(int blockId) async {
    final db = await database;
    final maps = await db.query('tasks', where: 'blockId = ?', whereArgs: [blockId]);
    return maps.map((map) => Task.fromMap(map)).toList();
  }

  Future<void> updateTask(Task task) async {
    final db = await database;
    await db.update('tasks', task.toMap(), where: 'id = ?', whereArgs: [task.id]);
  }
  
  Future<void> deleteTask(int id) async {
    final db = await database;
    await db.delete('tasks', where: 'id = ?', whereArgs: [id]);
  }

  Future<List<Task>> getStandaloneTasks() async {
    final db = await database;
    final maps = await db.query('tasks', where: 'blockId IS NULL');
    return maps.map((map) => Task.fromMap(map)).toList();
  }

  // CRUD for Execution Sessions
  Future<int> insertExecutionSession(ExecutionSession session) async {
    final db = await database;
    return await db.insert('execution_sessions', session.toMap());
  }

  Future<List<ExecutionSession>> getExecutionSessionsForDate(DateTime date) async {
    final db = await database;
    final maps = await db.query('execution_sessions',
        where:'startTime >= ? AND startTime < ?',whereArgs:_range(date));
    return maps.map(ExecutionSession.fromMap).toList();
  }

  Future<void> updateExecutionSession(ExecutionSession session) async {
    final db = await database;
    await db.update('execution_sessions', session.toMap(), where: 'id = ?', whereArgs: [session.id]);
  }

  // CRUD for WeatherTags
  Future<int> insertWeatherTag(WeatherTag tag) async {
    final db = await database;
    return await db.insert('weather_tags', tag.toMap());
  }

  Future<List<WeatherTag>> getWeatherTags() async {
    final db = await database;
    final maps = await db.query('weather_tags');
    return maps.map((map) => WeatherTag.fromMap(map)).toList();
  }

  Future<void> updateWeatherTag(WeatherTag tag) async {
    final db = await database;
    await db.update('weather_tags', tag.toMap(), where: 'id = ?', whereArgs: [tag.id]);
  }

  Future<void> deleteWeatherTag(int id) async {
    final db = await database;
    await db.delete('weather_tags', where: 'id = ?', whereArgs: [id]);
  }

  // CRUD for DayWeather
  Future<int> insertDayWeather(DayWeather dw) async {
    final db = await database;
    return await db.insert('day_weather', dw.toMap());
  }

  Future<DayWeather?> getDayWeather(DateTime date) async {
    final db = await database;
    final dateStr = date.toIso8601String().split('T')[0];
    final maps = await db.query('day_weather', where: 'date = ?', whereArgs: [dateStr]);
    if (maps.isNotEmpty) {
      return DayWeather.fromMap(maps.first);
    }
    return null;
  }

  // CRUD for Blueprints
  Future<int> insertBlockBlueprint(BlockBlueprint blueprint) async {
    final db = await database;
    return await db.insert('block_blueprints', blueprint.toMap());
  }

  Future<List<BlockBlueprint>> getBlockBlueprints() async {
    final db = await database;
    final maps = await db.query('block_blueprints');
    return maps.map((map) => BlockBlueprint.fromMap(map)).toList();
  }

  Future<void> updateBlockBlueprint(BlockBlueprint blueprint) async {
    final db = await database;
    await db.update('block_blueprints', blueprint.toMap(), where: 'id = ?', whereArgs: [blueprint.id]);
  }

  Future<void> deleteBlockBlueprint(int id) async {
    final db = await database;
    await db.delete('block_blueprints', where: 'id = ?', whereArgs: [id]);
  }

  Future<int> insertTaskBlueprint(TaskBlueprint blueprint) async {
    final db = await database;
    return await db.insert('task_blueprints', blueprint.toMap());
  }

  Future<List<TaskBlueprint>> getTaskBlueprints() async {
    final db = await database;
    final maps = await db.query('task_blueprints');
    return maps.map((map) => TaskBlueprint.fromMap(map)).toList();
  }

  Future<void> updateTaskBlueprint(TaskBlueprint blueprint) async {
    final db = await database;
    await db.update('task_blueprints', blueprint.toMap(), where: 'id = ?', whereArgs: [blueprint.id]);
  }

  Future<void> deleteTaskBlueprint(int id) async {
    final db = await database;
    await db.delete('task_blueprints', where: 'id = ?', whereArgs: [id]);
  }

  // Month & Day Aggregations for Calendar
  Future<Set<String>> getChartedDatesInMonth(int year, int month) async {
    final db = await database;
    final range = [DateTime(year,month).toIso8601String().split('T').first,
      DateTime(year,month+1).toIso8601String().split('T').first];
    final maps = await db.query(
      'day_weather',
      columns: ['date'],
      where: 'date >= ? AND date < ?',
      whereArgs: range,
    );
    return maps.map((row) => (row['date'] as String).split('T')[0]).toSet();
  }

  Future<Map<String, int>> getBlockCountsByDateInMonth(int year, int month) async {
    final db = await database;
    final range = [DateTime(year,month).toIso8601String().split('T').first,
      DateTime(year,month+1).toIso8601String().split('T').first];
    final maps = await db.query(
      'blocks',
      columns: ['date'],
      where: 'date >= ? AND date < ?',
      whereArgs: range,
    );
    final Map<String, int> counts = {};
    for (var row in maps) {
      final dateStr = (row['date'] as String).split('T')[0];
      counts[dateStr] = (counts[dateStr] ?? 0) + 1;
    }
    return counts;
  }

  // App Settings Persistence
  Future<String?> getSetting(String key) async {
    final db = await database;
    await db.execute('CREATE TABLE IF NOT EXISTS app_settings (key TEXT PRIMARY KEY, value TEXT NOT NULL)');
    final maps = await db.query('app_settings', where: 'key = ?', whereArgs: [key]);
    if (maps.isNotEmpty) {
      return maps.first['value'] as String?;
    }
    return null;
  }

  Future<void> setSetting(String key, String value) async {
    final db = await database;
    await db.execute('CREATE TABLE IF NOT EXISTS app_settings (key TEXT PRIMARY KEY, value TEXT NOT NULL)');
    await db.insert(
      'app_settings',
      {'key': key, 'value': value},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  static const backupTables = [
    'blocks', 'tasks', 'execution_sessions', 'weather_tags', 'day_weather',
    'block_blueprints', 'task_blueprints', 'journal_notes', 'routine_versions',
    'routine_results', 'crew_messages', 'crew_links', 'app_settings', 'activities',
    ...GoalStore.tables,
  ];

  Future<Map<String, dynamic>> exportAllDataAsJson() async {
    final db = await database;
    return db.transaction<Map<String, dynamic>>((txn) async {
      await txn.execute('CREATE TABLE IF NOT EXISTS app_settings (key TEXT PRIMARY KEY, value TEXT NOT NULL)');
      final data = <String, dynamic>{};
      for (final table in backupTables) {
        data[table] = await txn.query(table, orderBy: table == 'crew_messages' ? 'id' : null);
      }
      return {
        'app': 'crows_nest',
        'version': 5,
        'exported_at': DateTime.now().toIso8601String(),
        'data': data,
      };
    });
  }

  static Map<String, dynamic> checkedBackup(Object? input) {
    const invalid = FormatException('Incomplete or incompatible Crew backup.');
    if (input is! Map<String, dynamic> || input['app'] != 'crows_nest' ||
        ![3, 4, 5].contains(input['version']) || DateTime.tryParse('${input['exported_at']}') == null) {
      throw invalid;
    }
    final raw = input['data'];
    if (raw is! Map<String, dynamic>) throw invalid;
    final data = <String, dynamic>{
      if (input['version'] == 3) 'activities': <dynamic>[],
      if (input['version'] != 5)
        for (final t in GoalStore.tables) t: <dynamic>[],
      ...raw,
    };
    if (data.length != backupTables.length) throw invalid;
    var count = 0;
    for (final table in backupTables) {
      final rows = data[table];
      if (rows is! List) throw invalid;
      for (final row in rows) {
        if (row is! Map<String, dynamic> || row.isEmpty ||
            row.values.any((v) => v != null && v is! num && v is! String)) throw invalid;
        count++;
      }
    }
    if (count == 0) throw invalid;
    for (final row in data['activities'] as List) {
      final spans = jsonDecode(row['spans'] as String);
      if (spans is! List || spans.isEmpty) throw invalid;
      for (var i = 0; i < spans.length; i++) {
        final span = spans[i];
        final open = row['state'] == 'running' && i == spans.length - 1;
        if (span is! List || span.length != (open ? 1 : 2) ||
            span.any((v) => v is! int) || span.last < span.first) throw invalid;
      }
    }
    GoalStore.validate(data);
    for (final setting in data['app_settings'] as List) {
      if (setting['key'] is! String || setting['value'] is! String) throw invalid;
      if (setting['key'] == 'crew.modes') {
        final modes = jsonDecode(setting['value'] as String);
        if (modes is! Map || modes.values.any((v) =>
            !const ['active', 'mentionsOnly', 'paused', 'removed'].contains(v))) throw invalid;
      }
    }
    return data;
  }

  // Restore a complete file atomically. Preserve primary keys and chat links.
  Future<void> restoreBackup(Map<String, dynamic> input) async {
    final data = checkedBackup(input);
    final db = await database;
    await db.transaction((txn) async {
      await txn.execute('CREATE TABLE IF NOT EXISTS app_settings (key TEXT PRIMARY KEY, value TEXT NOT NULL)');
      for (final table in backupTables.reversed) {
        await txn.delete(table);
      }
      for (final table in backupTables) {
        final schema = await txn.rawQuery('PRAGMA table_info($table)');
        final columns = schema.map((c) => c['name'] as String).toSet();
        for (final row in data[table] as List) {
          final record = row as Map<String, dynamic>;
          if (record.length != columns.length || !columns.containsAll(record.keys)) {
            throw const FormatException('Backup columns do not match this build.');
          }
          await txn.insert(table, record, conflictAlgorithm: ConflictAlgorithm.abort);
        }
      }
      if ((await txn.rawQuery('PRAGMA foreign_key_check')).isNotEmpty) {
        throw const FormatException('Broken references in backup.');
      }
    });
    await Reminders.refresh();
  }

  // Complete JSON Data Import
  Future<Map<String, int>> importAllDataFromJson(Map<String, dynamic> jsonMap, {bool replaceExisting = true}) async {
    final db = await database;
    await db.execute('CREATE TABLE IF NOT EXISTS app_settings (key TEXT PRIMARY KEY, value TEXT NOT NULL)');
    
    final Map<String, dynamic> data = jsonMap['data'] is Map<String, dynamic>
        ? jsonMap['data'] as Map<String, dynamic>
        : jsonMap;

    if (!backupTables.any((table) => data[table] is List && (data[table] as List).isNotEmpty)) {
      throw const FormatException('No backup records found.');
    }
    if (GoalStore.tables.any(data.containsKey)) {
      GoalStore.validate(data);
      if (!replaceExisting && (data['crew_goals'] as List).isNotEmpty) {
        throw const FormatException('Use a full restore to preserve goal links.');
      }
    }
    final summary = <String, int>{
      'blocks': 0,
      'tasks': 0,
      'execution_sessions': 0,
      'weather_tags': 0,
      'day_weather': 0,
      'block_blueprints': 0,
      'task_blueprints': 0,
      'journal_notes': 0,
      'routine_versions': 0,
      'routine_results': 0,
      'crew_messages': 0,
      'crew_links': 0,
      'activities': 0,
      'app_settings': 0,
    };

    await db.transaction((txn) async {
      if (replaceExisting) {
        if (data['crew_goals'] is List) {
          for (final t in GoalStore.tables.reversed) { await txn.delete(t); }
        }
        if (data['activities'] is List) await txn.delete('activities');
        if (data['blocks'] is List) await txn.delete('blocks');
        if (data['tasks'] is List) await txn.delete('tasks');
        if (data['execution_sessions'] is List) await txn.delete('execution_sessions');
        if (data['weather_tags'] is List) await txn.delete('weather_tags');
        if (data['day_weather'] is List) await txn.delete('day_weather');
        if (data['block_blueprints'] is List) await txn.delete('block_blueprints');
        if (data['task_blueprints'] is List) await txn.delete('task_blueprints');
        if (data['routine_versions'] is List) await txn.delete('routine_versions');
        if (data['routine_results'] is List) await txn.delete('routine_results');
        if (data['crew_messages'] is List && data['crew_links'] is List) {
          await txn.delete('crew_links');
          await txn.delete('crew_messages');
        }
        if (data['journal_notes'] is List) await txn.delete('journal_notes');
      }

      Future<int> insertRows(String table, dynamic rows) async {
        if (rows is! List) return 0;
        int count = 0;
        for (var row in rows) {
          if (row is Map) {
            final Map<String, dynamic> cleanMap = Map<String, dynamic>.from(row);
            await txn.insert(
              table,
              cleanMap,
              conflictAlgorithm: table == 'activities' ? ConflictAlgorithm.abort : ConflictAlgorithm.replace,
            );
            count++;
          }
        }
        return count;
      }

      summary['blocks'] = await insertRows('blocks', data['blocks']);
      summary['tasks'] = await insertRows('tasks', data['tasks']);
      summary['execution_sessions'] = await insertRows('execution_sessions', data['execution_sessions']);
      summary['weather_tags'] = await insertRows('weather_tags', data['weather_tags']);
      summary['day_weather'] = await insertRows('day_weather', data['day_weather']);
      summary['block_blueprints'] = await insertRows('block_blueprints', data['block_blueprints']);
      summary['task_blueprints'] = await insertRows('task_blueprints', data['task_blueprints']);
      summary['journal_notes'] = await insertRows('journal_notes', data['journal_notes']);
      summary['routine_versions'] = await insertRows('routine_versions', data['routine_versions']);
      summary['routine_results'] = await insertRows('routine_results', data['routine_results']);
      // Remap imported IDs when merging so links cannot attach to older chats.
      final messages = data['crew_messages'];
      final links = data['crew_links'];
      if (messages is List && links is List) {
        final ids = <int, int>{};
        for (final message in messages) {
          final row = Map<String, dynamic>.from(message as Map);
          final old = row.remove('id') as int;
          ids[old] = await txn.insert('crew_messages', row);
        }
        summary['crew_messages'] = ids.length;
        for (final link in links) {
          await txn.insert('crew_links', {
            'member': link['member'], 'messageId': ids[link['messageId']]!,
          });
        }
        summary['crew_links'] = links.length;
      }
      summary['activities'] = await insertRows('activities', data['activities']);
      for (final t in GoalStore.tables) { summary[t] = await insertRows(t, data[t]); }
      summary['app_settings'] = await insertRows('app_settings', data['app_settings']);
    });

    await Reminders.refresh();
    return summary;
  }
}
