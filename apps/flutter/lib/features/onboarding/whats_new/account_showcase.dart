/// What's new for the Yorin account (iOS `AccountShowcaseView`, `AccountShowcasePages`): four animated pages (devices
/// in sync, signing in with the phone, friends, where to turn it on), then the release's highlights with a Set up
/// button that opens Settings › Yorin account.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../design/theme.dart';
import '../../../design/widgets/ios_type.dart';
import '../../../design/widgets/palette_extras.dart';
import '../../media_show/discover/media_onboarding.dart' show ShowcasePoster;
import '../../account/account_settings_screen.dart' show AccountSettingsScreen;
import '../../settings/settings_providers.dart' show appInfoProvider;
import '../../settings/widgets/settings_icon.dart';
import 'release_notes.dart';
import 'showcase_frame.dart';
import '../../../design/widgets/yorin_page_route.dart';
import '../../../l10n/l10n.dart';
import '../../../design/date_names.dart';

/// Opens Settings › Yorin account from outside Settings (What's new's Set up button, iOS `AccountSettingsLink`): after
/// the sheet has gone, the Settings tab, then the page pushed on its stack. The shell registers [openInSettingsTab];
/// without it the page is pushed on [fallback]'s navigator.
abstract final class AccountSettingsLink {
  static Future<void> Function()? openInSettingsTab;

  static Future<void> open(BuildContext fallback) async {
    // After the sheet has gone, so the push isn't lost under it.
    await Future<void>.delayed(const Duration(milliseconds: 450));
    final inTab = openInSettingsTab;
    if (inTab != null) return inTab();
    if (!fallback.mounted) return;
    await Navigator.of(fallback).push(
      YorinPageRoute<void>(title: fallback.l10n.coreYorinAccount, builder: (_) => const AccountSettingsScreen()),
    );
  }
}

enum AccountShowcasePage { sync, phone, friends, place, list }

class AccountShowcaseView extends StatelessWidget {
  const AccountShowcaseView({
    super.key,
    required this.notes,
    required this.onDone,
    required this.onSetUp,
    this.initialPage = 0,
  });
  final ReleaseNotes notes;
  final VoidCallback onDone;

  /// Closes the sheet and opens Settings › Yorin account (`AccountSettingsLink.open`).
  final VoidCallback onSetUp;
  final int initialPage;

  static Color tint(AccountShowcasePage page, int tick) => switch (page) {
        AccountShowcasePage.sync => const [ShowcaseColors.blue, ShowcaseColors.indigo, ShowcaseColors.teal][tick % 3],
        AccountShowcasePage.phone => ShowcaseColors.green,
        AccountShowcasePage.friends => ShowcaseColors.pink,
        AccountShowcasePage.place => ShowcaseColors.blue,
        AccountShowcasePage.list => ShowcaseColors.indigo,
      };

  @override
  Widget build(BuildContext context) {
    const pages = AccountShowcasePage.values;
    return ShowcaseFrame(
      pageCount: pages.length,
      initialPage: initialPage,
      onDone: onDone,
      // Skip goes to the highlights rather than closing.
      skipJumpsToEnd: true,
      tint: (i, tick) => tint(pages[i], tick),
      buttonTitle: (i) => pages[i] == AccountShowcasePage.list ? context.l10n.commonDone : context.l10n.coreOnboardingContinue,
      page: (context, i, tick) => switch (pages[i]) {
        AccountShowcasePage.sync => _SyncPage(tick: tick),
        AccountShowcasePage.phone => _PhonePage(tick: tick),
        AccountShowcasePage.friends => _FriendsPage(tick: tick),
        AccountShowcasePage.place => _PlacePage(tick: tick),
        AccountShowcasePage.list => _HighlightsPage(notes: notes, setUp: onSetUp),
      },
    );
  }
}

/// A loop's position from 0 to 1 every [period], for motion that runs continuously (the sync line, the QR scan
/// line). Frozen at [still] with Reduce Motion on (iOS `LoopPhase`).
class _LoopPhase extends StatefulWidget {
  const _LoopPhase({required this.period, required this.builder});
  final Duration period;
  /// Where the loop rests with Reduce Motion on.
  static const still = 0.5;
  final Widget Function(BuildContext context, double phase) builder;

  @override
  State<_LoopPhase> createState() => _LoopPhaseState();
}

class _LoopPhaseState extends State<_LoopPhase> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(vsync: this, duration: widget.period);
  bool _reduce = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (_reduce) {
      _controller.stop();
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _controller,
        builder: (context, _) => widget.builder(context, _reduce ? _LoopPhase.still : _controller.value),
      );
}

const _white = Color(0xFFFFFFFF);

Decoration _card(BuildContext context, double radius) => ShapeDecoration(
      color: context.palette.card(dark: context.isDark),
      shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.all(Radius.circular(radius))),
    );

/// SwiftUI's `Color.gradient`.
LinearGradient _gradient(Color color) {
  final hsl = HSLColor.fromColor(color);
  HSLColor shift(double by) => hsl.withLightness((hsl.lightness + by).clamp(0.0, 1.0));
  return LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [shift(0.06).toColor(), shift(-0.06).toColor()],
  );
}

// Page 1: your library, everywhere.

class _SyncPage extends StatelessWidget {
  const _SyncPage({required this.tick});
  final int tick;

  static const devices = [
    (CupertinoIcons.device_phone_portrait, 'Phone'),
    (CupertinoIcons.device_laptop, 'iPad & computer'),
    (CupertinoIcons.tv, 'TV'),
  ];
  static const synced = [
    (CupertinoIcons.book_fill, 'Library', '248 titles'),
    (CupertinoIcons.bookmark_fill, 'Reading', 'Ch. 112 · page 8'),
    (CupertinoIcons.play_circle_fill, 'Watching', 'S2 · E5 at 14:02'),
  ];

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final tint = ShowcaseTint.of(context);
    return Column(children: [
      const SizedBox(height: 20),
      ExcludeSemantics(
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final (i, device) in devices.indexed) ...[
            _deviceTile(context, device.$1, device.$2, lit: tick % 3 == i),
            if (i < devices.length - 1)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: _SyncWire(offset: i * 0.35),
                ),
              ),
          ],
        ]),
      ),
      const SizedBox(height: 26),
      ExcludeSemantics(
        child: Container(
          decoration: _card(context, 18),
          child: Column(children: [
            for (final (i, row) in synced.indexed) ...[
              if (i > 0) Container(height: 0.5, margin: const EdgeInsets.only(left: 54), color: palette.separator),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                child: Row(children: [
                  Container(
                    width: 28,
                    height: 28,
                    decoration: ShapeDecoration(
                      color: tint,
                      shape: const RoundedSuperellipseBorder(borderRadius: BorderRadius.all(Radius.circular(7))),
                    ),
                    child: Icon(row.$1, size: 14, color: _white),
                  ),
                  const SizedBox(width: 12),
                  Text(row.$2, style: IosType.subheadline.semibold.copyWith(color: palette.onSurface)),
                  const Spacer(),
                  Text(row.$3, style: IosType.subheadline.tabular.copyWith(color: palette.secondaryText)),
                  const SizedBox(width: 8),
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 400),
                    transitionBuilder: (child, a) => ScaleTransition(scale: a, child: child),
                    child: tick % 4 > i
                        ? const Icon(CupertinoIcons.checkmark_circle_fill,
                            key: ValueKey(true), size: 18, color: ShowcaseColors.green)
                        : Icon(CupertinoIcons.arrow_2_circlepath,
                            key: const ValueKey(false), size: 18, color: palette.secondaryText),
                  ),
                ]),
              ),
            ],
          ]),
        ),
      ),
      const SizedBox(height: 26),
      Text('NEW · YORIN ACCOUNT (BETA)', style: IosType.footnote.bold.copyWith(color: tint)),
      const SizedBox(height: 8),
      const ShowcaseHeading(
        title: 'Your library, everywhere',
        detail: 'Sign in with Google or Discord and your library, chapters and episodes stay in step on '
            'your phone, iPad, computer and TV. Pick up exactly where you stopped.',
      ),
    ]);
  }

  Widget _deviceTile(BuildContext context, IconData icon, String label, {required bool lit}) {
    final palette = context.palette;
    final tint = ShowcaseTint.of(context);
    const radius = BorderRadius.all(Radius.circular(20));
    return SizedBox(
      width: 84,
      child: Column(children: [
        AnimatedScale(
          scale: lit ? 1.07 : 1,
          duration: const Duration(milliseconds: 600),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 600),
            width: 74,
            height: 74,
            decoration: ShapeDecoration(
              color: palette.card(dark: context.isDark),
              shape: RoundedSuperellipseBorder(
                borderRadius: radius,
                side: BorderSide(color: lit ? tint : palette.onSurface.withValues(alpha: 0.08), width: 2),
              ),
              shadows: [
                BoxShadow(
                  color: lit ? palette.primary.withValues(alpha: 0.35) : const Color(0x14000000),
                  blurRadius: lit ? 14 : 6,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Icon(icon, size: 30, color: lit ? tint : palette.onSurface),
          ),
        ),
        const SizedBox(height: 8),
        Text(label,
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.visible,
            style: IosType.caption.semibold.copyWith(color: palette.secondaryText)),
      ]),
    );
  }
}

/// A line between two devices with a dot running each way.
class _SyncWire extends StatelessWidget {
  const _SyncWire({required this.offset});
  final double offset;

  @override
  Widget build(BuildContext context) {
    final tint = ShowcaseTint.of(context);
    Widget dot(double opacity) => Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: tint.withValues(alpha: opacity),
            boxShadow: [BoxShadow(color: tint.withValues(alpha: 0.6), blurRadius: 4)],
          ),
        );
    return SizedBox(
      height: 74,
      child: LayoutBuilder(
        builder: (context, box) => _LoopPhase(
          period: const Duration(milliseconds: 1400),
          builder: (context, phase) {
            final forward = (phase + offset) % 1;
            final back = 1 - (phase + offset + 0.5) % 1;
            final span = box.maxWidth - 8;
            return Stack(alignment: Alignment.centerLeft, children: [
              Container(
                height: 3,
                decoration: ShapeDecoration(shape: const StadiumBorder(), color: tint.withValues(alpha: 0.22)),
              ),
              Positioned(left: forward * span, child: dot(1)),
              Positioned(left: back * span, child: dot(0.55)),
            ]);
          },
        ),
      ),
    );
  }
}

// Page 2: sign in with your phone.

class _PhonePage extends StatelessWidget {
  const _PhonePage({required this.tick});
  final int tick;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final approved = tick % 4 == 3;
    Widget pairCode(TextStyle style) => Row(mainAxisSize: MainAxisSize.min, children: [
          for (final (i, digit) in '4143'.split('').indexed) ...[
            if (i > 0) const SizedBox(width: 6),
            Text(digit, style: style),
          ],
        ]);
    return Column(children: [
      const SizedBox(height: 14),
      ExcludeSemantics(
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: const ShapeDecoration(
                color: _white,
                shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.all(Radius.circular(18))),
                shadows: [BoxShadow(color: Color(0x26000000), blurRadius: 12, offset: Offset(0, 6))],
              ),
              child: const SizedBox(width: 132, height: 132, child: _ShowcaseQR()),
            ),
            const SizedBox(height: 10),
            Text('Code on both screens', style: IosType.caption2.copyWith(color: palette.secondaryText)),
            const SizedBox(height: 2),
            pairCode(IosType.title3.bold.tabular.copyWith(color: palette.onSurface)),
          ]),
          const SizedBox(width: 16),
          Container(
            width: 136,
            height: 216,
            padding: const EdgeInsets.all(12),
            decoration: ShapeDecoration(
              color: palette.card(dark: context.isDark),
              shape: RoundedSuperellipseBorder(
                borderRadius: const BorderRadius.all(Radius.circular(26)),
                side: BorderSide(color: palette.onSurface.withValues(alpha: 0.12), width: 2),
              ),
              shadows: const [BoxShadow(color: Color(0x26000000), blurRadius: 14, offset: Offset(0, 8))],
            ),
            child: Column(children: [
              const SizedBox(height: 2),
              Container(
                width: 36,
                height: 4,
                decoration: ShapeDecoration(shape: const StadiumBorder(), color: palette.onSurface.withValues(alpha: 0.15)),
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 34,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 400),
                  child: Icon(
                    approved ? CupertinoIcons.checkmark_circle_fill : CupertinoIcons.tv,
                    key: ValueKey(approved),
                    size: 28,
                    color: approved ? ShowcaseColors.green : palette.onSurface,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 32,
                child: Center(
                  child: Text(
                    approved ? 'Signed in' : 'Sign in Living room TV?',
                    textAlign: TextAlign.center,
                    style: IosType.caption.semibold.copyWith(color: palette.onSurface),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              pairCode(IosType.caption.bold.tabular.copyWith(color: palette.secondaryText)),
              const SizedBox(height: 10),
              AnimatedScale(
                scale: tick % 4 == 2 ? 0.92 : 1,
                duration: const Duration(milliseconds: 600),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 600),
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  alignment: Alignment.center,
                  decoration: ShapeDecoration(
                    shape: const StadiumBorder(),
                    color: approved ? ShowcaseColors.green : palette.primary,
                  ),
                  child: Text(approved ? 'Done' : 'Approve', style: IosType.caption.semibold.copyWith(color: _white)),
                ),
              ),
            ]),
          ),
        ]),
      ),
      const SizedBox(height: 26),
      const ShowcaseHeading(
        title: 'Sign in with your phone',
        detail: 'No passwords to type. Another device shows a QR code: scan it with your camera and approve '
            'it here when the four digits match. Signing this phone in works the same way the other way round.',
        icon: CupertinoIcons.qrcode_viewfinder,
      ),
    ]);
  }
}

/// A fixed QR-looking pattern (not a real code), with a scan line running over it.
class _ShowcaseQR extends StatelessWidget {
  const _ShowcaseQR();

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: LayoutBuilder(
          builder: (context, box) => Stack(children: [
            const Positioned.fill(child: CustomPaint(painter: _QRPainter())),
            _LoopPhase(
              period: const Duration(milliseconds: 2200),
              builder: (context, phase) {
                // Down and back up.
                final position = phase < 0.5 ? phase * 2 : 2 - phase * 2;
                return Positioned(
                  left: 0,
                  right: 0,
                  top: position * (box.maxHeight - 26),
                  height: 26,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          ShowcaseColors.green.withValues(alpha: 0),
                          ShowcaseColors.green.withValues(alpha: 0.45),
                        ],
                      ),
                    ),
                    child: const Align(
                      alignment: Alignment.bottomCenter,
                      child: SizedBox(height: 2, width: double.infinity, child: ColoredBox(color: ShowcaseColors.green)),
                    ),
                  ),
                );
              },
            ),
          ]),
        ),
      );
}

class _QRPainter extends CustomPainter {
  const _QRPainter();

  static const size = 9;

  /// The cells that are on: not a finder, and `(row * 7 + column * 13 + row * column) % 3 == 0`.
  static bool on(int row, int column) {
    final finder = (row < 3 && column < 3) || (row < 3 && column > 5) || (row > 5 && column < 3);
    return !finder && (row * 7 + column * 13 + row * column) % 3 == 0;
  }

  @override
  void paint(Canvas canvas, Size box) {
    final cell = box.width / size;
    final black = Paint()..color = const Color(0xFF000000);
    final white = Paint()..color = _white;
    for (var row = 0; row < size; row++) {
      for (var column = 0; column < size; column++) {
        if (!on(row, column)) continue;
        final rect = Rect.fromLTWH(column * cell, row * cell, cell, cell).deflate(0.6);
        canvas.drawRRect(RRect.fromRectAndRadius(rect, Radius.circular(cell * 0.2)), black);
      }
    }
    for (final origin in const [Offset(0, 0), Offset(6, 0), Offset(0, 6)]) {
      final outer = Rect.fromLTWH(origin.dx * cell, origin.dy * cell, cell * 3, cell * 3).deflate(0.6);
      canvas.drawRRect(RRect.fromRectAndRadius(outer, Radius.circular(cell * 0.5)), black);
      canvas.drawRRect(RRect.fromRectAndRadius(outer.deflate(cell * 0.45), Radius.circular(cell * 0.3)), white);
      canvas.drawRRect(RRect.fromRectAndRadius(outer.deflate(cell * 0.85), Radius.circular(cell * 0.2)), black);
    }
  }

  @override
  bool shouldRepaint(_QRPainter old) => false;
}

// Page 3: friends.

class _FriendsPage extends StatelessWidget {
  const _FriendsPage({required this.tick});
  final int tick;

  static const friends = [('M', ShowcaseColors.pink), ('K', ShowcaseColors.indigo), ('A', ShowcaseColors.orange)];

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final tint = ShowcaseTint.of(context);
    Widget avatar(int index) {
      final friend = friends[index];
      return Positioned(
        left: index * (66.0 - 18),
        top: 6,
        child: AnimatedSlide(
          offset: Offset(0, tick % 3 == index ? -6 / 66 : 0),
          duration: const Duration(milliseconds: 600),
          child: Container(
            width: 66,
            height: 66,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: _gradient(friend.$2),
              border: Border.all(color: palette.background, width: 3),
            ),
            child: Text(friend.$1,
                style: const TextStyle(
                    fontFamily: roundedSystemFontFamily, fontSize: 26, fontWeight: FontWeight.w700, color: _white)),
          ),
        ),
      );
    }

    return Column(children: [
      const SizedBox(height: 18),
      ExcludeSemantics(
        child: SizedBox(
          width: 66 * 3 - 18 * 2,
          height: 72,
          // `.zIndex(3 - index)`: the first avatar on top.
          child: Stack(clipBehavior: Clip.none, children: [avatar(2), avatar(1), avatar(0)]),
        ),
      ),
      const SizedBox(height: 24),
      ExcludeSemantics(
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 190),
          child: Column(children: [
            AnimatedScale(
              scale: tick.isEven ? 1.02 : 1,
              duration: const Duration(milliseconds: 600),
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: ShapeDecoration(
                  color: palette.card(dark: context.isDark),
                  shape: const RoundedSuperellipseBorder(borderRadius: BorderRadius.all(Radius.circular(18))),
                  shadows: const [BoxShadow(color: Color(0x1A000000), blurRadius: 10, offset: Offset(0, 5))],
                ),
                child: Row(children: [
                  const SizedBox(width: 58, child: ShowcasePoster(seed: 'friends-rec')),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Container(
                          width: 7,
                          height: 7,
                          decoration: const BoxDecoration(shape: BoxShape.circle, color: ShowcaseColors.pink),
                        ),
                        const SizedBox(width: 6),
                        Text('Mika recommends', style: IosType.caption.semibold.copyWith(color: palette.secondaryText)),
                      ]),
                      const SizedBox(height: 3),
                      Text('Moonlit Library', style: IosType.headline.copyWith(color: palette.onSurface)),
                      const SizedBox(height: 3),
                      Text('“You\'ll love this one, start with E1.”',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: IosType.subheadline.copyWith(color: palette.secondaryText)),
                    ]),
                  ),
                  Icon(CupertinoIcons.paperplane_fill, size: 17, color: tint),
                ]),
              ),
            ),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 600),
              transitionBuilder: (child, animation) => FadeTransition(
                opacity: animation,
                child: SlideTransition(
                  position: Tween(begin: const Offset(0, -0.5), end: Offset.zero).animate(animation),
                  child: child,
                ),
              ),
              child: tick % 4 >= 2
                  ? Padding(
                      key: const ValueKey('request'),
                      padding: const EdgeInsets.only(top: 10),
                      child: Container(
                        padding: const EdgeInsets.all(10),
                        decoration: _card(context, 16),
                        child: Row(children: [
                          Container(
                            width: 30,
                            height: 30,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(shape: BoxShape.circle, gradient: _gradient(ShowcaseColors.indigo)),
                            child: const Text('K',
                                style: TextStyle(
                                    fontFamily: roundedSystemFontFamily,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: _white)),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text('Kai wants to be friends',
                                style: IosType.subheadline.medium.copyWith(color: palette.onSurface)),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                            decoration: ShapeDecoration(shape: const StadiumBorder(), color: palette.primary),
                            child: Text('Accept', style: IosType.caption.semibold.copyWith(color: _white)),
                          ),
                        ]),
                      ),
                    )
                  : const SizedBox.shrink(key: ValueKey('none')),
            ),
          ]),
        ),
      ),
      const SizedBox(height: 24),
      const ShowcaseHeading(
        title: 'Friends',
        detail: 'Add friends with a short code and recommend titles from any page. What they send waits at '
            'the top of your library. Sharing what you add is off unless you turn it on.',
        icon: CupertinoIcons.person_2_fill,
      ),
    ]);
  }
}

// Page 4: where to turn it on.

class _PlacePage extends StatelessWidget {
  const _PlacePage({required this.tick});
  final int tick;

  @override
  Widget build(BuildContext context) {
    // 0–1: Settings with the row pulsing, 2: the account page, 3–5: switched on with the buttons.
    final phase = tick % 6;
    final settings = phase < 2;
    return Column(children: [
      ExcludeSemantics(
        child: ShowcaseDevice(
          height: 360,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 600),
            layoutBuilder: (current, previous) =>
                Stack(alignment: Alignment.topCenter, children: [...previous, ?current]),
            transitionBuilder: (child, animation) {
              final fromLeading = child.key == const ValueKey('settings');
              return FadeTransition(
                opacity: animation,
                child: SlideTransition(
                  position: Tween(begin: Offset(fromLeading ? -0.3 : 0.3, 0), end: Offset.zero).animate(animation),
                  child: child,
                ),
              );
            },
            child: settings
                ? KeyedSubtree(key: const ValueKey('settings'), child: _settingsList(context, tapping: phase == 1))
                : KeyedSubtree(key: const ValueKey('account'), child: _accountPage(context, on: phase >= 3)),
          ),
        ),
      ),
      const SizedBox(height: 22),
      const ShowcaseHeading(
        title: 'Where to turn it on',
        detail: 'Settings › Yorin account, right at the top. Switch on Yorin account (beta) and sign in. '
            "Friends sit just under it once you're in.",
        icon: CupertinoIcons.gear_solid,
      ),
    ]);
  }

  Widget _settingsList(BuildContext context, {required bool tapping}) {
    final palette = context.palette;
    final tint = ShowcaseTint.of(context);
    Widget mockRow(IconData icon, Color color, String title) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          child: Row(children: [
            SettingsIcon(icon: icon, color: color, size: 24),
            const SizedBox(width: 12),
            Text(title, style: IosType.subheadline.copyWith(color: palette.onSurface)),
          ]),
        );
    Widget divider() => Container(height: 0.5, margin: const EdgeInsets.only(left: 44), color: palette.separator);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Settings', style: IosType.title2.bold.copyWith(color: palette.onSurface)),
      const SizedBox(height: 12),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: ShapeDecoration(
          color: palette.onSurface.withValues(alpha: 0.06),
          shape: const RoundedSuperellipseBorder(borderRadius: BorderRadius.all(Radius.circular(10))),
        ),
        child: Row(children: [
          Icon(CupertinoIcons.search, size: 13, color: palette.secondaryText),
          const SizedBox(width: 6),
          Text('Search settings', style: IosType.footnote.copyWith(color: palette.secondaryText)),
        ]),
      ),
      const SizedBox(height: 12),
      AnimatedScale(
        scale: tapping ? 0.97 : 1,
        duration: const Duration(milliseconds: 600),
        child: Stack(clipBehavior: Clip.none, children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: _card(context, 14),
            child: Row(children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(shape: BoxShape.circle, gradient: _gradient(ShowcaseColors.indigo)),
                child: const Icon(CupertinoIcons.person_fill, size: 24, color: _white),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Yorin account', style: IosType.headline.copyWith(color: palette.onSurface)),
                  const SizedBox(height: 1),
                  Text('Sync your library (beta)', style: IosType.caption.copyWith(color: palette.secondaryText)),
                ]),
              ),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 400),
                child: tapping
                    ? Icon(CupertinoIcons.hand_point_right_fill, key: const ValueKey(true), size: 20, color: tint)
                    : Icon(CupertinoIcons.chevron_right,
                        key: const ValueKey(false),
                        size: 13,
                        color: CupertinoColors.tertiaryLabel.resolveFrom(context)),
              ),
            ]),
          ),
          Positioned(
            left: -3,
            right: -3,
            top: -3,
            bottom: -3,
            child: IgnorePointer(
              child: AnimatedOpacity(
                opacity: tapping ? 1 : 0.55,
                duration: const Duration(milliseconds: 600),
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    shape: RoundedSuperellipseBorder(
                      borderRadius: const BorderRadius.all(Radius.circular(14)),
                      side: BorderSide(color: tint, width: 2),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ]),
      ),
      const SizedBox(height: 12),
      Opacity(
        opacity: 0.55,
        child: Container(
          decoration: _card(context, 14),
          child: Column(children: [
            mockRow(CupertinoIcons.eyeglasses, const Color(0xFF666666), 'Incognito mode'),
            divider(),
            mockRow(CupertinoIcons.play_rectangle_fill, ShowcaseColors.pink, 'Anime, Movies & TV'),
            divider(),
            mockRow(CupertinoIcons.tray_arrow_down_fill, ShowcaseColors.blue, 'Download manager'),
            divider(),
            mockRow(CupertinoIcons.tv, ShowcaseColors.indigo, 'Send to TV'),
          ]),
        ),
      ),
    ]);
  }

  Widget _accountPage(BuildContext context, {required bool on}) {
    final palette = context.palette;
    final tint = ShowcaseTint.of(context);
    Widget signIn(String mark, String title, Color color) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: _card(context, 14),
          child: Row(children: [
            Container(
              width: 22,
              height: 22,
              alignment: Alignment.center,
              decoration: ShapeDecoration(
                color: color,
                shape: const RoundedSuperellipseBorder(borderRadius: BorderRadius.all(Radius.circular(6))),
              ),
              child: Text(mark,
                  style: const TextStyle(
                      fontFamily: roundedSystemFontFamily, fontSize: 13, fontWeight: FontWeight.w700, color: _white)),
            ),
            const SizedBox(width: 10),
            Text(title, style: IosType.subheadline.semibold.copyWith(color: palette.onSurface)),
          ]),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Icon(CupertinoIcons.chevron_left, size: 13, color: tint),
        const SizedBox(width: 2),
        Text('Settings', style: IosType.subheadline.copyWith(color: tint)),
        const Spacer(),
        Text('Yorin account', style: IosType.subheadline.semibold.copyWith(color: tint)),
        const Spacer(),
        // Balances the back button so the title sits in the middle.
        const SizedBox(width: 60),
      ]),
      const SizedBox(height: 12),
      Container(
        padding: const EdgeInsets.all(12),
        decoration: _card(context, 14),
        child: Row(children: [
          const SettingsIcon(icon: CupertinoIcons.person_crop_circle_fill, color: ShowcaseColors.indigo, size: 28),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Yorin account (beta)', style: IosType.subheadline.semibold.copyWith(color: palette.onSurface)),
              const SizedBox(height: 1),
              Text('Cloud backup and sync, friends', style: IosType.caption2.copyWith(color: palette.secondaryText)),
            ]),
          ),
          AnimatedContainer(
            duration: const Duration(milliseconds: 600),
            width: 46,
            height: 28,
            padding: const EdgeInsets.all(2),
            alignment: on ? Alignment.centerRight : Alignment.centerLeft,
            decoration: ShapeDecoration(
              shape: const StadiumBorder(),
              color: on ? ShowcaseColors.green : palette.onSurface.withValues(alpha: 0.15),
            ),
            child: Container(
              width: 24,
              height: 24,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: _white,
                boxShadow: [BoxShadow(color: Color(0x26000000), blurRadius: 2, offset: Offset(0, 1))],
              ),
            ),
          ),
        ]),
      ),
      AnimatedSwitcher(
        duration: const Duration(milliseconds: 600),
        transitionBuilder: (child, animation) => FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: Tween(begin: const Offset(0, -0.2), end: Offset.zero).animate(animation),
            child: child,
          ),
        ),
        child: on
            ? Padding(
                key: const ValueKey('on'),
                padding: const EdgeInsets.only(top: 12),
                child: Column(children: [
                  signIn('G', 'Continue with Google', const Color(0xFF4285F5)),
                  const SizedBox(height: 8),
                  signIn('D', 'Continue with Discord', const Color(0xFF5966F2)),
                  const SizedBox(height: 12),
                  Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Icon(CupertinoIcons.qrcode, size: 13, color: tint),
                    const SizedBox(width: 8),
                    Text('Sign in with another device', style: IosType.caption.semibold.copyWith(color: tint)),
                  ]),
                ]),
              )
            : const SizedBox.shrink(key: ValueKey('off')),
      ),
    ]);
  }
}

// Page 5: the highlights.

/// The release's highlights as the plain What's new list, with the account card and its Set up button.
class _HighlightsPage extends ConsumerStatefulWidget {
  const _HighlightsPage({required this.notes, required this.setUp});
  final ReleaseNotes notes;
  final VoidCallback setUp;

  @override
  ConsumerState<_HighlightsPage> createState() => _HighlightsPageState();
}

class _HighlightsPageState extends ConsumerState<_HighlightsPage> {
  bool _revealed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _revealed = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final tint = ShowcaseTint.of(context);
    final notes = widget.notes;
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final shown = _revealed || reduce;
    return Column(children: [
      const SizedBox(height: 8),
      Icon(CupertinoIcons.sparkles, size: 40, color: tint),
      const SizedBox(height: 8),
      Semantics(
        header: true,
        child: Text(context.l10n.coreWhatsNewIn(ref.watch(appInfoProvider).name),
            textAlign: TextAlign.center, style: ShowcaseType.title.copyWith(color: palette.onSurface)),
      ),
      const SizedBox(height: 8),
      Text(notes.title, style: IosType.title3.medium.copyWith(color: palette.secondaryText)),
      const SizedBox(height: 8),
      Text(
        notes.version == null
            ? monthYear(context.l10n, DateTime(notes.year, notes.month))
            : context.l10n.coreWhatsNewVersionDate(notes.version!, monthYear(context.l10n, DateTime(notes.year, notes.month))),
        style: IosType.footnote.copyWith(color: CupertinoColors.tertiaryLabel.resolveFrom(context)),
      ),
      const SizedBox(height: 22),
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: ShapeDecoration(
            color: palette.card(dark: context.isDark),
            shape: RoundedSuperellipseBorder(
              borderRadius: const BorderRadius.all(Radius.circular(18)),
              side: BorderSide(color: tint.withValues(alpha: 0.35)),
            ),
          ),
          child: Row(children: [
            const SettingsIcon(icon: CupertinoIcons.person_crop_circle_fill, color: ShowcaseColors.indigo, size: 36),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Yorin account (beta)', style: IosType.headline.copyWith(color: palette.onSurface)),
                const SizedBox(height: 2),
                Text('Optional. Tracker logins, add-ons and downloads stay on this device.',
                    style: IosType.footnote.copyWith(color: palette.secondaryText)),
              ]),
            ),
            const SizedBox(width: 8),
            // `.bordered`, a capsule, semibold.
            CupertinoButton(
              padding: EdgeInsets.zero,
              minimumSize: const Size(44, 34),
              onPressed: widget.setUp,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                decoration: ShapeDecoration(shape: const StadiumBorder(), color: tint.withValues(alpha: 0.15)),
                child: Text('Set up', style: IosType.body.semibold.copyWith(color: tint)),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.only(left: 16),
          child: Text('Settings › Yorin account, any time.',
              style: IosType.footnote.copyWith(color: palette.secondaryText)),
        ),
      ]),
      const SizedBox(height: 22),
      for (final (i, h) in notes.highlights.indexed) ...[
        if (i > 0) const SizedBox(height: 10),
        AnimatedOpacity(
          opacity: shown ? 1 : 0,
          duration: Duration(milliseconds: reduce ? 0 : 400 + 50 * i),
          child: AnimatedSlide(
            offset: shown ? Offset.zero : const Offset(0, 0.12),
            duration: Duration(milliseconds: reduce ? 0 : 400 + 50 * i),
            curve: Curves.easeOutCubic,
            child: MergeSemantics(
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: _card(context, 18),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SettingsIcon(icon: h.icon, symbol: h.symbol, color: h.color, size: 34),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(h.title, style: IosType.headline.copyWith(color: palette.onSurface)),
                      const SizedBox(height: 3),
                      Text(h.detail, style: IosType.subheadline.copyWith(color: palette.secondaryText)),
                    ]),
                  ),
                ]),
              ),
            ),
          ),
        ),
      ],
    ]);
  }
}
