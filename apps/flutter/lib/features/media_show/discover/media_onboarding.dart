/// The first-run sheet for Anime and Movies & TV and the mode-chip tip (ports of `MediaOnboarding`,
/// `MediaOnboardingSheet`).
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../app/debug_seeds.dart' show debugSeedLaunch;
import '../../../design/theme.dart';
import '../../../design/haptics.dart';
import '../../../design/widgets/ios_type.dart';
import '../../../design/widgets/page_sheet.dart';
import '../../../design/widgets/routed_stack.dart';
import '../../account/widgets/account_widgets.dart' show isPadIdiom;
import '../../library/library_modes.dart';
import '../../../data/settings/settings_providers.dart' show settingsStoreProvider;
import '../../library/library_chrome.dart' show modeIcon, modeSymbol;
import '../../../design/widgets/sf_symbol.dart';
import '../media_widgets.dart' show MediaPlaceholderBox;
import '../../sources/sources_catalog.dart' show SourcesTab;
import '../../sources/sources_settings_screen.dart' show SourcesSettingsScreen;
import '../../tracking/library_tracking/library_tracking_screen.dart' show openLibraryTracking;
import '../../onboarding/onboarding_state.dart' show launchFlagsProvider;
import 'discover_layout.dart';
import '../../../l10n/l10n.dart';

/// When the sheet and the tip show (`MediaOnboardingRules`).
class MediaOnboardingRules {
  const MediaOnboardingRules({
    this.featureEnabled = true,
    required this.mode,
    required this.onboarded,
    this.coachShown = false,
    this.welcomeHidden = true,
    this.whatsNewShowing = false,
    this.sheetShowing = false,
    this.isTesting = false,
  });

  final bool featureEnabled;
  final LibraryMode mode;
  final bool onboarded;
  final bool coachShown;
  final bool welcomeHidden;
  final bool whatsNewShowing;
  final bool sheetShowing;

  /// UI tests never see the sheet or the tip.
  final bool isTesting;

  bool get showsSheet =>
      featureEnabled && mode.isMedia && !onboarded && welcomeHidden && !whatsNewShowing && !isTesting;

  bool get showsCoach =>
      featureEnabled &&
      !coachShown &&
      welcomeHidden &&
      !whatsNewShowing &&
      !sheetShowing &&
      !isTesting &&
      (!mode.isMedia || onboarded);
}

enum MediaOnboardingAction { skip, getSources, trackLibrary, startWatching }

/// Wraps the app's tabs: after a moment, shows the sheet for a media mode that wasn't introduced yet, else the tip
/// on the mode chip.
class MediaOnboardingHost extends ConsumerStatefulWidget {
  const MediaOnboardingHost({
    super.key,
    required this.child,
    this.welcomeHidden = true,
    this.whatsNewShowing = false,
    this.onGetSources,
    this.onTrackLibrary,
    this.onStartWatching,
  });

  final Widget child;

  /// False while the app's welcome flow is on screen.
  final bool welcomeHidden;
  final bool whatsNewShowing;

  /// Opens Settings > Sources for the mode; defaults to a sheet with its own stack (`RoutedStack {
  /// SettingsSourcesPage(jump:, showsDone: true) }`).
  final void Function(LibraryMode mode)? onGetSources;

  /// Selects the Library tab and pushes Track your library on it (`MediaTabSwitch.request(.library)`, then
  /// `Route.trackLibrary(nil)`); the shell passes it.
  final VoidCallback? onTrackLibrary;

  /// Selects the Browse tab without touching its stack (`MediaTabSwitch.request(.browse)`); the shell passes it.
  final VoidCallback? onStartWatching;

  /// A tab was selected. iOS's tip overlays the whole root view, tab bar included, and its catcher absorbs every
  /// tap, so the user cannot leave the tab while it shows; here the tab bar is UIKit's, above Flutter, so a tab tap
  /// gets through and dismisses the tip instead of leaving it over another tab.
  static void tabSelected(BuildContext context) =>
      context.findAncestorStateOfType<_MediaOnboardingHostState>()?.dismissCoachIfShown();

  @override
  ConsumerState<MediaOnboardingHost> createState() => _MediaOnboardingHostState();
}

class _MediaOnboardingHostState extends ConsumerState<MediaOnboardingHost> {
  /// The forced sheet shows once per launch.
  static bool _forcedShown = false;

  Timer? _timer;
  bool _sheet = false;
  bool _coach = false;

  @override
  void initState() {
    super.initState();
    _schedule();
  }

  @override
  void didUpdateWidget(MediaOnboardingHost old) {
    super.didUpdateWidget(old);
    if (old.welcomeHidden != widget.welcomeHidden || old.whatsNewShowing != widget.whatsNewShowing) _schedule();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  /// `.task(id: trigger)`: the mode, the feature switch, What's new and the welcome screens. A change cancels the
  /// pending check and starts a new one.
  void _schedule() {
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 600), _evaluate);
  }

  void _evaluate() {
    if (!mounted) return;
    final modes = ref.read(modeProvider);
    final prefs = ref.read(discoverPrefsProvider);
    final launch = ref.read(launchFlagsProvider);
    final rules = MediaOnboardingRules(
      featureEnabled: modes.flags.media,
      mode: modes.mode,
      onboarded: prefs.onboarded,
      coachShown: prefs.chipCoachShown,
      welcomeHidden: widget.welcomeHidden,
      whatsNewShowing: widget.whatsNewShowing,
      sheetShowing: _sheet,
      // iOS `Onboarding.Launch.current.isTesting`: every `-uitest` launch, here every seeded launch too.
      isTesting: launch.testing || debugSeedLaunch,
    );
    // `-show-media-onboarding` shows the sheet once per launch; `-show-mode-coach` the tip.
    final forcedNow = launch.forceMediaOnboarding && !_forcedShown;
    if (!_sheet && (forcedNow || rules.showsSheet)) {
      _forcedShown = true;
      unawaited(_showSheet(modes.mode.isMedia ? modes.mode : LibraryMode.anime));
    } else if ((rules.showsCoach || (launch.forceModeCoach && !_sheet)) && !_coach) {
      setState(() => _coach = true);
    }
  }

  Future<void> _showSheet(LibraryMode mode) async {
    _sheet = true;
    // `.sheet` with `formSheetSizing()`: the large page sheet on iPhone.
    final action = await showPageSheet<MediaOnboardingAction>(context, (_) => MediaOnboardingSheet(mode: mode));
    _sheet = false;
    await ref.read(discoverPrefsProvider.notifier).setOnboarded(true);
    if (!mounted) return;
    switch (action) {
      case MediaOnboardingAction.getSources:
        if (widget.onGetSources != null) {
          widget.onGetSources!(mode);
        } else {
          // After the onboarding sheet has gone.
          await Future<void>.delayed(const Duration(milliseconds: 450));
          if (mounted) unawaited(_showSources(mode));
        }
      case MediaOnboardingAction.trackLibrary:
        if (widget.onTrackLibrary != null) {
          widget.onTrackLibrary!();
        } else {
          context.go(Routes.library);
          await Future<void>.delayed(const Duration(milliseconds: 300));
          if (mounted) openLibraryTracking(context);
        }
      case MediaOnboardingAction.startWatching:
        await ref.read(discoverPrefsProvider.notifier).setBrowseSegment(0);
        if (!mounted) break;
        if (widget.onStartWatching != null) {
          widget.onStartWatching!();
        } else {
          context.go(Routes.browse);
        }
      case MediaOnboardingAction.skip || null:
        break;
    }
    _evaluate();
  }

  /// Settings › Sources in a sheet of its own, at the mode's section (Anime, or Movies & TV's add-ons).
  Future<void> _showSources(LibraryMode mode) => RoutedStack.showSheet<void>(
    context,
    (_) => SourcesSettingsScreen(
      jump: mode == LibraryMode.moviesTV ? SourcesTab.moviesTV : SourcesTab.anime,
      showsDone: true,
    ),
  );

  void dismissCoachIfShown() {
    if (_coach) _dismissCoach();
  }

  void _dismissCoach() {
    unawaited(ref.read(discoverPrefsProvider.notifier).setChipCoachShown(true));
    setState(() => _coach = false);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(modeProvider.select((s) => (s.mode, s.flags.media)), (previous, next) {
      if (previous?.$1 != next.$1) dismissCoachIfShown();
      if (previous != next) _schedule();
    });
    return _body();
  }

  Widget _body() => Stack(children: [
        widget.child,
        // `!AdaptiveLayout.isPadRegular(sizeClass)`: not on an iPad at regular width.
        if (_coach && !_padRegular(context)) Positioned.fill(child: ModeChipCoach(onDismiss: _dismissCoach)),
      ]);
}

/// An iPad at the regular horizontal size class (full screen or the wider side of a split).
bool _padRegular(BuildContext context) => isPadIdiom(context) && MediaQuery.sizeOf(context).width >= 600;

/// "Switch modes here" under the mode chip.
class ModeChipCoach extends ConsumerWidget {
  const ModeChipCoach({super.key, required this.onDismiss});
  final VoidCallback onDismiss;

  /// iOS `modesTip`: Manga always, Anime and Movies & TV when the media feature is on, Books when novels are on;
  /// hidden modes still count (the feature switches, not Settings › Modes).
  static String tip({required bool media, required bool novels, L10n? l10n}) {
    final t = l10n ?? currentL10n();
    final names = [
      t.mediaModeManga,
      if (media) ...[t.mediaModeAnime, t.mediaModeMoviesTv],
      if (novels) t.mediaModeBooks,
    ];
    final list = names.length > 1 ? t.mediaListAnd(names.sublist(0, names.length - 1).join(', '), names.last) : names.first;
    return t.mediaTapToMoveBetween(list);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final top = MediaQuery.paddingOf(context).top;
    final dark = const Color(0xE0000000);
    ref.watch(modeProvider);
    final store = ref.watch(settingsStoreProvider).value;
    final modesTip = tip(
      media: store?.get(ModeSettingKeys.mediaEnabled) ?? true,
      novels: store?.get(ModeSettingKeys.novelsEnabled) ?? false,
      l10n: context.l10n,
    );
    // iOS: `Color.black.opacity(0.001).onTapGesture(dismiss)` under the bubble absorbs a tap anywhere, and only the
    // bubble is an accessibility element.
    return Stack(children: [
      Positioned.fill(
        child: ExcludeSemantics(
          child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: onDismiss),
        ),
      ),
      Padding(
        padding: EdgeInsets.only(left: 12, top: top + 50),
        child: Align(
          alignment: Alignment.topLeft,
          child: Semantics(
            container: true,
            button: true,
            label: context.l10n.mediaSwitchModesHereLabel(modesTip),
            hint: context.l10n.mediaDismissesTip,
            identifier: 'media.coach',
            excludeSemantics: true,
            onTap: onDismiss,
            child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onDismiss,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(
              padding: const EdgeInsets.only(left: 34),
              child: CustomPaint(size: const Size(18, 9), painter: _TrianglePainter(dark)),
            ),
            Container(
              constraints: const BoxConstraints(maxWidth: 280),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              decoration: BoxDecoration(color: dark, borderRadius: BorderRadius.circular(14)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(context.l10n.mediaSwitchModesHere,
                    style: IosType.subheadline.semibold.copyWith(color: const Color(0xFFFFFFFF), decoration: TextDecoration.none)),
                const SizedBox(height: 3),
                Text(modesTip,
                    style: IosType.footnote.copyWith(color: const Color(0xD9FFFFFF), decoration: TextDecoration.none)),
              ]),
            ),
          ]),
          ),
          ),
        ),
      ),
    ]);
  }
}

class _TrianglePainter extends CustomPainter {
  const _TrianglePainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(size.width / 2, 0)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_TrianglePainter old) => old.color != color;
}

enum _Page { modes, sources, lists, ready }

/// `ShowcaseModes.mode(tick)`: cycles through every mode (`MediaMode.allCases`: Manga, Anime, Movies & TV, Books).
abstract final class ShowcaseModes {
  static const all = [LibraryMode.manga, LibraryMode.anime, LibraryMode.moviesTV, LibraryMode.novels];
  static LibraryMode mode(int tick) => all[tick % all.length];
}

/// A poster-shaped gradient card with a mode glyph (iOS `ShowcasePoster`): the seeded placeholder, 2:3, a continuous
/// 12-point corner and a white 0.15 hairline, with an optional heavy caption at the bottom.
class ShowcasePoster extends StatelessWidget {
  const ShowcasePoster({super.key, required this.seed, this.icon = CupertinoIcons.play_fill, this.label});
  final String seed;
  final IconData icon;
  final String? label;

  static const radius = 12.0;

  @override
  Widget build(BuildContext context) => AspectRatio(
        aspectRatio: 2 / 3,
        child: Container(
          foregroundDecoration: ShapeDecoration(
            shape: RoundedSuperellipseBorder(
              borderRadius: BorderRadius.circular(radius),
              side: const BorderSide(color: Color(0x26FFFFFF)),
            ),
          ),
          child: ClipRSuperellipse(
            borderRadius: BorderRadius.circular(radius),
            child: Stack(fit: StackFit.expand, children: [
              MediaPlaceholderBox(seed: seed, icon: icon),
              if (label != null)
                Align(
                  alignment: Alignment.bottomLeft,
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Text(label!,
                        style: IosType.caption.copyWith(
                            fontWeight: FontWeight.w900, color: const Color(0xFFFFFFFF), decoration: TextDecoration.none)),
                  ),
                ),
            ]),
          ),
        ),
      );
}

/// The ready page's stage (`readyStage`): three [ShowcasePoster]s 92 wide, overlapping by 24, fanned 8° apart, the
/// middle one on top.
class ShowcaseReadyStack extends StatelessWidget {
  const ShowcaseReadyStack({super.key, required this.tick});
  final int tick;

  static const width = 92.0;
  static const overlap = 24.0;

  Widget _card(int index) => Positioned(
        left: index * (width - overlap),
        top: 0,
        width: width,
        child: Transform.rotate(
          angle: (index - 1) * 8 * math.pi / 180,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(ShowcasePoster.radius),
              boxShadow: const [BoxShadow(color: Color(0x4D000000), blurRadius: 10, offset: Offset(0, 6))],
            ),
            child: ShowcasePoster(seed: 'ready-${index + tick % 3}'),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => SizedBox(
        width: width * 3 - overlap * 2,
        height: width * 3 / 2,
        // `.zIndex(index == 1 ? 1 : 0)`: the sides first, the middle card last.
        child: Stack(clipBehavior: Clip.none, children: [_card(0), _card(2), _card(1)]),
      );
}

class MediaOnboardingSheet extends ConsumerStatefulWidget {
  const MediaOnboardingSheet({super.key, required this.mode});
  final LibraryMode mode;

  @override
  ConsumerState<MediaOnboardingSheet> createState() => _MediaOnboardingSheetState();
}

class _MediaOnboardingSheetState extends ConsumerState<MediaOnboardingSheet> {
  final _controller = PageController();
  _Page _page = _Page.modes;
  int _tick = 0;
  Timer? _timer;

  bool? _reduceMotion;

  /// `.task(id: reduceMotion)`: the 1.6 s tick runs only without reduce motion.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduce == _reduceMotion) return;
    _reduceMotion = reduce;
    _timer?.cancel();
    _timer = reduce ? null : Timer.periodic(const Duration(milliseconds: 1600), (_) => setState(() => _tick++));
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _finish(MediaOnboardingAction action) => Navigator.of(context).pop(action);

  void _next() {
    if (_page.index + 1 < _Page.values.length) {
      unawaited(_controller.nextPage(duration: const Duration(milliseconds: 300), curve: Curves.easeInOut));
    } else {
      _finish(MediaOnboardingAction.startWatching);
    }
  }

  String _title(_Page p) => switch (p) {
        _Page.modes => context.l10n.mediaOnboardingModesTitle,
        _Page.sources => context.l10n.mediaOnboardingSourcesTitle,
        _Page.lists => context.l10n.mediaOnboardingListsTitle,
        _Page.ready => context.l10n.mediaOnboardingReadyTitle,
      };

  String _detail(_Page p) => switch (p) {
        _Page.modes => context.l10n.mediaOnboardingModesDetail,
        _Page.sources => widget.mode == LibraryMode.moviesTV
            ? context.l10n.mediaOnboardingSourcesMovies
            : context.l10n.mediaOnboardingSourcesAnime,
        _Page.lists => context.l10n.mediaOnboardingListsDetail,
        _Page.ready => context.l10n.mediaOnboardingReadyDetail,
      };

  (String, MediaOnboardingAction)? _action(_Page p) => switch (p) {
        _Page.sources => (context.l10n.mediaGetSources, MediaOnboardingAction.getSources),
        _Page.lists => (context.l10n.mediaTrackYourLibrary, MediaOnboardingAction.trackLibrary),
        _ => null,
      };

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    // The page sheet's content: a paged `TabView`, the bottom bar, and `.presentationDragIndicator(.visible)`.
    return ColoredBox(
      color: palette.background,
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.only(top: 5),
          child: Container(
            width: 36,
            height: 5,
            decoration: BoxDecoration(color: palette.onSurface.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(3)),
          ),
        ),
        Expanded(
          child: PageView(
            controller: _controller,
            onPageChanged: (i) {
              setState(() => _page = _Page.values[i]);
              // `.onChange(of: page) { Haptics.play(.selection) }`.
              Haptics.play(HapticEvent.selection);
            },
            children: [for (final p in _Page.values) _content(context, p)],
          ),
        ),
        _bottomBar(context),
      ]),
    );
  }

  Widget _content(BuildContext context, _Page page) {
    final palette = context.palette;
    final action = _action(page);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(22, 22, 22, 0),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Column(children: [
        SizedBox(height: 280, child: _stage(page)),
        const SizedBox(height: 24),
        Text(_title(page),
            textAlign: TextAlign.center,
            style: IosType.title2.copyWith(fontWeight: FontWeight.w700, color: palette.onSurface, decoration: TextDecoration.none)),
        const SizedBox(height: 10),
        Text(_detail(page),
            textAlign: TextAlign.center,
            style: IosType.body.copyWith(color: palette.secondaryText, decoration: TextDecoration.none)),
        if (action != null) ...[
          const SizedBox(height: 24),
          CupertinoButton(
            color: palette.primary.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(30),
            onPressed: () => _finish(action.$2),
            child: Text(action.$1, style: IosType.body.semibold.copyWith(color: palette.primary)),
          ),
        ],
          ]),
        ),
      ),
    );
  }

  Widget _stage(_Page page) {
    final colors = switch (page) {
      _Page.modes => const [Color(0xFF121729), Color(0xFFAF52DE)],
      _Page.sources => const [Color(0xFF0D1F29), Color(0xFF30B0C7)],
      _Page.lists => const [Color(0xFF0F142E), Color(0xFF007AFF)],
      _Page.ready => const [Color(0xFF240F1F), Color(0xFFFF2D55)],
    };
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: colors),
      ),
      child: Center(child: _stageContent(page)),
    );
  }

  Widget _stageContent(_Page page) {
    const white = Color(0xFFFFFFFF);
    switch (page) {
      case _Page.modes:
        // `ShowcaseModes.mode(tick)`: every mode, Books included, with its symbol (`.symbolEffect(.replace)`) and
        // its name (`.interpolate`).
        final shown = ShowcaseModes.mode(_tick);
        const switchDuration = Duration(milliseconds: 600);
        return AnimatedSize(
          duration: switchDuration,
          curve: Curves.easeInOut,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
            decoration: ShapeDecoration(
              color: const Color(0x24FFFFFF),
              shape: StadiumBorder(side: BorderSide(color: white.withValues(alpha: 0.3))),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              AnimatedSwitcher(
                duration: switchDuration,
                transitionBuilder: (child, animation) => ScaleTransition(
                  scale: Tween<double>(begin: 0.6, end: 1).animate(animation),
                  child: FadeTransition(opacity: animation, child: child),
                ),
                child: SfSymbol(
                  modeSymbol(shown),
                  key: ValueKey(shown),
                  size: 20,
                  weight: FontWeight.w600,
                  color: white,
                  fallback: modeIcon(shown),
                ),
              ),
              const SizedBox(width: 8),
              AnimatedSwitcher(
                duration: switchDuration,
                child: Text(shown.title,
                    key: ValueKey(shown),
                    style: IosType.title3.semibold.copyWith(color: white, decoration: TextDecoration.none)),
              ),
              const SizedBox(width: 8),
              const Icon(CupertinoIcons.chevron_down, size: 12, color: white),
            ]),
          ),
        );
      case _Page.sources:
        return Row(mainAxisSize: MainAxisSize.min, children: [
          for (var i = 0; i < 3; i++)
            AnimatedScale(
              duration: const Duration(milliseconds: 500),
              scale: i == _tick % 3 ? 1.1 : 1,
              child: Container(
                width: 64,
                height: 64,
                margin: const EdgeInsets.symmetric(horizontal: 7),
                decoration: BoxDecoration(
                  color: white.withValues(alpha: i == _tick % 3 ? 0.3 : 0.14),
                  borderRadius: BorderRadius.circular(14),
                ),
                // iOS `puzzlepiece.extension.fill` / `play.tv.fill` at `.title2`.
                child: Center(
                  child: SfSymbol(
                    widget.mode == LibraryMode.moviesTV ? 'puzzlepiece.extension.fill' : 'play.tv.fill',
                    size: IosType.title2.fontSize!,
                    color: white,
                    fallback: widget.mode == LibraryMode.moviesTV ? CupertinoIcons.square_grid_2x2_fill : CupertinoIcons.tv_fill,
                  ),
                ),
              ),
            ),
        ]);
      case _Page.lists:
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 36),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            for (final name in const ['AniList', 'MyAnimeList'])
              Container(
                margin: const EdgeInsets.symmetric(vertical: 6),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: BoxDecoration(color: white.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(14)),
                child: Row(children: [
                  const Icon(CupertinoIcons.checkmark_circle_fill, color: Color(0xFF34C759), size: 20),
                  const SizedBox(width: 8),
                  // SwiftUI truncates a name that does not fit rather than overflowing (large text sizes).
                  Expanded(
                    child: Text(name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: IosType.body.semibold.copyWith(color: white, decoration: TextDecoration.none)),
                  ),
                  Text(_tick.isEven ? context.l10n.mediaSynced : context.l10n.mediaImporting,
                      style: IosType.footnote.copyWith(color: white.withValues(alpha: 0.8), decoration: TextDecoration.none)),
                ]),
              ),
          ]),
        );
      case _Page.ready:
        return ShowcaseReadyStack(tick: _tick);
    }
  }

  Widget _bottomBar(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: EdgeInsets.fromLTRB(24, 8, 24, 16 + MediaQuery.paddingOf(context).bottom),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Semantics(
          label: context.l10n.mediaPageOf(_page.index + 1, _Page.values.length),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (final dot in _Page.values)
              AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                margin: const EdgeInsets.symmetric(horizontal: 3.5),
                width: dot == _page ? 22 : 7,
                height: 7,
                decoration: BoxDecoration(
                  color: dot == _page ? palette.primary : palette.onSurface.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
          ]),
        ),
        const SizedBox(height: 16),
        Row(children: [
          if (_page != _Page.ready)
            CupertinoButton(
              padding: EdgeInsets.zero,
              onPressed: () => _finish(MediaOnboardingAction.skip),
              child: Text(context.l10n.mediaSkip, style: IosType.body.semibold.copyWith(color: palette.primary)),
            ),
          const Spacer(),
          CupertinoButton(
            color: palette.primary,
            borderRadius: BorderRadius.circular(30),
            padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 12),
            onPressed: _next,
            child: Text(_page == _Page.ready ? context.l10n.mediaStartWatching : context.l10n.mediaNext,
                style: IosType.headline.copyWith(color: palette.onPrimary)),
          ),
        ]),
      ]),
    );
  }
}
