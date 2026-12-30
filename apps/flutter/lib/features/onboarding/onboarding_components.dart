import 'package:cupertino_ui/cupertino_ui.dart';

import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/palette_extras.dart';
import '../settings/widgets/settings_icon.dart';

/// One step's layout: a big symbol, a title and a sentence, then the step's controls. Scrolls when the text is
/// larger than the screen (iOS `OnboardingPage`).
class OnboardingPage extends StatelessWidget {
  const OnboardingPage({super.key, required this.icon, required this.title, required this.message, required this.children});

  final IconData icon;
  final String title;
  final String message;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return SingleChildScrollView(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
            child: Column(
              children: [
                HeroSymbol(icon: icon),
                const SizedBox(height: 18),
                Semantics(
                  header: true,
                  child: Text(
                    title,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 34, fontWeight: FontWeight.w700, letterSpacing: 0.4, color: palette.onSurface),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 17, letterSpacing: -0.43, color: CupertinoColors.secondaryLabel.resolveFrom(context)),
                ),
                const SizedBox(height: 28),
                ...children,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A big symbol on a disc of the accent colour, bouncing once when it first shows.
class HeroSymbol extends StatelessWidget {
  const HeroSymbol({super.key, required this.icon, this.size = 92});

  final IconData icon;
  final double size;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return ExcludeSemantics(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0.6, end: 1),
        duration: const Duration(milliseconds: 550),
        curve: Curves.elasticOut,
        builder: (context, scale, child) => Transform.scale(scale: scale, child: child),
        child: Container(
          width: size + 24,
          height: size + 24,
          alignment: Alignment.center,
          decoration: BoxDecoration(shape: BoxShape.circle, color: palette.primary.withValues(alpha: 0.18)),
          child: Container(
            width: size,
            height: size,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color.lerp(palette.primary, const Color(0xFFFFFFFF), 0.12)!, palette.primary],
              ),
              boxShadow: [BoxShadow(color: palette.primary.withValues(alpha: 0.35), blurRadius: 16, offset: const Offset(0, 8))],
            ),
            child: Icon(icon, size: size * 0.42, color: palette.onPrimary),
          ),
        ),
      ),
    );
  }
}

enum ChoiceAccessory { none, chevron, checked, unchecked, working }

/// A tappable card with an icon, a title and a line of detail, and a trailing state: a check when it is on, a
/// chevron or a spinner otherwise (iOS `OnboardingChoice`). Shrinks a little while pressed (`PressableCardStyle`).
class OnboardingChoice extends StatefulWidget {
  const OnboardingChoice({
    super.key,
    required this.title,
    required this.detail,
    required this.icon,
    required this.onTap,
    this.color,
    this.accessory = ChoiceAccessory.chevron,
  });

  final String title;
  final String detail;
  final IconData icon;
  final Color? color;
  final ChoiceAccessory accessory;
  final VoidCallback onTap;

  @override
  State<OnboardingChoice> createState() => _OnboardingChoiceState();
}

class _OnboardingChoiceState extends State<OnboardingChoice> {
  bool _pressed = false;

  void _press(bool value) {
    if (_pressed != value) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final dark = YorinTheme.isDark(context);
    final secondary = CupertinoColors.secondaryLabel.resolveFrom(context);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final accessory = widget.accessory;
    final trailing = switch (accessory) {
      ChoiceAccessory.none => const SizedBox.shrink(),
      ChoiceAccessory.chevron => Icon(CupertinoIcons.chevron_forward, size: 15, color: CupertinoColors.tertiaryLabel.resolveFrom(context)),
      ChoiceAccessory.checked => Container(
        width: 26,
        height: 26,
        decoration: BoxDecoration(color: palette.primary, shape: BoxShape.circle),
        alignment: Alignment.center,
        child: Icon(CupertinoIcons.checkmark, size: 15, color: palette.onPrimary),
      ),
      ChoiceAccessory.unchecked => Icon(CupertinoIcons.plus_circle, size: 26, color: palette.primary),
      ChoiceAccessory.working => const CupertinoActivityIndicator(),
    };
    const shape = RoundedSuperellipseBorder(borderRadius: BorderRadius.all(Radius.circular(18)));
    return Semantics(
      button: true,
      selected: accessory == ChoiceAccessory.checked,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _press(true),
        onTapCancel: () => _press(false),
        onTapUp: (_) => _press(false),
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: _pressed && !reduceMotion ? 0.97 : 1,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
          child: AnimatedOpacity(
            opacity: _pressed ? 0.85 : 1,
            duration: const Duration(milliseconds: 200),
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: ShapeDecoration(color: palette.card(dark: dark), shape: shape),
              foregroundDecoration: accessory == ChoiceAccessory.checked
                  ? ShapeDecoration(
                      shape: RoundedSuperellipseBorder(
                        borderRadius: const BorderRadius.all(Radius.circular(18)),
                        side: BorderSide(color: palette.primary, width: 2),
                      ),
                    )
                  : null,
              child: Row(
                children: [
                  SettingsIcon(icon: widget.icon, color: widget.color ?? palette.primary, size: 40),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.title,
                          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, letterSpacing: -0.43, color: palette.onSurface),
                        ),
                        const SizedBox(height: 3),
                        Text(widget.detail, style: TextStyle(fontSize: 15, letterSpacing: -0.23, color: secondary)),
                      ],
                    ),
                  ),
                  trailing,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A short line under a group of cards.
class OnboardingFootnote extends StatelessWidget {
  const OnboardingFootnote(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(8, Spacing.m, 8, 0),
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: TextStyle(fontSize: 13, letterSpacing: -0.08, color: CupertinoColors.secondaryLabel.resolveFrom(context)),
    ),
  );
}

/// A rounded card of rows on the theme's card colour (`themedCard`).
class OnboardingCard extends StatelessWidget {
  const OnboardingCard({super.key, required this.child, this.padding = 12.0, this.radius = 18.0});

  final Widget child;
  final double padding;
  final double radius;

  @override
  Widget build(BuildContext context) => Container(
    padding: EdgeInsets.all(padding),
    decoration: BoxDecoration(
      color: context.palette.card(dark: YorinTheme.isDark(context)),
      borderRadius: BorderRadius.circular(radius),
    ),
    child: child,
  );
}
