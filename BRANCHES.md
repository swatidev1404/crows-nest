# Crow's Nest versions

The `personal`, `lab`, and `kids` branches start from the same preserved local
source, including the backup and database fixes. They can evolve independently.
All three Android product flavors remain available in each branch.

| Branch | Android app | Build command |
| --- | --- | --- |
| `personal` | Crows Nest | `flutter build apk --flavor personal --dart-define=FLAVOR=personal` |
| `lab` | Crows Nest Lab | `flutter build apk --flavor lab --dart-define=FLAVOR=lab` |
| `kids` | Crows Nest Kids | `flutter build apk --flavor kids --dart-define=FLAVOR=kids` |

Use `flutter run` in place of `flutter build apk` to run on a device. Both the
flavor and Dart define are needed: the flavor chooses the Android application
ID, and the Dart define selects any version-specific Dart behavior.

## Backup fixes

- Restore requires the complete Crow's Nest version 1 backup envelope.
- Invalid tables, rows, field types, duplicate IDs, and missing parent records
  are rejected before replacing records.
- Merge skips identical records and aborts atomically on conflicting IDs. It
  does not silently overwrite existing data or attach children to another parent.
- Replace also restores settings, removing settings absent from the backup.
- The legacy version 1 schema rebuild stops after creating the current schema,
  avoiding duplicate later migrations. Its existing reset behavior is unchanged.

## Verification

Run `flutter pub get`, then `flutter test`. Nine database regression tests are in
`test/database_service_test.dart`.

At branch creation, local test execution was blocked by Windows denying Flutter
child-process creation (`Access is denied` when running `ver`). The tests are
included but have not been verified as passing. No release APK was built.
