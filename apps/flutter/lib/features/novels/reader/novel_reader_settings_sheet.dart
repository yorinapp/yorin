/// The settings sheet (`Aa`; iOS `NovelReaderSettingsSheet`): a live preview on top, then Text, Page, Turning, Status,
/// Colours, Content, Reading and Profiles, each with sliders that show their value, steppers for sizes and "Reset this
/// section".
library;

import 'dart:io' show Platform;

import 'package:cupertino_ui/cupertino_ui.dart';

import '../../../design/theme.dart';
import '../../../design/tokens.dart';
import '../../../design/widgets/grouped_section.dart';
import '../../../design/widgets/ios_type.dart';
import '../../../design/widgets/detent_sheet.dart';
import '../../sources/sheet_frame.dart' show SwitchRow;
import '../../../design/widgets/yorin_nav_bar.dart';
import '../library/novel_components.dart';
import 'novel_reader_host.dart' show NovelCustomFont;
import 'novel_reader_model.dart';
import 'novel_reader_settings.dart';
import 'novel_reader_turning.dart';
import 'novel_speaker.dart';
import '../../../design/widgets/bottom_inset.dart';
import '../../../design/widgets/yorin_menu.dart';
import '../../../design/widgets/yorin_alert.dart';
import '../../../l10n/l10n.dart';

enum NovelSettingsSection {
  text({'font', 'fontSize', 'fontWeight', 'lineSpacing', 'paragraphSpacing', 'paragraphIndent', 'letterSpacing', 'wordSpacing', 'align', 'hyphenate', 'smartQuotes'}),
  page({'marginH', 'marginV', 'maxWidth', 'columns', 'mode'}),
  turning({'pageTurn', 'pageTurnSpeed', 'tapZones', 'tapGrid', 'invertTaps'}),
  status({'showHeader', 'showFooter', 'headerLeft', 'headerCentre', 'headerRight', 'footerLeft', 'footerCentre', 'footerRight'}),
  colours({'theme', 'customBg', 'customFg', 'customLink', 'dim', 'followSystem', 'dayTheme', 'nightTheme'}),
  content({'images', 'publisherStyles', 'chapterTitle', 'dropCap'}),
  reading({'status', 'clock', 'battery', 'header', 'keepAwake', 'autoScroll', 'autoPageSeconds', 'ttsRate', 'ttsVoice'}),
  profiles({});

  const NovelSettingsSection(this.keys);
  final Set<String> keys;

  String title(L10n l10n) => switch (this) {
        text => l10n.novelsSettingsSectionText,
        page => l10n.novelsSettingsSectionPage,
        turning => l10n.novelsSettingsSectionTurning,
        status => l10n.novelsSettingsSectionStatus,
        colours => l10n.novelsSettingsSectionColours,
        content => l10n.novelsSettingsSectionContent,
        reading => l10n.novelsSettingsSectionReading,
        profiles => l10n.novelsSettingsSectionProfiles,
      };
}

/// iOS `.presentationDetents([.medium, .large])`: the sheet opens at half height over the page, with the preview and
/// the section picker in view, and drags up to full height. Its settings list scrolls on the sheet's primary
/// controller, so a drag at its top moves the sheet.
Future<void> showNovelReaderSettings(BuildContext context, NovelReaderModel model, {required bool systemDark}) =>
    showDetentSheet<void>(
      context,
      builder: (sheet) {
        final palette = sheet.palette;
        return CupertinoPageScaffold(
          backgroundColor: palette.background,
          navigationBar: YorinNavigationBar(
            automaticallyImplyLeading: false,
            backgroundColor: palette.background,
            middle: Text(sheet.l10n.novelsSettingsTitle),
            trailing: CupertinoButton(
              padding: EdgeInsets.zero,
              minimumSize: const Size(44, 44),
              onPressed: () => Navigator.of(sheet).pop(),
              child: Text(sheet.l10n.commonDone, style: IosType.body.semibold.copyWith(color: palette.primary)),
            ),
          ),
          child: SafeArea(
            bottom: false,
            child: ListenableBuilder(listenable: model, builder: (context, _) => _SettingsBody(model: model, systemDark: systemDark)),
          ),
        );
      },
    );

class _SettingsBody extends StatefulWidget {
  const _SettingsBody({required this.model, required this.systemDark});
  final NovelReaderModel model;
  final bool systemDark;

  @override
  State<_SettingsBody> createState() => _SettingsBodyState();
}

class _SettingsBodyState extends State<_SettingsBody> {
  NovelSettingsSection _section = NovelSettingsSection.text;
  List<NovelVoice> _voices = const [];

  NovelReaderModel get model => widget.model;
  NovelReaderSettings get s => model.settings;

  @override
  void initState() {
    super.initState();
    model.speaker.voices().then((v) {
      if (mounted) setState(() => _voices = v);
    });
  }

  void _put(String key, Object value) {
    model.settings = model.settings.set(key, value);
    model.settingsChanged();
  }

  void _apply(NovelReaderSettings next) {
    model.settings = next;
    model.settingsChanged();
  }

  // MARK: Rows

  Widget _label(String title, String value) => Row(
        children: [
          Expanded(child: Text(title, style: IosType.body.copyWith(color: context.palette.onSurface))),
          Text(value, style: IosType.body.tabular.copyWith(color: context.novelsMuted)),
        ],
      );

  Widget _slider(String title, double value, double min, double max, double step, String Function(double) format, void Function(double) onChanged) =>
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: Spacing.xs),
        child: Column(
          children: [
            _label(title, format(value)),
            CupertinoSlider(
              value: value.clamp(min, max),
              min: min,
              max: max,
              divisions: ((max - min) / step).round(),
              activeColor: context.novelsAccent,
              onChanged: (v) => onChanged(v),
            ),
          ],
        ),
      );

  Widget _stepper(String title, int value, int min, int max, int step, String unit, void Function(int) onChanged) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
        child: SizedBox(
          height: 44,
          child: Row(
            children: [
              Expanded(child: _label(title, '$value$unit')),
              const SizedBox(width: 8),
              CupertinoButton(
                padding: EdgeInsets.zero,
                minimumSize: const Size(36, 36),
                onPressed: value > min ? () => onChanged((value - step).clamp(min, max)) : null,
                child: const Icon(CupertinoIcons.minus_circle, size: 24),
              ),
              CupertinoButton(
                padding: EdgeInsets.zero,
                minimumSize: const Size(36, 36),
                onPressed: value < max ? () => onChanged((value + step).clamp(min, max)) : null,
                child: const Icon(CupertinoIcons.plus_circle, size: 24),
              ),
            ],
          ),
        ),
      );

  /// The segmented pickers carry their iOS `Picker` title for VoiceOver ("Smart quotes", "Drop cap", "Images").
  Map<String, String> _segmentLabels(L10n l10n) => {
        'align': l10n.novelsSettingsAlignment,
        'smartQuotes': l10n.novelsSettingsSmartQuotes,
        'mode': l10n.novelsSettingsMode,
        'columns': l10n.novelsSettingsColumns,
        'pageTurnSpeed': l10n.novelsSettingsSpeed,
        'images': l10n.novelsSettingsImages,
        'dropCap': l10n.novelsSettingsDropCap,
      };

  Widget _segmented(String key, Map<String, String> options, {bool enabled = true}) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: Spacing.s),
        child: SizedBox(
          width: double.infinity,
          child: Semantics(
            label: _segmentLabels(context.l10n)[key],
            value: options[s.str(key)],
            child: CupertinoSlidingSegmentedControl<String>(
            groupValue: s.str(key),
            children: {for (final e in options.entries) e.key: Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Text(e.value))},
            onValueChanged: (v) {
              if (enabled && v != null) _put(key, v);
            },
          ),
          ),
        ),
      );

  Widget _picker(String title, String key, Map<String, String> options) => PressableRow(
        onTap: () async {
          final choice = await showYorinPicker<String>(
            context,
            options: options.keys.toList(),
            titleOf: (k) => options[k]!,
            current: s.str(key),
            alignEnd: true,
          );
          if (choice != null) _put(key, choice);
        },
        child: Row(
          children: [
            Expanded(child: Text(title, style: IosType.body.copyWith(color: context.palette.onSurface))),
            Flexible(
              child: Text(options[s.str(key)] ?? s.str(key), maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.body.copyWith(color: context.novelsMuted)),
            ),
            const SizedBox(width: 6),
            Icon(CupertinoIcons.chevron_up_chevron_down, size: 14, color: context.novelsMuted),
          ],
        ),
      );

  Widget _switch(String title, String key, {bool? value, void Function(bool)? onChanged}) =>
      SwitchRow(title: title, value: value ?? s.flag(key), onChanged: onChanged ?? (v) => _put(key, v));

  Widget _footer(String text) => Padding(
        padding: const EdgeInsets.fromLTRB(Spacing.xl, 0, Spacing.xl, Spacing.l),
        child: Text(text, style: IosType.footnote.copyWith(color: context.novelsMuted)),
      );

  Widget _button(String title, VoidCallback? onTap, {bool destructive = false}) => PressableRow(
        onTap: onTap,
        child: Text(
          title,
          style: IosType.body.copyWith(color: destructive ? context.novelsError : context.novelsAccentText),
        ),
      );

  // MARK: Build

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(Spacing.l, Spacing.s, Spacing.l, 0),
          child: _Preview(settings: s, systemDark: widget.systemDark, isBook: model.isBook),
        ),
        SizedBox(
          height: 56,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: Spacing.s),
            children: [
              for (final item in NovelSettingsSection.values)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: GestureDetector(
                    onTap: () => setState(() => _section = item),
                    child: Container(
                      alignment: Alignment.center,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      decoration: BoxDecoration(
                        color: _section == item ? context.novelsAccent : palette.onSurface.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(100),
                      ),
                      child: Text(
                        item.title(context.l10n),
                        style: IosType.subheadline.semibold.copyWith(color: _section == item ? context.novelsOnAccent : palette.onSurface),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.only(top: Spacing.s, bottom: Spacing.xxl).plusBottomInset(context),
            children: [
              ...switch (_section) {
                NovelSettingsSection.text => _text(),
                NovelSettingsSection.page => _page(),
                NovelSettingsSection.turning => _turning(),
                NovelSettingsSection.status => _status(),
                NovelSettingsSection.colours => _colours(),
                NovelSettingsSection.content => _content(),
                NovelSettingsSection.reading => _reading(),
                NovelSettingsSection.profiles => _profiles(),
              },
              if (_section != NovelSettingsSection.profiles)
                GroupedSection(children: [_button(context.l10n.novelsSettingsResetSection, _reset, destructive: true)]),
            ],
          ),
        ),
      ],
    );
  }

  void _reset() => _apply(s.applying({
        for (final e in NovelReaderSettings.defaults.entries)
          if (_section.keys.contains(e.key)) e.key: e.value,
      }));

  Future<void> _fontError(Object error) => showCupertinoDialog<void>(
        context: context,
        builder: (c) => YorinAlertDialog(
          title: Text(c.l10n.novelsSettingsFontImportFailed),
          content: Text(error is FormatException ? error.message : '$error'),
          actions: [CupertinoDialogAction(isDefaultAction: true, onPressed: () => Navigator.pop(c), child: Text(c.l10n.commonOk))],
        ),
      );

  // MARK: Sections

  List<Widget> _text() {
    final custom = model.customFont;
    final host = model.deps.host;
    final l10n = context.l10n;
    return [
      GroupedSection(header: l10n.novelsSettingsFontHeader, children: [
        _picker(l10n.novelsSettingsFontHeader, 'font', {
          'newsreader': 'Newsreader',
          'atkinson': 'Atkinson Hyperlegible',
          'system-serif': l10n.novelsSettingsFontSystemSerif,
          'system-sans': l10n.novelsSettingsFontSystemSans,
          if (custom != null) 'custom': custom.family,
        }),
        if (host.canImportFont)
          _button(l10n.novelsSettingsImportFont, () async {
            final NovelCustomFont? font;
            try {
              font = await host.importFont(context);
            } catch (e) {
              // iOS: the "Couldn't import the font" alert with the error's description.
              if (mounted) await _fontError(e);
              return;
            }
            if (font != null) await model.customFontChanged(font);
          }),
        if (custom != null)
          _button(l10n.novelsSettingsRemoveFont(custom.family), () async {
            await host.removeFont();
            await model.customFontChanged(null);
          }, destructive: true),
      ]),
      GroupedSection(children: [
        _stepper(l10n.novelsSettingsSize, s.fontSize, 12, 40, 1, ' px', (v) => _put('fontSize', v)),
        _stepper(l10n.novelsSettingsWeight, s.whole('fontWeight'), 300, 700, 100, '', (v) => _put('fontWeight', v)),
        _slider(l10n.novelsSettingsLineSpacing, s.lineSpacing, 1, 2.5, 0.05, (v) => v.toStringAsFixed(2), (v) => _put('lineSpacing', v)),
        _slider(l10n.novelsSettingsParagraphSpacing, s.number('paragraphSpacing'), 0, 2, 0.1, (v) => '${v.toStringAsFixed(1)} em', (v) => _put('paragraphSpacing', v)),
        _slider(l10n.novelsSettingsParagraphIndent, s.number('paragraphIndent'), 0, 3, 0.1, (v) => '${v.toStringAsFixed(1)} em', (v) => _put('paragraphIndent', v)),
        _slider(l10n.novelsSettingsLetterSpacing, s.number('letterSpacing'), -0.05, 0.2, 0.01, (v) => '${v.toStringAsFixed(2)} em', (v) => _put('letterSpacing', v)),
        _slider(l10n.novelsSettingsWordSpacing, s.number('wordSpacing'), 0, 0.5, 0.01, (v) => '${v.toStringAsFixed(2)} em', (v) => _put('wordSpacing', v)),
      ]),
      GroupedSection(children: [
        _segmented('align', {'auto': l10n.novelsSettingsAuto, 'start': l10n.novelsSettingsAlignLeft, 'justify': l10n.novelsSettingsAlignJustified}),
        _switch(l10n.novelsSettingsHyphenate, 'hyphenate'),
        _segmented('smartQuotes', {'auto': l10n.novelsSettingsAuto, 'on': l10n.novelsSettingsOn, 'off': l10n.commonOff}),
      ]),
    ];
  }

  List<Widget> _page() {
    final l10n = context.l10n;
    return [
        GroupedSection(header: l10n.novelsSettingsMarginsHeader, children: [
          _slider(l10n.novelsSettingsSideMargins, s.whole('marginH').toDouble(), 0, 160, 4, (v) => '${v.round()} px', (v) => _put('marginH', v.round())),
          _slider(l10n.novelsSettingsTopBottomMargins, s.whole('marginV').toDouble(), 0, 120, 4, (v) => '${v.round()} px', (v) => _put('marginV', v.round())),
          _switch(l10n.novelsSettingsLimitLineLength, 'maxWidth', value: s.whole('maxWidth') > 0, onChanged: (v) => _put('maxWidth', v ? 70 : 0)),
          if (s.whole('maxWidth') > 0)
            _slider(l10n.novelsSettingsLineLength, s.whole('maxWidth').toDouble(), 40, 120, 5, (v) => l10n.novelsSettingsCharacters(v.round()), (v) => _put('maxWidth', v.round())),
        ]),
        GroupedSection(children: [
          _segmented('mode', {'paged': l10n.novelsSettingsPaged, 'scroll': l10n.novelsSettingsScroll}),
          _segmented('columns', {'1': '1', '2': '2', 'auto': l10n.novelsSettingsAuto}, enabled: s.mode != 'scroll'),
        ]),
        _footer(l10n.novelsSettingsColumnsFooter),
      ];
  }

  Map<String, String> _tapNames(L10n l10n) => {
        'prev': l10n.novelsSettingsTapBack,
        'next': l10n.novelsSettingsTapNext,
        'menu': l10n.novelsSettingsTapMenu,
        'bookmark': l10n.novelsSettingsTapBookmark,
        'none': l10n.novelsSettingsNothing,
      };

  List<Widget> _turning() {
    final cells = NovelReaderTurning.presetCells(zones: s.tapZones, grid: s.tapGrid);
    final l10n = context.l10n;
    final tapNames = _tapNames(l10n);
    return [
      GroupedSection(children: [
        _picker(l10n.novelsSettingsPageTurn, 'pageTurn', {
          'none': l10n.novelsSettingsTurnNone,
          'slide': l10n.novelsSettingsTurnSlide,
          'cover': l10n.novelsSettingsTurnCover,
          'fade': l10n.novelsSettingsTurnFade,
          'curl': l10n.novelsSettingsTurnCurl,
          'scroll': l10n.novelsSettingsScroll,
        }),
        _segmented('pageTurnSpeed', {'fast': l10n.novelsSettingsSpeedFast, 'normal': l10n.novelsSettingsSpeedNormal, 'slow': l10n.novelsSettingsSpeedSlow}),
      ]),
      _footer(l10n.novelsSettingsTurningFooter),
      GroupedSection(header: l10n.novelsSettingsTapsHeader, children: [
        _picker(l10n.novelsSettingsTapZones, 'tapZones', {
          'edges': l10n.novelsSettingsZonesEdges,
          'sides': l10n.novelsSettingsZonesSides,
          'bottom': l10n.novelsSettingsZonesBottom,
          'grid': l10n.novelsSettingsZonesGrid,
          'off': l10n.commonOff,
        }),
        Padding(
          padding: const EdgeInsets.all(Spacing.m),
          child: GridView.count(
            crossAxisCount: 3,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 6,
            crossAxisSpacing: 6,
            childAspectRatio: 2.2,
            children: [
              for (var i = 0; i < 9; i++)
                Semantics(
                  button: true,
                  label: l10n.novelsSettingsTapCell(i ~/ 3 + 1, i % 3 + 1, tapNames[cells[i]] ?? 'null'),
                  child: GestureDetector(
                    onTap: () => _apply(s.applying({'tapGrid': NovelReaderTurning.cycle(cells, cell: i), 'tapZones': 'grid'})),
                    child: Container(
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: cells[i] == 'menu' ? context.novelsAccent.withValues(alpha: 0.3) : context.palette.onSurface.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(tapNames[cells[i]] ?? '', maxLines: 1, style: IosType.footnote.semibold.copyWith(color: context.palette.onSurface)),
                    ),
                  ),
                ),
            ],
          ),
        ),
        _switch(l10n.novelsSettingsSwapTaps, 'invertTaps'),
        // Android's reader turns pages with the volume keys; iPhone has no such keys to read.
        if (Platform.isAndroid) _switch(l10n.novelsSettingsVolumeKeys, 'volumeKeys'),
      ]),
      _footer(l10n.novelsSettingsTapGridFooter),
    ];
  }

  Map<String, String> _statusTitles(L10n l10n) => {
        'none': l10n.novelsSettingsNothing,
        'chapterTitle': l10n.novelsSettingsChapterTitle,
        'bookTitle': l10n.novelsSettingsBookTitle,
        'pageChapter': l10n.novelsSettingsPageInChapter,
        'pageBook': l10n.novelsSettingsPageInBook,
        'percentBook': l10n.novelsSettingsPercentOfBook,
        'percentChapter': l10n.novelsSettingsPercentOfChapter,
        'timeLeftChapter': l10n.novelsSettingsTimeLeftInChapter,
        'timeLeftBook': l10n.novelsSettingsTimeLeftInBook,
        'clock': l10n.novelsSettingsClock,
        'battery': l10n.novelsSettingsBattery,
      };

  List<Widget> _status() {
    final palette = NovelReaderPalette(s, systemDark: widget.systemDark);
    final l10n = context.l10n;
    final statusTitles = _statusTitles(l10n);
    Widget bar(List<String> items, bool on) {
      final style = IosType.caption2.copyWith(color: palette.text.withValues(alpha: on ? 0.6 : 0.15));
      return Row(
        children: [
          Expanded(child: Text(NovelReaderTurning.sample(items[0], l10n: l10n), maxLines: 1, style: style)),
          Text(NovelReaderTurning.sample(items[1], l10n: l10n), maxLines: 1, style: style),
          Expanded(child: Text(NovelReaderTurning.sample(items[2], l10n: l10n), maxLines: 1, textAlign: TextAlign.end, style: style)),
        ],
      );
    }

    return [
      GroupedSection(children: [
        _switch(l10n.novelsSettingsHeader, 'showHeader'),
        _switch(l10n.novelsSettingsFooter, 'showFooter'),
        Padding(
          padding: const EdgeInsets.all(Spacing.m),
          child: Semantics(
            label: l10n.novelsSettingsStatusPreview,
            excludeSemantics: true,
            child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: palette.background,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: context.palette.onSurface.withValues(alpha: 0.15)),
            ),
            child: Column(
              children: [
                bar([s.str('headerLeft'), s.str('headerCentre'), s.str('headerRight')], s.showHeader),
                const SizedBox(height: 8),
                for (var i = 0; i < 4; i++)
                  Container(margin: const EdgeInsets.only(bottom: 8), height: 4, decoration: BoxDecoration(color: palette.text.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(2))),
                bar([s.str('footerLeft'), s.str('footerCentre'), s.str('footerRight')], s.showFooter),
              ],
            ),
          ),
          ),
        ),
      ]),
      _footer(l10n.novelsSettingsStatusFooter),
      GroupedSection(header: l10n.novelsSettingsHeader, children: [
        _picker(l10n.novelsSettingsLeft, 'headerLeft', statusTitles),
        _picker(l10n.novelsSettingsCentre, 'headerCentre', statusTitles),
        _picker(l10n.novelsSettingsRight, 'headerRight', statusTitles),
      ]),
      GroupedSection(header: l10n.novelsSettingsFooter, children: [
        _picker(l10n.novelsSettingsLeft, 'footerLeft', statusTitles),
        _picker(l10n.novelsSettingsCentre, 'footerCentre', statusTitles),
        _picker(l10n.novelsSettingsRight, 'footerRight', statusTitles),
      ]),
    ];
  }

  Map<String, String> _themeTitles(L10n l10n) => {
        'paper': l10n.novelsSettingsThemePaper,
        'sepia': l10n.novelsSettingsThemeSepia,
        'night': l10n.novelsSettingsThemeNight,
        'black': l10n.novelsSettingsThemeBlack,
        'custom': l10n.novelsSettingsThemeCustom,
      };

  Widget _swatch(String id, String title) {
    final colours = s.coloursOf(id);
    final shown = s.effectiveTheme(systemDark: widget.systemDark) == id;
    return Padding(
      padding: const EdgeInsets.only(right: 10),
      child: Semantics(
        button: true,
        selected: shown,
        label: context.l10n.novelsSettingsThemeLabel(title),
        child: GestureDetector(
          onTap: () => _apply(s.applying({'theme': id, 'followSystem': false})),
          child: Container(
            constraints: const BoxConstraints(minWidth: 72, minHeight: 44),
            padding: const EdgeInsets.symmetric(horizontal: 14),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: novelHexColor(colours.bg),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: shown ? context.palette.primary : context.palette.onSurface.withValues(alpha: 0.2), width: shown ? 3 : 1),
            ),
            child: Text(title, style: IosType.footnote.semibold.copyWith(color: novelHexColor(colours.fg), fontFamily: 'serif')),
          ),
        ),
      ),
    );
  }

  Widget _colourRow(String title, String key) => PressableRow(
        onTap: () async {
          final hex = await _askHex(title, s.str(key));
          if (hex != null) _put(key, hex);
        },
        child: Row(
          children: [
            Expanded(child: Text(title, style: IosType.body.copyWith(color: context.palette.onSurface))),
            Text(s.str(key), style: IosType.body.tabular.copyWith(color: context.novelsMuted)),
            const SizedBox(width: 10),
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: novelHexColor(s.str(key)),
                shape: BoxShape.circle,
                border: Border.all(color: context.palette.onSurface.withValues(alpha: 0.25)),
              ),
            ),
          ],
        ),
      );

  Future<String?> _askHex(String title, String current) async {
    final controller = TextEditingController(text: current);
    final result = await showCupertinoDialog<String>(
      context: context,
      builder: (c) => YorinAlertDialog(
        title: Text(title),
        content: Padding(
          padding: const EdgeInsets.only(top: 12),
          child: CupertinoTextField(controller: controller, placeholder: '#RRGGBB', autocorrect: false),
        ),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.of(c).pop(), child: Text(c.l10n.commonCancel)),
          CupertinoDialogAction(isDefaultAction: true, onPressed: () => Navigator.of(c).pop(controller.text), child: Text(c.l10n.novelsSettingsSet)),
        ],
      ),
    );
    controller.dispose();
    return result == null ? null : NovelReaderSettings.normalizeHex(result);
  }

  List<Widget> _colours() {
    final l10n = context.l10n;
    final themeTitles = _themeTitles(l10n);
    return [
        GroupedSection(header: l10n.novelsSettingsThemeHeader, children: [
          Padding(
            padding: const EdgeInsets.all(Spacing.m),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [for (final e in themeTitles.entries) _swatch(e.key, e.value)]),
            ),
          ),
          if (s.theme == 'custom') ...[
            _colourRow(l10n.novelsSettingsBackground, 'customBg'),
            _colourRow(l10n.novelsSettingsTextColour, 'customFg'),
            _colourRow(l10n.novelsSettingsLinks, 'customLink'),
            if (s.customContrastIsLow)
              Padding(
                padding: const EdgeInsets.all(Spacing.m),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(CupertinoIcons.exclamationmark_triangle_fill, size: 16, color: Color(0xFFFF9500)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        l10n.novelsSettingsLowContrast,
                        style: IosType.footnote.copyWith(color: context.palette.onSurface),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ]),
        GroupedSection(children: [
          _switch(l10n.novelsSettingsFollowSystem, 'followSystem'),
          if (s.followSystem) ...[
            _picker(l10n.novelsSettingsLightAppearance, 'dayTheme', themeTitles),
            _picker(l10n.novelsSettingsDarkAppearance, 'nightTheme', themeTitles),
          ],
          _slider(l10n.novelsSettingsDim, s.dim.toDouble(), 0, 60, 5, (v) => '${v.round()} %', (v) => _put('dim', v.round())),
        ]),
        _footer(l10n.novelsSettingsDimFooter),
      ];
  }

  List<Widget> _content() {
    final l10n = context.l10n;
    return [
        GroupedSection(children: [
          _segmented('images', {'show': l10n.novelsSettingsShow, 'hide': l10n.novelsSettingsHide}),
          _switch(l10n.novelsSettingsPublisherStyles, 'publisherStyles', value: s.str('publisherStyles') == 'on', onChanged: (v) => _put('publisherStyles', v ? 'on' : 'off')),
          _switch(l10n.novelsSettingsChapterTitleTop, 'chapterTitle'),
          _segmented('dropCap', {'auto': l10n.novelsSettingsAuto, 'on': l10n.novelsSettingsOn, 'off': l10n.commonOff}),
        ]),
        _footer(l10n.novelsSettingsContentFooter),
      ];
  }

  List<Widget> _reading() {
    final l10n = context.l10n;
    return [
        GroupedSection(header: l10n.novelsSettingsStatusHeader, children: [
          _picker(l10n.novelsSettingsShow, 'status', {
            'none': l10n.novelsSettingsNothing,
            'percent': l10n.novelsSettingsPercent,
            'page': l10n.novelsSettingsPage,
            'timeLeft': l10n.novelsSettingsTimeLeft,
          }),
          _switch(l10n.novelsSettingsClock, 'clock'),
          _switch(l10n.novelsSettingsBattery, 'battery'),
          _switch(l10n.novelsSettingsChapterTitleBar, 'header'),
        ]),
        GroupedSection(header: l10n.novelsSettingsControlsHeader, children: [_switch(l10n.novelsSettingsKeepScreenOn, 'keepAwake')]),
        GroupedSection(header: l10n.novelsSettingsAutoScroll, children: [
          if (s.mode != 'scroll') _stepper(l10n.novelsSettingsSecondsPerPage, s.autoPageSeconds, 5, 120, 5, ' s', (v) => _put('autoPageSeconds', v)),
          _slider(l10n.novelsSettingsAutoScrollSpeed, s.autoScroll.toDouble(), 0, 10, 1, (v) => '${v.round()}', (v) => _put('autoScroll', v.round())),
        ]),
        _footer(l10n.novelsSettingsAutoScrollFooter),
        if (model.deps.engine.available) ...[
          GroupedSection(header: l10n.novelsSettingsReadAloud, children: [
            _slider(l10n.novelsSettingsSpeed, s.ttsRate, 0.5, 2, 0.05, (v) => '${v.toStringAsFixed(2)}×', (v) => _put('ttsRate', v)),
            _picker(l10n.novelsSettingsVoice, 'ttsVoice', {'': l10n.novelsSettingsSystemDefault, for (final v in _voices) v.id: '${v.name} (${v.language})'}),
          ]),
          _footer(l10n.novelsSettingsReadAloudFooter),
        ],
      ];
  }

  Future<void> _nameProfile() async {
    final controller = TextEditingController();
    final name = await showCupertinoDialog<String>(
      context: context,
      builder: (c) => YorinAlertDialog(
        title: Text(c.l10n.novelsSettingsSaveProfileTitle),
        content: Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Column(children: [
            Text(c.l10n.novelsSettingsSaveProfileMessage),
            const SizedBox(height: 8),
            CupertinoTextField(controller: controller, placeholder: c.l10n.novelsSettingsProfileName),
          ]),
        ),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.of(c).pop(), child: Text(c.l10n.commonCancel)),
          CupertinoDialogAction(isDefaultAction: true, onPressed: () => Navigator.of(c).pop(controller.text), child: Text(c.l10n.commonSave)),
        ],
      ),
    );
    controller.dispose();
    final clean = NovelReaderProfile.cleanName(name ?? '');
    if (clean.isEmpty || model.profiles.length >= NovelReaderProfile.maxCount && !model.profiles.any((p) => p.id == clean.toLowerCase())) return;
    final profile = NovelReaderProfile(name: clean, settings: s);
    final at = model.profiles.indexWhere((p) => p.id == profile.id);
    model.profiles = [...model.profiles];
    at >= 0 ? model.profiles[at] = profile : model.profiles.add(profile);
    model.profilesChanged();
    setState(() {});
  }

  List<Widget> _profiles() {
    final l10n = context.l10n;
    return [
        GroupedSection(header: l10n.novelsSettingsSectionProfiles, children: [
          if (model.profiles.isEmpty)
            Padding(padding: const EdgeInsets.all(Spacing.l), child: Text(l10n.novelsSettingsNoProfiles, style: IosType.body.copyWith(color: context.novelsMuted))),
          for (final p in model.profiles)
            Dismissible(
              key: ValueKey('p${p.id}'),
              direction: DismissDirection.endToStart,
              background: Container(color: const Color(0xFFE5483D), alignment: Alignment.centerRight, padding: const EdgeInsets.only(right: 20), child: const Icon(CupertinoIcons.delete, color: Color(0xFFFFFFFF))),
              onDismissed: (_) {
                model.profiles = [for (final x in model.profiles) if (x.id != p.id) x];
                model.profilesChanged();
                setState(() {});
              },
              child: Semantics(
                button: true,
                label: l10n.novelsSettingsApplyProfile(p.name),
                excludeSemantics: true,
                child: PressableRow(
                onTap: () {
                  var applied = p.settings.applying({'customFontName': s.customFontName});
                  if (applied.font == 'custom' && model.customFont == null) applied = applied.set('font', 'newsreader');
                  _apply(applied);
                },
                child: Row(children: [
                  Expanded(child: Text(p.name, style: IosType.body.copyWith(color: context.palette.onSurface))),
                  Text(l10n.novelsSettingsApply, style: IosType.footnote.copyWith(color: context.novelsMuted)),
                ]),
              ),
              ),
            ),
          _button(l10n.novelsSettingsSaveProfile, model.profiles.length >= NovelReaderProfile.maxCount ? null : _nameProfile),
        ]),
        _footer(l10n.novelsSettingsProfilesFooter(NovelReaderProfile.maxCount)),
        GroupedSection(children: [
          _switch(l10n.novelsSettingsOnlyThisTitle, 'perTitle', value: model.perTitle, onChanged: (v) {
            model.perTitle = v;
            model.settingsChanged();
          }),
          _button(l10n.novelsSettingsResetAll, () => _apply(NovelReaderSettings().applying({'customFontName': s.customFontName})), destructive: true),
        ]),
        _footer(l10n.novelsSettingsPerTitleFooter),
      ];
  }
}

/// The live preview: a miniature page (chapter opening, a paragraph with the drop cap, the running header and footer)
/// in the font, size, spacing and colours the settings describe.
class _Preview extends StatelessWidget {
  const _Preview({required this.settings, required this.systemDark, required this.isBook});
  final NovelReaderSettings settings;
  final bool systemDark;
  final bool isBook;

  @override
  Widget build(BuildContext context) {
    final palette = NovelReaderPalette(settings, systemDark: systemDark);
    final size = settings.fontSize.clamp(12, 26).toDouble();
    final dropCap = settings.str('dropCap') == 'on' || (settings.str('dropCap') == 'auto' && isBook);
    final justified = settings.str('align') == 'justify' || (settings.str('align') == 'auto' && isBook);
    final paged = settings.paged;
    final weight = switch (settings.whole('fontWeight')) {
      <= 300 => FontWeight.w300,
      400 => FontWeight.w400,
      500 => FontWeight.w500,
      600 => FontWeight.w600,
      _ => FontWeight.w700,
    };
    final family = switch (settings.font) {
      'system-sans' || 'atkinson' => null,
      'custom' => settings.customFontName.isEmpty ? 'serif' : settings.customFontName,
      _ => 'serif',
    };
    final body = TextStyle(
      fontFamily: family,
      fontSize: size,
      fontWeight: weight,
      letterSpacing: settings.number('letterSpacing') * size,
      height: settings.lineSpacing,
      color: palette.text,
    );
    final l10n = context.l10n;
    final paragraph = l10n.novelsSettingsPreviewParagraph.characters;
    return Semantics(
      label: l10n.novelsSettingsPreviewLabel,
      excludeSemantics: true,
      child: Stack(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: palette.background,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: context.palette.onSurface.withValues(alpha: 0.15)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (paged && settings.showHeader)
                  Text(l10n.novelsSettingsPreviewBook, maxLines: 1, style: IosType.caption2.copyWith(color: palette.text.withValues(alpha: 0.55))),
                const SizedBox(height: 6),
                Center(child: Text(l10n.novelsSettingsPreviewChapterNumber, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, letterSpacing: 2, fontFamily: 'serif', color: palette.text.withValues(alpha: 0.6)))),
                const SizedBox(height: 6),
                Center(child: Text(l10n.novelsSettingsPreviewChapter, style: TextStyle(fontSize: size * 1.1, fontWeight: FontWeight.w600, fontFamily: 'serif', color: palette.text))),
                const SizedBox(height: 6),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (dropCap) Padding(padding: const EdgeInsets.only(right: 4), child: Text(paragraph.first, style: body.copyWith(fontSize: size * 2.3, height: 1))),
                    Expanded(
                      child: Text(
                        dropCap ? paragraph.skip(1).toString() : paragraph.toString(),
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        textAlign: justified ? TextAlign.justify : TextAlign.start,
                        style: body,
                      ),
                    ),
                  ],
                ),
                if (paged && settings.showFooter) ...[
                  const SizedBox(height: 6),
                  Align(alignment: Alignment.centerRight, child: Text(l10n.novelsSettingsPreviewFooter, style: IosType.caption2.copyWith(color: palette.text.withValues(alpha: 0.55)))),
                ],
              ],
            ),
          ),
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(decoration: BoxDecoration(color: const Color(0xFF000000).withValues(alpha: settings.dim / 100), borderRadius: BorderRadius.circular(12))),
            ),
          ),
        ],
      ),
    );
  }
}
