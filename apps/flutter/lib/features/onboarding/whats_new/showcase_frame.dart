/// The paged "What's new" showcases' shared parts (iOS `MediaShowcaseView`, `BrandShowcaseView`,
/// `AccountShowcaseView`): the top bar with Skip, the pages, the dots and the main button, the 1.6 s loop every page
/// animates on, and the drifting colour backdrop, heading, device frame and mock video they draw with.
library;

import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:cupertino_ui/cupertino_ui.dart';

import '../../../design/haptics.dart';
import '../../../design/theme.dart';
import '../../../design/widgets/ios_type.dart';
import '../../media_show/media_widgets.dart' show MediaPlaceholderBox;
import '../../../l10n/l10n.dart';

/// SwiftUI's system colours, as the showcases tint with them.
abstract final class ShowcaseColors {
  static const pink = Color(0xFFFF2D55);
  static const purple = Color(0xFFAF52DE);
  static const orange = Color(0xFFFF9500);
  static const teal = Color(0xFF30B0C7);
  static const indigo = Color(0xFF5856D6);
  static const blue = Color(0xFF007AFF);
  static const green = Color(0xFF34C759);
  static const red = Color(0xFFFF3B30);
  static const gray = Color(0xFF8E8E93);
}

abstract final class ShowcaseType {
  /// `.title.weight(.bold)`.
  static const title = TextStyle(fontSize: 28, fontWeight: FontWeight.w700, letterSpacing: 0.36);

  /// `.largeTitle.weight(.heavy)`.
  static const largeHeavy = TextStyle(fontSize: 34, fontWeight: FontWeight.w800, letterSpacing: 0.4);
}

/// The tint the pages draw `.tint` with.
class ShowcaseTint extends InheritedWidget {
  const ShowcaseTint({super.key, required this.color, required super.child});
  final Color color;

  static Color of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ShowcaseTint>()?.color ?? context.palette.primary;

  @override
  bool updateShouldNotify(ShowcaseTint old) => old.color != color;
}

/// The skeleton every showcase shares.
class ShowcaseFrame extends StatefulWidget {
  const ShowcaseFrame({
    super.key,
    required this.pageCount,
    required this.page,
    required this.onDone,
    this.onFinish,
    required this.buttonTitle,
    this.tint,
    this.skipJumpsToEnd = false,
    this.initialPage = 0,
  });

  final int pageCount;

  /// Builds page [index] at loop step [tick].
  final Widget Function(BuildContext context, int index, int tick) page;

  /// The button's title on page [index] ("Continue", then "Done" or "Start watching").
  final String Function(int index) buttonTitle;

  /// The last page's button, and Skip unless [skipJumpsToEnd].
  final VoidCallback onDone;

  /// The last page's button when it does more than close (Start watching).
  final VoidCallback? onFinish;

  /// The backdrop's tint for a page and step; null draws the plain background (the brand showcase).
  final Color Function(int index, int tick)? tint;

  /// Skip goes to the last page instead of closing (the accounts showcase).
  final bool skipJumpsToEnd;

  /// Screenshots: `-uitest-whatsnew-page N` opens on page N.
  final int initialPage;

  @override
  State<ShowcaseFrame> createState() => _ShowcaseFrameState();
}

class _ShowcaseFrameState extends State<ShowcaseFrame> {
  late final PageController _controller = PageController(initialPage: widget.initialPage);
  late int _page = widget.initialPage;

  /// Drives every page's loop; stays 0 with Reduce Motion on.
  int _tick = 0;
  Timer? _timer;
  bool? _reduceMotion;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduce == _reduceMotion) return;
    _reduceMotion = reduce;
    _timer?.cancel();
    if (reduce) {
      _tick = 0;
      _timer = null;
    } else {
      _timer = Timer.periodic(const Duration(milliseconds: 1600), (_) => setState(() => _tick++));
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  bool get _last => _page == widget.pageCount - 1;

  void _go(int page) {
    final reduce = _reduceMotion ?? false;
    if (reduce) {
      _controller.jumpToPage(page);
    } else {
      unawaited(_controller.animateToPage(page, duration: const Duration(milliseconds: 450), curve: Curves.easeInOut));
    }
  }

  void _advance() => _last ? (widget.onFinish ?? widget.onDone)() : _go(_page + 1);

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final tintOf = widget.tint;
    final tint = tintOf == null ? palette.primary : tintOf(_page, _tick);
    final body = SafeArea(
      top: false,
      child: Column(children: [
        _topBar(context),
        Expanded(
          child: PageView.builder(
            controller: _controller,
            itemCount: widget.pageCount,
            onPageChanged: (i) {
              setState(() => _page = i);
              // `.onChange(of: page) { Haptics.play(.selection) }`.
              Haptics.play(HapticEvent.selection);
            },
            itemBuilder: (context, i) => SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 8),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: widget.page(context, i, _tick),
                ),
              ),
            ),
          ),
        ),
        _bottomBar(context),
      ]),
    );
    return ShowcaseTint(
      color: tint,
      child: ColoredBox(
        color: palette.background,
        child: tintOf == null
            ? body
            : Stack(children: [Positioned.fill(child: ShowcaseBackdrop(tint: tint, tick: _tick)), body]),
      ),
    );
  }

  Widget _topBar(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
      child: SizedBox(
        height: 30,
        child: Row(children: [
          Icon(CupertinoIcons.sparkles, size: 14, color: palette.secondaryText),
          const SizedBox(width: 5),
          Text(context.l10n.coreWhatsNew, style: IosType.footnote.semibold.copyWith(color: palette.secondaryText)),
          const Spacer(),
          if (!_last)
            CupertinoButton(
              padding: EdgeInsets.zero,
              minimumSize: const Size(44, 30),
              onPressed: widget.skipJumpsToEnd ? () => _go(widget.pageCount - 1) : widget.onDone,
              child: Text(context.l10n.coreOnboardingSkip, style: IosType.subheadline.semibold.copyWith(color: palette.primary)),
            ),
        ]),
      ),
    );
  }

  Widget _bottomBar(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Semantics(
          label: context.l10n.corePageOf(_page + 1, widget.pageCount),
          excludeSemantics: true,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            for (var i = 0; i < widget.pageCount; i++) ...[
              if (i > 0) const SizedBox(width: 7),
              AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                curve: Curves.easeOut,
                width: i == _page ? 22 : 7,
                height: 7,
                decoration: ShapeDecoration(
                  shape: const StadiumBorder(),
                  color: i == _page ? palette.primary : palette.onSurface.withValues(alpha: 0.18),
                ),
              ),
            ],
          ]),
        ),
        const SizedBox(height: 14),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: CupertinoButton(
            padding: EdgeInsets.zero,
            onPressed: _advance,
            child: Container(
              height: 62,
              width: double.infinity,
              alignment: Alignment.center,
              decoration: ShapeDecoration(color: palette.primary, shape: const StadiumBorder()),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 250),
                child: Text(
                  widget.buttonTitle(_page),
                  key: ValueKey(widget.buttonTitle(_page)),
                  style: IosType.headline.copyWith(color: palette.onPrimary),
                ),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}

/// Soft blurred colour blobs that drift and take the page's tint (iOS `ShowcaseBackdrop`).
class ShowcaseBackdrop extends StatelessWidget {
  const ShowcaseBackdrop({super.key, required this.tint, required this.tick});
  final Color tint;
  final int tick;

  Widget _blob(Color color, double size, double sigma, Offset offset) => TweenAnimationBuilder<Offset>(
        tween: Tween(end: offset),
        duration: const Duration(milliseconds: 1400),
        curve: Curves.easeInOut,
        builder: (context, value, child) => Transform.translate(offset: value, child: child),
        child: ImageFiltered(
          imageFilter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma, tileMode: TileMode.decal),
          child: TweenAnimationBuilder<Color?>(
            tween: ColorTween(end: color),
            duration: const Duration(milliseconds: 800),
            builder: (context, value, _) => Container(
              width: size,
              height: size,
              decoration: BoxDecoration(shape: BoxShape.circle, color: value),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final even = tick.isEven;
    return IgnorePointer(
      child: ClipRect(
        child: OverflowBox(
          maxWidth: double.infinity,
          maxHeight: double.infinity,
          child: Stack(alignment: Alignment.center, children: [
            _blob(tint.withValues(alpha: 0.35), 340, 45, Offset(even ? -120 : -60, -260)),
            _blob(tint.withValues(alpha: 0.22), 280, 40, Offset(even ? 140 : 90, 40)),
          ]),
        ),
      ),
    );
  }
}

/// A page's headline and body (iOS `ShowcaseHeading`), with an optional symbol in the tint.
class ShowcaseHeading extends StatelessWidget {
  const ShowcaseHeading({super.key, required this.title, required this.detail, this.icon});
  final String title;
  final String detail;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      if (icon != null) ...[
        Icon(icon, size: 24, color: ShowcaseTint.of(context)),
        const SizedBox(height: 8),
      ],
      Semantics(
        header: true,
        child: Text(title, textAlign: TextAlign.center, style: ShowcaseType.title.copyWith(color: palette.onSurface)),
      ),
      const SizedBox(height: 8),
      Text(detail, textAlign: TextAlign.center, style: IosType.body.copyWith(color: palette.secondaryText)),
    ]);
  }
}

/// A rounded "phone screen" frame for mock screens (iOS `ShowcaseDevice`).
class ShowcaseDevice extends StatelessWidget {
  const ShowcaseDevice({super.key, required this.height, required this.child});
  final double height;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    const radius = BorderRadius.all(Radius.circular(28));
    return Container(
      height: height,
      decoration: ShapeDecoration(
        color: palette.background.withValues(alpha: 0.85),
        shape: RoundedSuperellipseBorder(
          borderRadius: radius,
          side: BorderSide(color: palette.onSurface.withValues(alpha: 0.1)),
        ),
        shadows: const [BoxShadow(color: Color(0x2E000000), blurRadius: 18, offset: Offset(0, 10))],
      ),
      child: ClipRSuperellipse(
        borderRadius: radius,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Align(alignment: Alignment.topCenter, child: child),
        ),
      ),
    );
  }
}

/// A 16:9 mock video with content laid over it (iOS `ShowcaseVideo`).
class ShowcaseVideo extends StatelessWidget {
  const ShowcaseVideo({super.key, required this.seed, required this.child});
  final String seed;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    const radius = BorderRadius.all(Radius.circular(18));
    return DecoratedBox(
      decoration: const ShapeDecoration(
        shape: RoundedSuperellipseBorder(borderRadius: radius),
        shadows: [BoxShadow(color: Color(0x40000000), blurRadius: 16, offset: Offset(0, 8))],
      ),
      child: ClipRSuperellipse(
        borderRadius: radius,
        child: AspectRatio(
          aspectRatio: 16 / 9,
          child: Stack(fit: StackFit.expand, children: [
            MediaPlaceholderBox(seed: seed),
            const ColoredBox(color: Color(0x40000000)),
            child,
          ]),
        ),
      ),
    );
  }
}

/// A switch between loop steps: the new content fades and scales in (`.transition(.scale(0.8).combined(with:
/// .opacity))` and friends).
class ShowcaseSwitcher extends StatelessWidget {
  const ShowcaseSwitcher({super.key, required this.child, this.scale = 0.8});
  final Widget child;
  final double scale;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
        duration: const Duration(milliseconds: 600),
        switchInCurve: Curves.easeInOut,
        switchOutCurve: Curves.easeInOut,
        transitionBuilder: (child, animation) => FadeTransition(
          opacity: animation,
          child: ScaleTransition(scale: Tween<double>(begin: scale, end: 1).animate(animation), child: child),
        ),
        child: child,
      );
}
