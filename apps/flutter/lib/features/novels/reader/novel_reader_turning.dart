/// Page turning and the status bar as the settings sheet shows them: the tap presets as the nine cells they act as,
/// the cell cycle of the 3 x 3 editor and the sample text of each status item (iOS `NovelReaderTurning`; port of the
/// desktop's `turning.ts`).
library;

import 'novel_reader_settings.dart';
import '../../../l10n/l10n.dart';

abstract final class NovelReaderTurning {
  static const _column = ['prev', 'menu', 'next'];

  /// What each tap preset does in the nine cells (row by row); `grid` is the custom mapping.
  static List<String> presetCells({required String zones, required String grid}) {
    const columns = [..._column, ..._column, ..._column];
    switch (zones) {
      case 'edges' || 'sides':
        return columns;
      case 'bottom':
        return const ['prev', 'menu', 'prev', 'next', 'next', 'next', 'next', 'next', 'next'];
      case 'off':
        return List.filled(9, 'menu');
      default:
        final cells = grid.split(',');
        return cells.length == 9 ? cells : columns;
    }
  }

  /// The grid after a tap on [cell]: its action becomes the next one in the list.
  static String cycle(List<String> cells, {required int cell}) {
    final out = [...cells];
    const actions = NovelReaderSettings.tapActions;
    final at = actions.indexOf(out[cell]);
    out[cell] = actions[((at < 0 ? actions.length - 1 : at) + 1) % actions.length];
    return out.join(',');
  }

  /// The sample text a status item shows in the settings preview (empty for `none`).
  static String sample(String item, {L10n? l10n}) {
    final t = l10n ?? currentL10n();
    return switch (item) {
      'chapterTitle' => t.novelsSettingsSampleChapter,
      'bookTitle' => t.novelsSettingsPreviewBook,
      'timeLeftChapter' => t.novelsSettingsSampleTimeLeftChapter,
      'timeLeftBook' => t.novelsSettingsSampleTimeLeftBook,
      _ => _samples[item] ?? '',
    };
  }

  static const _samples = {
    'pageChapter': '4 / 12',
    'pageBook': '142 / 356',
    'percentBook': '40%',
    'percentChapter': '33%',
    'clock': '9:41 AM',
    'battery': '82%',
  };
}
