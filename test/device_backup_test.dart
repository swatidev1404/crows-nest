import 'package:flutter_test/flutter_test.dart';
import 'package:crows_nest/services/database_service.dart';

void main() {
  Map<String, dynamic> fixture() => {
    'app': 'crows_nest',
    'version': 3,
    'exported_at': '2026-12-24T09:10:00',
    'data': <String, dynamic>{
      for (final table in DatabaseService.backupTables) table: [],
      'app_settings': [
        {'key': 'app_theme', 'value': 'nordicLight'},
        {'key': 'crew.modes', 'value': '{"coach":"paused"}'},
      ],
    },
  };

  test('a settings-only user can restore a full backup', () {
    final data = DatabaseService.checkedBackup(fixture());
    expect(data['app_settings'], hasLength(2));
  });

  test('reject wrong app, unsupported versions, partial and corrupt files', () {
    final missing = fixture();
    missing['data'].remove('app_settings');
    final corrupt = fixture();
    corrupt['data']['app_settings'][1]['value'] = '{"coach":"invalid"}';
    for (final input in [
      {}, missing, corrupt,
      {...fixture(), 'app': 'other'},
      {...fixture(), 'version': 99},
    ]) {
      expect(() => DatabaseService.checkedBackup(input), throwsFormatException);
    }
  });
}
