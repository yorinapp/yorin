/// The book reader's chrome in the manga reader's style (iOS `NovelReaderBars.swift`, `NovelReadAloudPanel.swift`):
/// the glass top bar (back, the book and chapter, search, bookmark, contents, More), the glass bottom card (previous
/// and next chapter around the slider, then the icon bar: reading mode, Aa, read aloud, auto-scroll, quick settings,
/// settings), and while the book is read aloud the small top pill and the read-aloud panel with its sleep timer.
library;

import 'package:cupertino_ui/cupertino_ui.dart';

import '../../../design/widgets/ios_type.dart';
import '../../../design/widgets/sf_symbol.dart';
import '../../../design/widgets/yorin_menu.dart';
import '../../../domain/novels/novel_continuous.dart';
import '../../../domain/novels/novel_reading.dart';
import '../../reader/reader_chrome.dart' show ReaderBar, ReaderGlass;
import '../library/novel_components.dart';
import 'novel_reader_chrome.dart' show NovelScrubber;
import 'novel_reader_model.dart';
import 'novel_sleep_timer.dart';
import 'novel_speaker.dart';
import '../../../l10n/l10n.dart';

const _white = Color(0xFFFFFFFF);

/// The tabs of the quick settings (iOS `NovelQuickTab`).
enum NovelQuickTab {
  reading,
  text,
  colours;

  /// The tab's name in the device's language; widgets use [titleIn] with `context.l10n`.
  String get title => titleIn(currentL10n());

  String titleIn(L10n l10n) => switch (this) {
        reading => l10n.novelsReaderTabReading,
        text => l10n.novelsReaderTabText,
        colours => l10n.novelsReaderTabColours,
      };
}

/// A symbol of the bars: the SF Symbol on iOS, the CupertinoIcons [fallback] elsewhere.
class NovelBarSymbol extends StatelessWidget {
  const NovelBarSymbol(this.name, {super.key, required this.fallback, this.size = 17, this.color = _white});
  final String name;
  final IconData fallback;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) =>
      SfSymbol(name, size: size, weight: FontWeight.w600, color: color, fallback: fallback);
}

/// A bare round button of the reader's glass bars (iOS `NovelBarButton`): a 17 pt semibold symbol in a 40 point
/// circle, on white at 14% when [filled].
class NovelRoundButton extends StatelessWidget {
  const NovelRoundButton({
    super.key,
    required this.symbol,
    required this.fallback,
    required this.label,
    required this.onPressed,
    this.tint = _white,
    this.filled = false,
  });

  final String symbol;
  final IconData fallback;
  final String label;
  final VoidCallback? onPressed;
  final Color tint;
  final bool filled;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        enabled: onPressed != null,
        label: label,
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onPressed,
          child: Opacity(
            // iOS `.disabled(...).opacity(0.4)`.
            opacity: onPressed == null ? 0.4 : 1,
            child: Container(
              width: 40,
              height: 40,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: filled ? _white.withValues(alpha: 0.14) : null, shape: BoxShape.circle),
              child: NovelBarSymbol(symbol, fallback: fallback, color: tint),
            ),
          ),
        ),
      );
}

/// The glass bar at the top: back, the book and chapter, search, bookmark, chapters and more.
class NovelReaderTopBar extends StatelessWidget {
  const NovelReaderTopBar({
    super.key,
    required this.model,
    required this.webUrl,
    required this.onBack,
    required this.onWebView,
    required this.onDetails,
  });

  final NovelReaderModel model;
  final Uri? webUrl;
  final VoidCallback onBack;
  final VoidCallback onWebView;
  final VoidCallback onDetails;

  /// The More menu (iOS: Open in web view when the chapter has a page, Bookmarks and highlights, Book details).
  static List<YorinMenuEntry> moreEntries({
    required bool hasWebPage,
    required VoidCallback onWebView,
    required VoidCallback onHighlights,
    required VoidCallback onDetails,
    L10n? l10n,
    List<YorinMenuEntry> extra = const [],
  }) {
    final t = l10n ?? currentL10n();
    return [
        if (hasWebPage) YorinMenuAction(label: t.novelsReaderOpenInWebView, symbol: 'globe', icon: CupertinoIcons.globe, onTap: onWebView),
        YorinMenuAction(label: t.novelsReaderBookmarksHighlights, symbol: 'highlighter', icon: CupertinoIcons.pencil, onTap: onHighlights),
        ...extra,
        YorinMenuAction(label: t.novelsReaderBookDetails, symbol: 'info.circle', icon: CupertinoIcons.info_circle, onTap: onDetails),
      ];
  }

  @override
  Widget build(BuildContext context) {
    final accent = context.novelsAccent;
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: ReaderBar(
        padding: const EdgeInsets.all(8),
        child: Row(
          spacing: 2,
          children: [
            NovelRoundButton(symbol: 'chevron.backward', fallback: CupertinoIcons.chevron_back, label: context.l10n.novelsReaderBack, onPressed: onBack),
            Expanded(
              child: Semantics(
                header: true,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    spacing: 1,
                    children: [
                      Text(model.novel?.title ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.headline.copyWith(color: _white)),
                      Text(
                        model.chapterLine,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: IosType.caption.copyWith(color: _white.withValues(alpha: 0.7)),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            NovelRoundButton(
              symbol: 'magnifyingglass',
              fallback: CupertinoIcons.search,
              label: l10n.novelsReaderSearchInBook,
              onPressed: model.openSearch,
            ),
            NovelRoundButton(
              symbol: model.bookmarked ? 'bookmark.fill' : 'bookmark',
              fallback: model.bookmarked ? CupertinoIcons.bookmark_fill : CupertinoIcons.bookmark,
              label: model.bookmarked ? l10n.novelsReaderRemoveBookmark : l10n.novelsReaderAddBookmark,
              tint: model.bookmarked ? accent : _white,
              onPressed: model.toggleBookmark,
            ),
            NovelRoundButton(
              symbol: 'list.bullet',
              fallback: CupertinoIcons.list_bullet,
              label: l10n.novelsReaderContents,
              onPressed: () => model.openSheet(NovelReaderTab.contents),
            ),
            YorinMenuButton(
              semanticLabel: l10n.novelsReaderMore,
              alignEnd: true,
              entries: () => moreEntries(
                l10n: l10n,
                extra: model.translation?.menuEntries(context, l10n) ?? const [],
                hasWebPage: webUrl != null,
                onWebView: onWebView,
                onHighlights: () => model.openSheet(NovelReaderTab.highlights),
                onDetails: onDetails,
              ),
              child: const SizedBox(
                width: 40,
                height: 40,
                child: Center(child: NovelBarSymbol('ellipsis', fallback: CupertinoIcons.ellipsis)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The glass card at the bottom: previous and next chapter around the progress slider, then the icon bar.
class NovelReaderBottomBar extends StatelessWidget {
  const NovelReaderBottomBar({super.key, required this.model, required this.onQuick, required this.onSettings});
  final NovelReaderModel model;
  final void Function(NovelQuickTab tab) onQuick;
  final VoidCallback onSettings;

  /// The reading mode's menu (iOS `Picker("Reading mode")`): the three modes, the current one checked.
  static List<YorinMenuEntry> modeEntries(NovelReaderModel model, {L10n? l10n}) => [
        for (final mode in NovelReadingMode.values)
          YorinMenuAction(
            label: mode.titleIn(l10n ?? currentL10n()),
            symbol: mode.symbol,
            icon: _modeIcon(mode),
            selected: model.readingMode == mode,
            onTap: () => model.setReadingMode(mode),
          ),
      ];

  /// The auto-scroll button's long-press menu (iOS `Section("Auto-scroll speed")` with the speed picker).
  static List<YorinMenuEntry> speedEntries(NovelReaderModel model, {L10n? l10n}) {
    final current = NovelAutoScroll.clamped(model.settings.autoScroll);
    return [
      YorinMenuHeader((l10n ?? currentL10n()).novelsReaderAutoScrollSpeed),
      for (final step in NovelAutoScroll.steps)
        YorinMenuAction(label: NovelAutoScroll.label(step), selected: step == current, onTap: () => model.setAutoSpeed(step)),
    ];
  }

  static IconData _modeIcon(NovelReadingMode mode) => switch (mode) {
        NovelReadingMode.paged => CupertinoIcons.book,
        NovelReadingMode.scroll => CupertinoIcons.arrow_up_arrow_down,
        NovelReadingMode.continuous => CupertinoIcons.square_stack,
      };

  @override
  Widget build(BuildContext context) {
    void tick() => model.chromeTick++;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: GestureDetector(
        // Swiping the card up opens the quick settings, as the manga reader's.
        onVerticalDragEnd: (d) {
          if ((d.primaryVelocity ?? 0) < -200) onQuick(NovelQuickTab.reading);
        },
        child: ReaderBar(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 12,
            children: [
              ExcludeSemantics(
                child: Container(
                  width: 36,
                  height: 5,
                  decoration: BoxDecoration(color: _white.withValues(alpha: 0.35), borderRadius: BorderRadius.circular(3)),
                ),
              ),
              _slider(context, tick),
              _icons(context, tick),
            ],
          ),
        ),
      ),
    );
  }

  Widget _slider(BuildContext context, VoidCallback tick) => Row(
        spacing: 8,
        children: [
          NovelRoundButton(
            symbol: 'chevron.backward',
            fallback: CupertinoIcons.chevron_back,
            label: context.l10n.novelsReaderPreviousChapter,
            filled: true,
            onPressed: model.previousChapter == null
                ? null
                : () {
                    model.openPrevious();
                    tick();
                  },
          ),
          Expanded(
            child: Column(
              spacing: 4,
              mainAxisSize: MainAxisSize.min,
              children: [
                NovelScrubber(
                  value: model.scrubValue,
                  ticks: model.scrubTicks,
                  tint: _white,
                  track: _white.withValues(alpha: 0.25),
                  thumb: _white,
                  label: model.scrubLabel,
                  accessibilityName: model.segments == null ? context.l10n.novelsReaderPositionInChapter : context.l10n.novelsReaderPositionInBook,
                  onCommit: model.scrub,
                  onAdjust: (direction) {
                    if (model.segments != null) {
                      direction > 0 ? model.openNext() : model.openPrevious();
                    } else {
                      model.seek(model.progression + direction * 0.1);
                    }
                  },
                  onInteract: tick,
                ),
                MergeSemantics(
                  child: Row(
                    children: [
                      Text(model.pageLine, maxLines: 1, style: IosType.caption.tabular.copyWith(color: _white.withValues(alpha: 0.72))),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          model.finishedBook ? context.l10n.novelsReaderReachedEnd : model.progressLine,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.end,
                          style: IosType.caption.tabular.copyWith(color: _white.withValues(alpha: 0.72)),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          NovelRoundButton(
            symbol: 'chevron.forward',
            fallback: CupertinoIcons.chevron_forward,
            label: context.l10n.novelsReaderNextChapter,
            filled: true,
            onPressed: model.nextChapter == null
                ? null
                : () {
                    model.openNext();
                    tick();
                  },
          ),
        ],
      );

  Widget _icons(BuildContext context, VoidCallback tick) {
    final mode = model.readingMode;
    final fill = _white.withValues(alpha: 0.14);
    Widget pill(String symbol, IconData fallback, String label, VoidCallback onTap) => Semantics(
          button: true,
          label: label,
          excludeSemantics: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: Container(
              width: 40,
              height: 40,
              alignment: Alignment.center,
              decoration: ShapeDecoration(color: fill, shape: const StadiumBorder()),
              child: NovelBarSymbol(symbol, fallback: fallback),
            ),
          ),
        );
    // The mode and Aa take what the four buttons leave (SwiftUI's `Spacer(minLength: 0)` between them).
    final leading = Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 6,
      children: [
        Flexible(
          child: Semantics(
            label: context.l10n.novelsReaderReadingMode,
            value: mode.titleIn(context.l10n),
            button: true,
            excludeSemantics: true,
            child: YorinMenuButton(
              entries: () => modeEntries(model, l10n: context.l10n),
              child: Container(
                constraints: const BoxConstraints(minHeight: 40),
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: ShapeDecoration(color: fill, shape: const StadiumBorder()),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 6,
                  children: [
                    NovelBarSymbol(mode.symbol, fallback: _modeIcon(mode), size: 16),
                    Flexible(
                      child: Text(
                        mode.titleIn(context.l10n),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: IosType.subheadline.medium.copyWith(color: _white),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        Semantics(
          button: true,
          label: context.l10n.novelsReaderTextAndPage,
          excludeSemantics: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => onQuick(NovelQuickTab.text),
            child: Container(
              constraints: const BoxConstraints(minHeight: 40),
              padding: const EdgeInsets.symmetric(horizontal: 13),
              alignment: Alignment.center,
              decoration: ShapeDecoration(color: fill, shape: const StadiumBorder()),
              child: Text('Aa', style: IosType.body.semibold.copyWith(color: _white, fontFamily: 'serif')),
            ),
          ),
        ),
      ],
    );
    return Row(
      spacing: 6,
      children: [
        Expanded(child: Align(alignment: Alignment.centerLeft, child: leading)),
        pill('speaker.wave.2', CupertinoIcons.speaker_2, context.l10n.novelsReaderReadAloud, model.toggleReadAloud),
        if (model.autoScrollAvailable) _autoScrollButton(context, tick),
        pill('slider.horizontal.3', CupertinoIcons.slider_horizontal_3, context.l10n.novelsReaderQuickSettings, () => onQuick(NovelQuickTab.reading)),
        pill('gearshape', CupertinoIcons.gear, context.l10n.novelsReaderSettings, onSettings),
      ],
    );
  }

  /// Tap to start or pause; hold for the speed.
  Widget _autoScrollButton(BuildContext context, VoidCallback tick) {
    final running = model.autoRunning;
    return Builder(
      builder: (anchor) => Semantics(
        button: true,
        label: running ? context.l10n.novelsReaderPauseAutoScroll : context.l10n.novelsReaderAutoScroll,
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            model.toggleAuto();
            tick();
          },
          onLongPress: () => showYorinMenu(anchor, speedEntries(model, l10n: anchor.l10n), alignEnd: true),
          child: Container(
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: ShapeDecoration(
              color: running ? context.novelsAccent : _white.withValues(alpha: 0.14),
              shape: const StadiumBorder(),
            ),
            child: NovelBarSymbol(
              running ? 'pause.fill' : 'play.fill',
              fallback: running ? CupertinoIcons.pause_fill : CupertinoIcons.play_fill,
              size: 16,
              color: running ? context.novelsOnAccent : _white,
            ),
          ),
        ),
      ),
    );
  }
}

/// The small glass pill at the top while the book is read aloud: back and the chapter.
class NovelReadAloudTopPill extends StatelessWidget {
  const NovelReadAloudTopPill({super.key, required this.model, required this.onBack});
  final NovelReaderModel model;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) => ReaderGlass(
        radius: const BorderRadius.all(Radius.circular(100)),
        tint: 0.5,
        shadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 24, offset: Offset(0, 4))],
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 2,
          children: [
            NovelRoundButton(symbol: 'chevron.backward', fallback: CupertinoIcons.chevron_back, label: context.l10n.novelsReaderBack, onPressed: onBack),
            Flexible(
              child: Padding(
                padding: const EdgeInsets.only(right: 12),
                child: Text(
                  model.chapterLine,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: IosType.footnote.semibold.copyWith(color: _white),
                ),
              ),
            ),
          ],
        ),
      );
}

/// The read-aloud panel: the voice, how far the chapter is, speed, the previous and next sentence, play or pause and
/// the sleep timer. The page behind it follows the spoken sentence (the reader highlights it).
class NovelReadAloudPanel extends StatelessWidget {
  const NovelReadAloudPanel({super.key, required this.model, required this.voiceName, required this.onSpeedVoice});
  final NovelReaderModel model;

  /// The chosen voice's name; empty for the system voice.
  final String voiceName;
  final VoidCallback onSpeedVoice;

  /// The sleep timer's menu (iOS `Section("Sleep timer")`): the choices (the set one checked, a second tap clears it)
  /// and Off while one is set.
  static List<YorinMenuEntry> sleepEntries(NovelSleepTimer timer, {L10n? l10n}) {
    final t = l10n ?? currentL10n();
    return [
        YorinMenuHeader(t.novelsReaderSleepTimer),
        for (final option in NovelSleepTimer.choices)
          YorinMenuAction(
            label: option.titleIn(t),
            selected: timer.option == option,
            onTap: () => timer.set(timer.option == option ? null : option),
          ),
        if (timer.option != null) YorinMenuAction(label: t.commonOff, destructive: true, onTap: () => timer.set(null)),
      ];
  }

  /// "6 min left" for the chapter, empty when unknown.
  static String timeLine(int? minutesLeft) =>
      minutesLeft == null ? '' : NovelReadingMath.timeLeftLabel(minutesLeft.toDouble());

  @override
  Widget build(BuildContext context) {
    final speaker = model.speaker;
    final accent = context.novelsAccent;
    final onAccent = context.novelsOnAccent;
    final muted = _white.withValues(alpha: 0.72);
    final playing = speaker.state == NovelSpeakerState.playing;
    final progress = model.progression.clamp(0.0, 1.0);
    final sentence = speaker.current?.text;
    final timerOn = model.sleepTimer.option != null;
    Widget control(String symbol, IconData fallback, String label, VoidCallback onTap) => Semantics(
          button: true,
          label: label,
          excludeSemantics: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: SizedBox(width: 44, height: 44, child: Center(child: NovelBarSymbol(symbol, fallback: fallback, size: 20))),
          ),
        );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Semantics(
        container: true,
        label: context.l10n.novelsReaderReadAloud,
        child: ReaderBar(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 10,
            children: [
              Row(
                children: [
                  NovelBarSymbol('speaker.wave.2', fallback: CupertinoIcons.speaker_2, size: 12, color: accent),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      voiceName.isEmpty ? context.l10n.novelsReaderReadingAloud : context.l10n.novelsReaderReadingAloudVoice(voiceName),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: IosType.caption.copyWith(color: muted),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(timeLine(model.minutesLeft), maxLines: 1, style: IosType.caption.tabular.copyWith(color: muted)),
                ],
              ),
              Semantics(
                label: context.l10n.novelsReaderProgressInChapter,
                value: context.l10n.novelsReaderPercent((model.progression * 100).toInt()),
                child: Container(
                  height: 4,
                  alignment: Alignment.centerLeft,
                  decoration: BoxDecoration(color: _white.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(2)),
                  child: FractionallySizedBox(
                    widthFactor: progress,
                    child: Container(decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(2))),
                  ),
                ),
              ),
              if (sentence != null)
                ExcludeSemantics(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(sentence, maxLines: 2, overflow: TextOverflow.ellipsis, style: IosType.footnote.copyWith(color: _white.withValues(alpha: 0.85))),
                  ),
                )
              else if (speaker.waitingForSentences)
                Align(alignment: Alignment.centerLeft, child: Text(context.l10n.novelsReaderReadingAloudEllipsis, style: IosType.footnote.copyWith(color: muted))),
              Row(
                children: [
                  Semantics(
                    button: true,
                    label: context.l10n.novelsReaderSpeedAndVoice,
                    value: context.l10n.novelsReaderRateTimes(NovelReaderBarsText.rate(model.settings.ttsRate)),
                    excludeSemantics: true,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: onSpeedVoice,
                      child: Container(
                        constraints: const BoxConstraints(minWidth: 44, minHeight: 36),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        alignment: Alignment.center,
                        decoration: ShapeDecoration(color: _white.withValues(alpha: 0.14), shape: const StadiumBorder()),
                        child: Text(
                          '${NovelReaderBarsText.rate(model.settings.ttsRate)}×',
                          style: IosType.footnote.semibold.tabular.copyWith(color: _white),
                        ),
                      ),
                    ),
                  ),
                  const Spacer(),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 10,
                    children: [
                      control('backward.end.fill', CupertinoIcons.backward_end_fill, context.l10n.novelsReaderPreviousSentence, () => speaker.skip(-1)),
                      Semantics(
                        button: true,
                        label: playing ? context.l10n.novelsReaderPauseReadingAloud : context.l10n.novelsReaderResumeReadingAloud,
                        excludeSemantics: true,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: speaker.togglePause,
                          child: Container(
                            width: 56,
                            height: 56,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
                            child: NovelBarSymbol(
                              playing ? 'pause.fill' : 'play.fill',
                              fallback: playing ? CupertinoIcons.pause_fill : CupertinoIcons.play_fill,
                              size: 22,
                              color: onAccent,
                            ),
                          ),
                        ),
                      ),
                      control('forward.end.fill', CupertinoIcons.forward_end_fill, context.l10n.novelsReaderNextSentence, () => speaker.skip(1)),
                    ],
                  ),
                  const Spacer(),
                  Builder(
                    builder: (anchor) => Semantics(
                      button: true,
                      label: context.l10n.novelsReaderSleepTimer,
                      excludeSemantics: true,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => showYorinMenu(anchor, sleepEntries(model.sleepTimer, l10n: anchor.l10n), alignEnd: true),
                        child: Container(
                          width: 40,
                          height: 40,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(color: _white.withValues(alpha: 0.14), shape: BoxShape.circle),
                          child: NovelBarSymbol(
                            timerOn ? 'moon.fill' : 'moon',
                            fallback: timerOn ? CupertinoIcons.moon_fill : CupertinoIcons.moon,
                            color: timerOn ? accent : _white,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              Semantics(
                button: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: model.toggleReadAloud,
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 36),
                    width: double.infinity,
                    alignment: Alignment.center,
                    decoration: ShapeDecoration(color: _white.withValues(alpha: 0.1), shape: const StadiumBorder()),
                    child: Text(context.l10n.novelsReaderStopReadingAloud, style: IosType.footnote.semibold.copyWith(color: _white)),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Small texts of the bars.
abstract final class NovelReaderBarsText {
  /// `String(format: "%g", rate)`: 1, 1.25.
  static String rate(double rate) => rate == rate.roundToDouble() ? '${rate.toInt()}' : '$rate';
}
