/// Validates the complete backup envelope before a restore may modify data.
class BackupData {
  static const tables = [
    'blocks',
    'tasks',
    'execution_sessions',
    'weather_tags',
    'day_weather',
    'block_blueprints',
    'task_blueprints',
    'journal_notes',
    'app_settings',
  ];

  static Map<String, List<Map<String, dynamic>>> parse(
    Map<String, dynamic> input,
  ) {
    if (input['app'] != 'crows_nest' || input['version'] != 1) {
      throw const FormatException('Expected a Crow’s Nest version 1 backup.');
    }
    final data = input['data'];
    if (data is! Map || data.keys.any((key) => !tables.contains(key))) {
      throw const FormatException('Invalid backup data.');
    }
    final result = <String, List<Map<String, dynamic>>>{};
    for (final table in tables) {
      final rows = data[table];
      if (rows is! List) {
        throw FormatException('Backup is missing the $table list.');
      }
      final ids = <Object>{};
      result[table] = rows.map((row) {
        if (row is! Map || row.keys.any((key) => key is! String)) {
          throw FormatException('Invalid row in $table.');
        }
        final key = table == 'app_settings' ? 'key' : 'id';
        final id = row[key];
        if ((key == 'id'
                ? id is! int || id <= 0
                : id is! String || id.isEmpty) ||
            !ids.add(id as Object)) {
          throw FormatException('Invalid or duplicate $key in $table.');
        }
        return Map<String, dynamic>.from(row);
      }).toList();
    }
    return result;
  }
}
