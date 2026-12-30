/// The global novel reader look as `novels.*` keys of a backup's settings (`ShioriExtras` field 5), ported from iOS
/// `NovelSettingsBackup` (MangaData): every stored key of the reader's settings under its own name, plus
/// `novels.profiles` and the old `novels.justify` and `novels.margin` for older builds (docs/media-backup-format.md).
/// A value that is out of range or unknown is skipped on restore, so the setting keeps its value.
library;

import '../../../data/backup/models/extras.dart';
import 'novel_reader_settings.dart';

abstract final class NovelSettingsBackup {
  static const prefix = 'novels.';
  static const profilesKey = 'novels.profiles';

  static const _integerKeys = {
    'fontSize', 'fontWeight', 'marginH', 'marginV', 'maxWidth', 'dim', 'autoScroll', 'autoPageSeconds', //
  };

  /// The `novels.*` settings for [values] and [profiles].
  static List<BackupSetting> settings(NovelReaderSettings values, {List<NovelReaderProfile> profiles = const []}) {
    final json = values.toJson();
    final out = <BackupSetting>[
      for (final MapEntry(:key, :value) in json.entries)
        BackupSetting(
          key: '$prefix$key',
          value: switch (value) {
            final bool flag => BoolSetting(flag),
            final num number when number == number.roundToDouble() && _integerKeys.contains(key) =>
              IntSetting(number.toInt()),
            final num number => DoubleSetting(number.toDouble()),
            final String text => StringSetting(text),
            _ => const StringSetting(''),
          },
        ),
    ];
    // Old keys, kept for older builds; the new ones win on read.
    out.add(BackupSetting(key: '${prefix}justify', value: BoolSetting(json['align'] == 'justify')));
    final marginH = (json['marginH'] as num?)?.toDouble() ?? 32;
    final nearest = NovelReaderSettings.margins.entries.reduce(
      (a, b) => (a.value - marginH).abs() <= (b.value - marginH).abs() ? a : b,
    );
    out.add(BackupSetting(key: '${prefix}margin', value: StringSetting(nearest.key)));
    out.add(BackupSetting(key: profilesKey, value: StringSetting(NovelReaderProfile.encodeAll(profiles))));
    return out;
  }

  /// [base] with the `novels.*` keys of [settings] applied, and the profiles when the backup has them; null when
  /// there are no such keys.
  static ({NovelReaderSettings settings, List<NovelReaderProfile>? profiles})? apply(
    List<BackupSetting> settings,
    NovelReaderSettings base,
  ) {
    final own = [for (final s in settings) if (s.key.startsWith(prefix)) s];
    if (own.isEmpty) return null;
    final input = <String, Object?>{};
    List<NovelReaderProfile>? profiles;
    for (final setting in own) {
      final key = setting.key.substring(prefix.length);
      final value = setting.value;
      if (key == 'profiles') {
        if (value is StringSetting) profiles = NovelReaderProfile.parse(value.value);
        continue;
      }
      input[key] = switch (value) {
        BoolSetting(:final value) => value,
        IntSetting(:final value) => value,
        DoubleSetting(:final value) => value,
        StringSetting(:final value) => value,
        StringListSetting() => null,
      };
    }
    return (settings: base.applying(input), profiles: profiles);
  }
}
