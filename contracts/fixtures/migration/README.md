# Migration fixtures

Data written by the native apps, for the Flutter app's in-place update (docs/flutter-rewrite.md section 8). Demo data
only: the native debug seeds and settings changed by hand, with local paths replaced by `file:///native-container/`.

- `ios/`: a native iOS install as the Flutter app finds it after the update.
  - `tachiyomi.sqlite`: Application Support's database (journal mode DELETE; the app turns WAL back on).
  - `defaults.json`: the app's `UserDefaults` as the Runner channel `app.yorin/legacy_state` reports them
    (`Date` as `{"$date": seconds since 1970}`, `Data` as `{"$data_base64": …}`).
  - `keychain.json`: the service-less Keychain items (the reading-lock PIN of the habits seed).
  - `Downloads/`: chapter downloads in `DownloadPaths`' layout (a folder of pages and a `.cbz`).
  - `expected.json`: what the Flutter app must see. Checked by
    `apps/flutter/test/data/importer/ios_migration_fixture_test.dart`.
  - `build96/tachiyomi.sqlite`: the native database of build 96 (29 Dec) with pinned titles, Anime and Movies & TV
    with category sections, and a novel; same test file.
- `android/`: a native Android install (`files/`, `databases/`, `shared_prefs/`), filled by the update test's seeder.
  Recorded with `apps/flutter/tool/update_test/android/run.py --record`; passwords and tokens were encrypted by a
  throwaway emulator's Keystore and cannot be read back.
  - `expected.json`: what the Flutter app must see (the update test's own list). Checked by
    `apps/flutter/test/data/importer/android_migration_fixture_test.dart`.
