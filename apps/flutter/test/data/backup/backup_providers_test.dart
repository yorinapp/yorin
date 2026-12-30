// The codec provider: the platform picks the app id written into ShioriExtras.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/backup/backup.dart';
import 'package:yorin/data/backup/backup_providers.dart';

void main() {
  String appIdOn(String os) {
    final container = ProviderContainer(
      overrides: [backupOperatingSystemProvider.overrideWithValue(os)],
    );
    addTearDown(container.dispose);
    return container.read(backupCodecProvider).appId;
  }

  test('iOS writes shiori-ios, Android shiori-android', () {
    expect(appIdOn('ios'), ShioriExtras.iosAppId);
    expect(appIdOn('android'), ShioriExtras.androidAppId);
  });

  test('a platform without an app id fails instead of writing a new one', () {
    final container = ProviderContainer(
      overrides: [backupOperatingSystemProvider.overrideWithValue('linux')],
    );
    addTearDown(container.dispose);
    expect(() => container.read(backupCodecProvider), throwsA(anything));
  });

  test('extras made by the provided codec carry its app id', () {
    final container = ProviderContainer(
      overrides: [backupOperatingSystemProvider.overrideWithValue('ios')],
    );
    addTearDown(container.dispose);
    final codec = container.read(backupCodecProvider);
    final file = codec.encode(
      Backup(
        extras: codec.extras(
          mangaRepos: [BackupMangaSourceRepo(url: 'u', kind: 'aidoku')],
        ),
      ),
    );
    expect(codec.decode(file).extras!.appId, 'shiori-ios');
  });
}
