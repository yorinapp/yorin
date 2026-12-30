import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../design/theme.dart';
import '../../../design/widgets/palette_extras.dart';
import '../../../l10n/l10n.dart';
import '../../../data/settings/setting_keys.dart' show BoolKey;
import '../../../data/settings/settings_providers.dart' show boolSettingProvider;
import '../../habits/habit_settings.dart' show habitSettingsProvider;
import '../../library/library_modes.dart' show LibraryMode, modeProvider;
import '../../settings/settings_keys.dart' show AppSettingKeys;
import '../../settings/settings_providers.dart';
import '../../settings/widgets/settings_icon.dart';
import '../onboarding_components.dart' show HeroSymbol;
import 'account_showcase.dart';
import 'brand_showcase.dart';
import 'media_showcase.dart';
import 'release_notes.dart';
import '../../../design/date_names.dart';

/// The sheet that shows a release's highlights once after an update (iOS `WhatsNewView`).
class WhatsNewSheet extends ConsumerWidget {
  const WhatsNewSheet({super.key, required this.notes, required this.onDone, this.onSetUp});

  final ReleaseNotes notes;
  final VoidCallback onDone;

  /// The accounts showcase's Set up: closes and opens Settings › Yorin account.
  final VoidCallback? onSetUp;

  /// The top corners of an iOS 26 sheet at the large detent.
  static const _topRadius = 38.0;

  /// The bottom corners, concentric with the display's own (measured ~62pt on the iPhone 17 Pro simulator).
  static const _bottomRadius = 62.0;

  /// iOS 26's large-detent form sheet: it starts just under the status bar, spans the width and keeps rounded
  /// bottom corners that follow the screen's, so it floats rather than ending square at the bottom edge.
  static Future<void> show(BuildContext context, ReleaseNotes notes) => showCupertinoModalPopup<void>(
    context: context,
    builder: (context) {
      final media = MediaQuery.of(context);
      final host = Navigator.of(context, rootNavigator: true).context;
      final top = media.padding.top;
      // On a phone with square screen corners (no bottom inset) the sheet's bottom stays square, as on iOS.
      final bottom = media.padding.bottom > 0 ? _bottomRadius : 0.0;
      return Align(
        alignment: Alignment.bottomCenter,
        child: SizedBox(
          height: media.size.height - top,
          child: ClipRRect(
            borderRadius: BorderRadius.vertical(
              top: const Radius.circular(_topRadius),
              bottom: Radius.circular(bottom),
            ),
            child: MediaQuery.removePadding(
              context: context,
              removeTop: true,
              child: WhatsNewSheet(
                notes: notes,
                onDone: () => Navigator.of(context).pop(),
                onSetUp: () {
                  Navigator.of(context).pop();
                  unawaited(AccountSettingsLink.open(host));
                },
              ),
            ),
          ),
        ),
      );
    },
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // `switch notes.showcase`: the paged showcases, else the plain list.
    final showcase = switch (notes.showcase) {
      ReleaseShowcase.media => MediaShowcaseView(notes: notes, onDone: onDone),
      ReleaseShowcase.brand => BrandShowcaseView(notes: notes, onDone: onDone),
      ReleaseShowcase.accounts => AccountShowcaseView(notes: notes, onDone: onDone, onSetUp: onSetUp ?? onDone),
      null => null,
    };
    if (showcase != null) return showcase;
    final palette = context.palette;
    final dark = YorinTheme.isDark(context);
    final info = ref.watch(appInfoProvider);
    final secondary = CupertinoColors.secondaryLabel.resolveFrom(context);
    return ColoredBox(
      color: palette.background,
      // The sheet sits below the status bar, so only the home indicator's inset applies (SwiftUI's sheet content).
      child: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 520 + 40),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 28, 20, 16),
                      child: Column(
                        children: [
                          // The header: the hero symbol, the large title, the release's title and its month.
                          const HeroSymbol(icon: CupertinoIcons.sparkles),
                          const SizedBox(height: 10),
                          Semantics(
                            header: true,
                            child: Text(
                              context.l10n.coreWhatsNewIn(info.name),
                              textAlign: TextAlign.center,
                              // `.largeTitle.weight(.bold)`: SF Pro Display at 34pt, whose optical size is narrower than Text's.
                              style: TextStyle(
                                fontFamily: 'CupertinoSystemDisplay',
                                fontSize: 34,
                                fontWeight: FontWeight.w700,
                                fontVariations: [FontVariation('opsz', 34), FontVariation('wght', 700)],
                                letterSpacing: 0.38,
                                color: palette.onSurface,
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            notes.title,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontFamily: 'CupertinoSystemDisplay',
                              fontSize: 20,
                              fontWeight: FontWeight.w500,
                              fontVariations: [FontVariation('opsz', 20), FontVariation('wght', 500)],
                              letterSpacing: -0.45,
                              color: secondary,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            monthYear(context.l10n, DateTime(notes.year, notes.month)),
                            style: TextStyle(fontSize: 13, letterSpacing: -0.08, color: CupertinoColors.tertiaryLabel.resolveFrom(context)),
                          ),
                          const SizedBox(height: 24),
                          for (final (i, h) in notes.highlights.indexed) ...[
                            if (i > 0) const SizedBox(height: 10),
                            _Reveal(
                              delay: Duration(milliseconds: 50 * i),
                              child: Container(
                                padding: const EdgeInsets.all(12),
                                decoration: ShapeDecoration(
                                  color: palette.card(dark: dark),
                                  shape: const RoundedSuperellipseBorder(borderRadius: BorderRadius.all(Radius.circular(18))),
                                ),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    SettingsIcon(
                                      icon: h.icon,
                                      color: h.color,
                                      size: 34,
                                      glyph: h.symbol == 'server.rack' ? const _ServerRackGlyph() : null,
                                    ),
                                    const SizedBox(width: 14),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            h.title,
                                            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, letterSpacing: -0.43, color: palette.onSurface),
                                          ),
                                          const SizedBox(height: 3),
                                          Text(h.detail, style: TextStyle(fontSize: 15, letterSpacing: -0.23, color: secondary)),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                          if (notes.switches.isNotEmpty) ...[
                            const SizedBox(height: 24),
                            _Switches(switches: notes.switches),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            // `.borderedProminent`, a capsule, `.controlSize(.large)` with 6pt of extra vertical padding (62pt tall), the
            // headline "Done".
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: CupertinoButton(
                  padding: EdgeInsets.zero,
                  onPressed: onDone,
                  child: Container(
                    height: 62,
                    width: double.infinity,
                    alignment: Alignment.center,
                    decoration: ShapeDecoration(color: palette.primary, shape: const StadiumBorder()),
                    child: Text(
                      context.l10n.commonDone,
                      style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, letterSpacing: -0.43, color: palette.onPrimary),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Turn on or off": the release's switches, each bound to its Settings row (iOS `WhatsNewView.switches`).
class _Switches extends StatelessWidget {
  const _Switches({required this.switches});
  final List<FeatureSwitchKind> switches;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final secondary = CupertinoColors.secondaryLabel.resolveFrom(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 16, bottom: 8),
          child: Text(context.l10n.coreWhatsNewTurnOnOrOff, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, letterSpacing: -0.08, color: secondary)),
        ),
        Container(
          decoration: ShapeDecoration(
            color: palette.card(dark: YorinTheme.isDark(context)),
            shape: const RoundedSuperellipseBorder(borderRadius: BorderRadius.all(Radius.circular(18))),
          ),
          child: Column(children: [
            for (final (i, feature) in switches.indexed) ...[
              if (i > 0) Container(height: 0.5, margin: const EdgeInsets.only(left: 59), color: palette.separator),
              Padding(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10), child: FeatureSwitchRow(feature: feature)),
            ],
          ]),
        ),
        Padding(
          padding: const EdgeInsets.only(left: 16, top: 8),
          child: Text(context.l10n.coreWhatsNewChangeLater, style: TextStyle(fontSize: 13, letterSpacing: -0.08, color: secondary)),
        ),
      ],
    );
  }
}

/// A toggle row for one [FeatureSwitchKind] (iOS `FeatureSwitchRow`), bound to the same storage as its Settings row.
/// The last mode that is on stays on.
class FeatureSwitchRow extends ConsumerWidget {
  const FeatureSwitchRow({super.key, required this.feature});
  final FeatureSwitchKind feature;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final flags = ref.watch(modeProvider.select((s) => s.flags));
    final habits = ref.watch(habitSettingsProvider);
    bool flag(BoolKey key) => ref.watch(boolSettingProvider(key));
    void setFlag(BoolKey key, bool on) => ref.read(boolSettingProvider(key).notifier).set(on);
    final (bool value, ValueChanged<bool> set) = switch (feature) {
      FeatureSwitchKind.seriesScoreAndNotes => (flag(AppSettingKeys.personalRows), (on) => setFlag(AppSettingKeys.personalRows, on)),
      FeatureSwitchKind.moreLikeThis => (flag(AppSettingKeys.suggestions), (on) => setFlag(AppSettingKeys.suggestions, on)),
      FeatureSwitchKind.dailyGoal => (habits.goalEnabled, (on) => ref.read(habitSettingsProvider.notifier).setGoalEnabled(on)),
      FeatureSwitchKind.readerNote => (habits.readerToast, (on) => ref.read(habitSettingsProvider.notifier).setReaderToast(on)),
      FeatureSwitchKind.englishTitles => (flag(AppSettingKeys.englishTitles), (on) => setFlag(AppSettingKeys.englishTitles, on)),
      FeatureSwitchKind.media => (flags.isMediaOn, (on) => ref.read(modeProvider.notifier).setMediaOn(on)),
      FeatureSwitchKind.novels => (flags.isOn(LibraryMode.novels), (on) => ref.read(modeProvider.notifier).setOn(LibraryMode.novels, on)),
    };
    final lastMode = switch (feature) {
      FeatureSwitchKind.media => flags.isMediaOn && flags.settingMedia(on: false) == null,
      FeatureSwitchKind.novels => flags.isOn(LibraryMode.novels) && !flags.canTurnOff(LibraryMode.novels),
      _ => false,
    };
    return MergeSemantics(
      child: Row(children: [
        SettingsIcon(icon: feature.icon, color: feature.color),
        const SizedBox(width: 14),
        Expanded(child: Text(feature.title(context.l10n), style: TextStyle(fontSize: 17, letterSpacing: -0.43, color: palette.onSurface))),
        CupertinoSwitch(value: value, onChanged: lastMode ? null : set),
      ]),
    );
  }
}

/// Fades and lifts a row in once, after [delay] (`.smooth(duration: 0.4).delay(0.05 * index)`); none with reduced
/// motion.
class _Reveal extends StatefulWidget {
  const _Reveal({required this.delay, required this.child});

  final Duration delay;
  final Widget child;

  @override
  State<_Reveal> createState() => _RevealState();
}

class _RevealState extends State<_Reveal> {
  bool _shown = false;

  @override
  void initState() {
    super.initState();
    Future<void>.delayed(widget.delay, () {
      if (mounted) setState(() => _shown = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final shown = _shown || MediaQuery.disableAnimationsOf(context);
    return AnimatedOpacity(
      opacity: shown ? 1 : 0,
      duration: const Duration(milliseconds: 400),
      curve: Curves.easeOut,
      child: AnimatedSlide(
        offset: shown ? Offset.zero : const Offset(0, 0.12),
        duration: const Duration(milliseconds: 400),
        curve: Curves.easeOutCubic,
        child: widget.child,
      ),
    );
  }
}

/// SF Symbol `server.rack` in white, which CupertinoIcons lack: a rounded case split into three bays, each with two
/// status dots on its right.
class _ServerRackGlyph extends StatelessWidget {
  const _ServerRackGlyph();

  @override
  Widget build(BuildContext context) => const CustomPaint(painter: _ServerRackPainter());
}

class _ServerRackPainter extends CustomPainter {
  const _ServerRackPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final stroke = w * 0.085;
    final line = Paint()
      ..color = const Color(0xFFFFFFFF)
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    final dot = Paint()..color = const Color(0xFFFFFFFF);
    final outer = Rect.fromLTRB(w * 0.04, w * 0.12, w * 0.96, w * 0.88).deflate(stroke / 2);
    canvas.drawRRect(RRect.fromRectAndRadius(outer, Radius.circular(w * 0.12)), line);
    final bay = outer.height / 3;
    for (var i = 1; i < 3; i++) {
      final y = outer.top + bay * i;
      canvas.drawLine(Offset(outer.left, y), Offset(outer.right, y), line);
    }
    for (var i = 0; i < 3; i++) {
      final y = outer.top + bay * (i + 0.5);
      for (final x in [0.7, 0.8]) {
        canvas.drawCircle(Offset(w * x, y), w * 0.045, dot);
      }
    }
  }

  @override
  bool shouldRepaint(_ServerRackPainter old) => false;
}
