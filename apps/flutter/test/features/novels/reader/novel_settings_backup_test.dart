import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/backup/models/extras.dart';
import 'package:yorin/features/novels/reader/novel_reader_settings.dart';
import 'package:yorin/features/novels/reader/novel_settings_backup.dart';

void main() {
  test('the novel reader look goes out as novels.* keys and comes back', () {
    final look = NovelReaderSettings().applying({'fontSize': 22, 'lineSpacing': 1.8, 'align': 'justify', 'marginH': 56});
    final profiles = [NovelReaderProfile(name: 'Night', settings: NovelReaderSettings().applying({'fontSize': 20}))];
    final settings = NovelSettingsBackup.settings(look, profiles: profiles);
    BackupSetting key(String name) => settings.firstWhere((s) => s.key == name);

    expect(settings.every((s) => s.key.startsWith('novels.')), isTrue);
    expect(key('novels.fontSize').value, const IntSetting(22));
    expect(key('novels.lineSpacing').value, const DoubleSetting(1.8));
    expect(key('novels.justify').value, const BoolSetting(true));
    expect(key('novels.margin').value, const StringSetting('l'));

    final restored = NovelSettingsBackup.apply([
      ...settings,
      BackupSetting(key: 'reader.other', value: const BoolSetting(true)),
    ], NovelReaderSettings());
    expect(restored, isNotNull);
    expect(restored!.settings.toJson()['fontSize'], 22);
    expect(restored.settings.toJson()['align'], 'justify');
    expect(restored.profiles?.single.name, 'Night');
  });

  test('a backup without novels.* keys leaves the reader alone', () {
    expect(NovelSettingsBackup.apply([BackupSetting(key: 'theme', value: const StringSetting('x'))], NovelReaderSettings()), isNull);
  });

  test('an out-of-range value keeps the current one', () {
    final restored = NovelSettingsBackup.apply([
      BackupSetting(key: 'novels.align', value: const StringSetting('sideways')),
    ], NovelReaderSettings().applying({'align': 'justify'}));
    expect(restored!.settings.toJson()['align'], 'justify');
  });
}
