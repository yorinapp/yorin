import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../design/theme.dart';
import '../../design/widgets/palette_extras.dart';
import '../../l10n/l10n.dart';
import 'onboarding_pages.dart';
import 'onboarding_state.dart';

enum OnboardingStep { welcome, theme, sources, library, updates, done }

/// The first-run flow (iOS `OnboardingView`): a paged set of steps with Back, Skip and progress dots. Finishing or
/// skipping marks onboarding as completed and removes it.
class OnboardingView extends ConsumerStatefulWidget {
  const OnboardingView({super.key});

  @override
  ConsumerState<OnboardingView> createState() => _OnboardingViewState();
}

class _OnboardingViewState extends ConsumerState<OnboardingView> {
  static const _steps = OnboardingStep.values;
  var _index = 0;
  final _controller = PageController();

  OnboardingStep get _step => _steps[_index];
  bool get _isLast => _index == _steps.length - 1;

  void _go(int to) {
    final target = to.clamp(0, _steps.length - 1);
    setState(() => _index = target);
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.jumpToPage(target);
    } else {
      _controller.animateToPage(target, duration: const Duration(milliseconds: 350), curve: Curves.easeInOut);
    }
  }

  void _finish() => ref.read(onboardingProvider.notifier).finish();

  String get _buttonTitle => switch (_step) {
    OnboardingStep.welcome => context.l10n.coreOnboardingGetStarted,
    OnboardingStep.done => context.l10n.coreOnboardingStartReading,
    _ => context.l10n.coreOnboardingContinue,
  };

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// Steps that can be passed over with Skip (`OnboardingStep.isSkippable`).
  bool get _skippable => switch (_step) {
    OnboardingStep.welcome || OnboardingStep.done => false,
    _ => true,
  };

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final tint = palette.readableAccent(palette.background);
    return Stack(
      children: [
        const Positioned.fill(child: _OnboardingBackground()),
        SafeArea(
          child: Column(
            children: [
              // Back (a bare chevron), the progress dots and Skip, in the accent; Back and Skip stay in place but
              // invisible where they do nothing, so the dots never move.
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: SizedBox(
                  height: 44,
                  child: Row(
                    children: [
                      _BarButton(
                        visible: _index > 0,
                        label: context.l10n.coreBack,
                        onPressed: () => _go(_index - 1),
                        child: Icon(CupertinoIcons.chevron_back, size: 21, color: tint),
                      ),
                      const Spacer(),
                      _ProgressDots(current: _index, count: _steps.length),
                      const Spacer(),
                      _BarButton(
                        visible: _skippable,
                        label: context.l10n.coreOnboardingSkip,
                        onPressed: () => _go(_index + 1),
                        child: Text(context.l10n.coreOnboardingSkip, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w500, letterSpacing: -0.43, color: tint)),
                      ),
                    ],
                  ),
                ),
              ),
              Expanded(
                // A page-style TabView: the steps also follow a swipe.
                child: PageView(
                  controller: _controller,
                  onPageChanged: (page) {
                    if (page != _index) setState(() => _index = page);
                  },
                  children: [
                    WelcomeStep(isCurrent: _step == OnboardingStep.welcome),
                    const ThemeStep(),
                    const SourcesStep(),
                    LibraryStep(startFresh: () => _go(_index + 1)),
                    const UpdatesStep(),
                    const DoneStep(),
                  ],
                ),
              ),
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520 + 48),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(24, 8, 24, 12),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _ProminentButton(
                          color: palette.primary,
                          onPressed: _isLast ? _finish : () => _go(_index + 1),
                          child: Text(
                            _buttonTitle,
                            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, letterSpacing: -0.43, color: palette.onPrimary),
                          ),
                        ),
                        if (_step == OnboardingStep.welcome) ...[
                          const SizedBox(height: 6),
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: _finish,
                            child: Semantics(
                              button: true,
                              hint: context.l10n.coreOnboardingSkipSetupHint,
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                                child: Center(
                                  widthFactor: 1,
                                  child: Text(
                                    context.l10n.coreOnboardingSkipSetup,
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w500,
                                      letterSpacing: -0.23,
                                      color: CupertinoColors.secondaryLabel.resolveFrom(context),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// A 44 pt bar button that keeps its place while hidden.
class _BarButton extends StatelessWidget {
  const _BarButton({required this.visible, required this.label, required this.onPressed, required this.child});

  final bool visible;
  final String label;
  final VoidCallback onPressed;
  final Widget child;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    excluding: !visible,
    child: Semantics(
      button: true,
      label: label,
      child: IgnorePointer(
        ignoring: !visible,
        child: AnimatedOpacity(
          opacity: visible ? 1 : 0,
          duration: const Duration(milliseconds: 200),
          child: CupertinoButton(
            padding: EdgeInsets.zero,
            minimumSize: const Size(44, 44),
            onPressed: onPressed,
            child: ExcludeSemantics(child: child),
          ),
        ),
      ),
    ),
  );
}

/// Dots for the steps, the current one stretched into a capsule in the accent colour.
class _ProgressDots extends StatelessWidget {
  const _ProgressDots({required this.current, required this.count});

  final int current;
  final int count;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Semantics(
      label: context.l10n.coreOnboardingStep(current + 1, count),
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < count; i++) ...[
            if (i > 0) const SizedBox(width: 6),
            AnimatedContainer(
              duration: const Duration(milliseconds: 300),
              curve: Curves.easeOutCubic,
              width: i == current ? 22 : 7,
              height: 7,
              decoration: ShapeDecoration(
                shape: const StadiumBorder(),
                color: i == current ? palette.primary : palette.onSurface.withValues(alpha: i < current ? 0.4 : 0.18),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// `.buttonStyle(.borderedProminent)`, `.controlSize(.large)`, a 14 pt rounded rectangle, the headline title.
class _ProminentButton extends StatefulWidget {
  const _ProminentButton({required this.color, required this.onPressed, required this.child});

  final Color color;
  final VoidCallback onPressed;
  final Widget child;

  @override
  State<_ProminentButton> createState() => _ProminentButtonState();
}

class _ProminentButtonState extends State<_ProminentButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _pressed = true),
      onTapCancel: () => setState(() => _pressed = false),
      onTapUp: (_) => setState(() => _pressed = false),
      onTap: widget.onPressed,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 120),
        opacity: _pressed ? 0.7 : 1,
        child: Container(
          height: 50,
          width: double.infinity,
          alignment: Alignment.center,
          decoration: ShapeDecoration(
            color: widget.color,
            shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(14)),
          ),
          child: widget.child,
        ),
      ),
    ),
  );
}

/// The theme's background with a soft glow of the accent colour at the top.
class _OnboardingBackground extends StatelessWidget {
  const _OnboardingBackground();

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return ExcludeSemantics(
      child: ColoredBox(
        color: palette.background,
        child: Align(
          alignment: Alignment.topCenter,
          child: Transform.translate(
            offset: const Offset(0, -120),
            child: SizedBox(
              height: 520,
              width: double.infinity,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: Alignment.topCenter,
                    radius: 420 / 402, // endRadius 420 over the shorter side of a phone-wide box
                    colors: [palette.primary.withValues(alpha: 0.22), palette.primary.withValues(alpha: 0)],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
