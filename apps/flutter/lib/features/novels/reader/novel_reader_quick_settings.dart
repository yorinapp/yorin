/// The quick settings over the page (iOS `NovelReaderQuickSettings`): mode, text size, theme and auto-scroll in one
/// glass sheet, with the full settings a tap away. Everything writes the reader's settings, so the page follows as it
/// changes.
library;

import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';

import '../../../design/widgets/ios_type.dart';
import '../../../domain/novels/novel_continuous.dart';
import '../../reader/reader_chrome.dart' show ReaderGlass;
import '../../reader/reader_quick_settings.dart' show ReaderSegmented, ReaderValueSlider;
import '../library/novel_components.dart';
import 'novel_reader_bars.dart';
import 'novel_reader_model.dart';
import 'novel_reader_settings.dart';
import '../../../l10n/l10n.dart';

const _white = Color(0xFFFFFFFF);

class NovelReaderQuickSettings extends StatefulWidget {
  const NovelReaderQuickSettings({
    super.key,
    required this.model,
    required this.tab,
    required this.onTab,
    required this.onAll,
    required this.onClose,
  });

  final NovelReaderModel model;
  final NovelQuickTab tab;
  final ValueChanged<NovelQuickTab> onTab;
  final VoidCallback onAll;
  final VoidCallback onClose;

  /// The fonts the Text tab offers, and their names.
  static const fonts = ['newsreader', 'atkinson', 'system-serif', 'system-sans'];

  static String fontName(String font, {L10n? l10n}) => switch (font) {
        'newsreader' => 'Newsreader',
        'atkinson' => 'Atkinson',
        'system-serif' => (l10n ?? currentL10n()).novelsReaderFontSerif,
        _ => (l10n ?? currentL10n()).novelsReaderFontSans,
      };

  /// The auto-scroll line: "Speed 3 · about 219 words a minute. It pauses while you touch the page and stops at the
  /// end of the book."
  static String autoScrollNote(int saved, {L10n? l10n}) =>
      (l10n ?? currentL10n()).novelsReaderAutoScrollNote(NovelAutoScroll.label(NovelAutoScroll.startStep(saved)));

  @override
  State<NovelReaderQuickSettings> createState() => _NovelReaderQuickSettingsState();
}

class _NovelReaderQuickSettingsState extends State<NovelReaderQuickSettings> {
  double _drag = 0;

  NovelReaderModel get model => widget.model;
  NovelReaderSettings get settings => model.settings;

  void _set(Map<String, Object> changes) {
    model.settings = settings.applying(changes);
    model.settingsChanged();
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: [
        Center(
          child: ExcludeSemantics(
            child: Container(
              width: 36,
              height: 5,
              decoration: BoxDecoration(color: _white.withValues(alpha: 0.35), borderRadius: BorderRadius.circular(3)),
            ),
          ),
        ),
        ReaderSegmented<NovelQuickTab>(
          value: widget.tab,
          options: [for (final t in NovelQuickTab.values) (t, t.titleIn(context.l10n))],
          onChanged: widget.onTab,
        ),
        switch (widget.tab) {
          NovelQuickTab.reading => _reading(context),
          NovelQuickTab.text => _text(context),
          NovelQuickTab.colours => _colours(context),
        },
        _toggle(context.l10n.novelsReaderKeepScreenOn, settings.keepAwake, (on) => _set({'keepAwake': on})),
        Semantics(
          button: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onAll,
            child: Container(
              constraints: const BoxConstraints(minHeight: 46),
              alignment: Alignment.center,
              decoration: BoxDecoration(color: _white.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(14)),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 8,
                children: [
                  Text(context.l10n.novelsReaderAllSettings, style: IosType.subheadline.semibold.copyWith(color: _white)),
                  const ExcludeSemantics(child: Icon(CupertinoIcons.chevron_right, size: 13, color: _white)),
                ],
              ),
            ),
          ),
        ),
      ],
    );
    final bottom = media.padding.bottom;
    // Scrolls when it is taller than the screen (large text sizes, landscape phones).
    final maxHeight = math.max(0.0, media.size.height - media.padding.top - bottom - 32 - 40);
    return Transform.translate(
      offset: Offset(0, math.max(_drag, 0)),
      child: GestureDetector(
        onVerticalDragUpdate: (d) => setState(() => _drag += d.delta.dy),
        onVerticalDragEnd: (d) {
          if (_drag > 80 || (d.primaryVelocity ?? 0) > 700) widget.onClose();
          setState(() => _drag = 0);
        },
        child: Semantics(
          container: true,
          label: context.l10n.novelsReaderQuickSettings,
          child: ReaderGlass(
            radius: const BorderRadius.vertical(top: Radius.circular(28)),
            tint: 0.55,
            shadow: const [],
            padding: EdgeInsets.fromLTRB(18, 10, 18, 22 + bottom),
            child: MediaQuery(
              // A panel over the page: it grows with the text size up to a point, then scrolls.
              data: media.copyWith(textScaler: media.textScaler.clamp(maxScaleFactor: 1.6)),
              child: DefaultTextStyle.merge(
                style: const TextStyle(color: _white),
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: maxHeight),
                  child: SingleChildScrollView(physics: const ClampingScrollPhysics(), child: content),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // MARK: Reading

  Widget _reading(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 14,
        children: [
          _section(context.l10n.novelsReaderMode, [
            Row(
              spacing: 8,
              children: [
                for (final mode in NovelReadingMode.values)
                  Flexible(
                    child: NovelQuickChip(title: mode.titleIn(context.l10n), isOn: model.readingMode == mode, onTap: () => model.setReadingMode(mode)),
                  ),
              ],
            ),
            Text(model.readingMode.explanationIn(context.l10n), style: IosType.caption.copyWith(color: _white.withValues(alpha: 0.72))),
          ]),
          _section(context.l10n.novelsReaderTextSize, [_sizeRow(context)]),
          _section(context.l10n.novelsReaderTheme, [_swatches(context)]),
          if (model.autoScrollAvailable) _section(context.l10n.novelsReaderAutoScroll, [_autoScroll(context)]),
        ],
      );

  Widget _sizeRow(BuildContext context) {
    Widget sizeButton(double serifSize, String label, int delta) => Semantics(
          button: true,
          label: label,
          excludeSemantics: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _set({'fontSize': (settings.fontSize + delta).clamp(12, 40)}),
            child: Container(
              width: 44,
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: _white.withValues(alpha: 0.14), shape: BoxShape.circle),
              child: Text('A', style: TextStyle(fontSize: serifSize, fontWeight: FontWeight.w600, fontFamily: 'serif', color: _white)),
            ),
          ),
        );
    return Row(
      spacing: 12,
      children: [
        sizeButton(14, context.l10n.novelsReaderSmallerText, -1),
        Expanded(
          child: ReaderValueSlider(
            value: settings.fontSize.toDouble(),
            min: 12,
            max: 40,
            step: 1,
            accent: context.novelsAccent,
            label: context.l10n.novelsReaderTextSize,
            onChanged: (v) => _set({'fontSize': v.round()}),
          ),
        ),
        sizeButton(21, context.l10n.novelsReaderLargerText, 1),
      ],
    );
  }

  Widget _swatches(BuildContext context) {
    final accent = context.novelsAccent;
    Widget swatch(String theme) {
      final selected = settings.theme == theme;
      final base = NovelReaderSettings.baseColours[theme];
      final background = theme == 'custom' ? settings.customBg : base?.bg ?? '#FFFFFF';
      final foreground = theme == 'custom' ? settings.customFg : base?.fg ?? '#000000';
      return Semantics(
        button: true,
        selected: selected,
        label: switch (theme) {
          'custom' => context.l10n.novelsReaderCustomColours,
          'paper' => context.l10n.novelsSettingsThemePaper,
          'sepia' => context.l10n.novelsSettingsThemeSepia,
          'night' => context.l10n.novelsSettingsThemeNight,
          'black' => context.l10n.novelsSettingsThemeBlack,
          _ => '${theme[0].toUpperCase()}${theme.substring(1)}',
        },
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _set({'theme': theme, 'followSystem': false}),
          child: Container(
            width: 50,
            height: 50,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: theme == 'custom' && !selected ? _white.withValues(alpha: 0.14) : novelHexColor(background),
              border: Border.all(color: selected ? accent : _white.withValues(alpha: 0.18), width: 2),
            ),
            child: Container(
              margin: const EdgeInsets.all(0),
              decoration: selected
                  ? BoxDecoration(shape: BoxShape.circle, border: Border.all(color: const Color(0x99000000), width: 2))
                  : null,
              alignment: Alignment.center,
              child: theme == 'custom' && !selected
                  ? const Icon(CupertinoIcons.plus, size: 20, color: _white)
                  : Text(
                      'Aa',
                      style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, fontFamily: 'serif', color: novelHexColor(foreground)),
                    ),
            ),
          ),
        ),
      );
    }

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [for (final theme in NovelReaderSettings.themes) swatch(theme)],
    );
  }

  Widget _autoScroll(BuildContext context) {
    final running = model.autoRunning;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        Row(
          spacing: 12,
          children: [
            Semantics(
              button: true,
              label: running ? context.l10n.novelsReaderPauseAutoScroll : context.l10n.novelsReaderStartAutoScroll,
              excludeSemantics: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: model.toggleAuto,
                child: Container(
                  width: 44,
                  height: 44,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: running ? context.novelsAccent : _white.withValues(alpha: 0.14), shape: BoxShape.circle),
                  child: NovelBarSymbol(
                    running ? 'pause.fill' : 'play.fill',
                    fallback: running ? CupertinoIcons.pause_fill : CupertinoIcons.play_fill,
                    color: running ? context.novelsOnAccent : _white,
                  ),
                ),
              ),
            ),
            Expanded(
              child: ReaderValueSlider(
                value: NovelAutoScroll.startStep(settings.autoScroll).toDouble(),
                min: NovelAutoScroll.lowest.toDouble(),
                max: NovelAutoScroll.highest.toDouble(),
                step: 1,
                accent: context.novelsAccent,
                label: context.l10n.novelsReaderAutoScrollSpeed,
                onChanged: (v) => model.setAutoSpeed(v.round()),
              ),
            ),
          ],
        ),
        Text(
          NovelReaderQuickSettings.autoScrollNote(settings.autoScroll, l10n: context.l10n),
          style: IosType.caption.copyWith(color: _white.withValues(alpha: 0.72)),
        ),
      ],
    );
  }

  // MARK: Text

  Widget _text(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 14,
        children: [
          _section(context.l10n.novelsReaderFont, [
            Row(
              spacing: 8,
              children: [
                for (final font in NovelReaderQuickSettings.fonts)
                  Flexible(
                    child: NovelQuickChip(
                      title: NovelReaderQuickSettings.fontName(font, l10n: context.l10n),
                      isOn: settings.font == font,
                      onTap: () => _set({'font': font}),
                    ),
                  ),
              ],
            ),
          ]),
          _section(context.l10n.novelsReaderTextSize, [_sizeRow(context)]),
          _section(context.l10n.novelsReaderLineSpacing, [
            _valueSlider(context, settings.lineSpacing, 1, 2.5, 0.05, context.l10n.novelsReaderLineSpacing, settings.lineSpacing.toStringAsFixed(2),
                (v) => _set({'lineSpacing': v})),
          ]),
          _section(context.l10n.novelsReaderMargins, [
            _valueSlider(context, settings.whole('marginH').toDouble(), 0, 96, 4, context.l10n.novelsReaderMargins, '${settings.whole('marginH')}',
                (v) => _set({'marginH': v.round()})),
          ]),
          _toggle(context.l10n.novelsReaderJustify, settings.str('align') == 'justify', (on) => _set({'align': on ? 'justify' : 'start'})),
        ],
      );

  Widget _valueSlider(
    BuildContext context,
    double value,
    double min,
    double max,
    double step,
    String label,
    String shown,
    ValueChanged<double> onChanged,
  ) =>
      Row(
        spacing: 12,
        children: [
          Expanded(
            child: ReaderValueSlider(
              value: value,
              min: min,
              max: max,
              step: step,
              accent: context.novelsAccent,
              label: label,
              onChanged: onChanged,
            ),
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 44),
            child: Text(shown, textAlign: TextAlign.end, style: IosType.subheadline.tabular.copyWith(color: _white.withValues(alpha: 0.72))),
          ),
        ],
      );

  // MARK: Colours

  Widget _colours(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 14,
        children: [
          _section(context.l10n.novelsReaderTheme, [_swatches(context)]),
          _section(context.l10n.novelsReaderDim, [
            _valueSlider(context, settings.dim.toDouble(), 0, 60, 5, context.l10n.novelsReaderDim, '${settings.dim}%', (v) => _set({'dim': v.round()})),
          ]),
          _toggle(context.l10n.novelsReaderFollowSystem, settings.followSystem, (on) => _set({'followSystem': on})),
        ],
      );

  Widget _toggle(String title, bool value, ValueChanged<bool> onChanged) => MergeSemantics(
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Row(
            children: [
              Expanded(child: Text(title, style: IosType.body.copyWith(color: _white))),
              CupertinoSwitch(value: value, activeTrackColor: context.novelsAccent, onChanged: onChanged),
            ],
          ),
        ),
      );

  Widget _section(String title, List<Widget> children) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Semantics(
            header: true,
            child: Text(
              title.toUpperCase(),
              style: IosType.caption2.bold.copyWith(color: _white.withValues(alpha: 0.72), letterSpacing: 0.8),
            ),
          ),
          ...children,
        ],
      );
}

/// A rounded choice of the quick settings (iOS `NovelQuickChip`): the accent when chosen.
class NovelQuickChip extends StatelessWidget {
  const NovelQuickChip({super.key, required this.title, required this.isOn, required this.onTap});
  final String title;
  final bool isOn;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: isOn,
        label: title,
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 36),
            padding: const EdgeInsets.symmetric(horizontal: 14),
            alignment: Alignment.center,
            decoration: ShapeDecoration(
              color: isOn ? context.novelsAccent : _white.withValues(alpha: 0.14),
              shape: const StadiumBorder(),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                title,
                maxLines: 1,
                style: IosType.footnote.semibold.copyWith(color: isOn ? context.novelsOnAccent : _white),
              ),
            ),
          ),
        ),
      );
}
