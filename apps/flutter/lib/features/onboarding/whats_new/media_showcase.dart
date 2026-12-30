/// The showcase "What's new" for Anime, Movies & TV (iOS `MediaShowcaseView`, `MediaShowcasePages`): six animated
/// pages (the modes, the chip switching, the player's gestures, skip intro, sources, and what comes next), with the
/// feature switch on the first page.
library;

import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../design/theme.dart';
import '../../../design/tokens.dart' show Palette;
import '../../../design/widgets/ios_type.dart';
import '../../../design/widgets/palette_extras.dart';
import '../../library/library_chrome.dart' show modeIcon;
import '../../library/library_modes.dart';
import '../../media_show/discover/media_onboarding.dart' show ShowcaseModes, ShowcasePoster;
import '../../media_show/media_widgets.dart' show MediaPlaceholderBox, MediaProgressBar;
import '../../media_sources/media_source_picker.dart' show UnverifiedBadge;
import '../../settings/settings_providers.dart' show appInfoProvider;
import '../../settings/widgets/settings_icon.dart';
import 'release_notes.dart';
import 'showcase_frame.dart';
import 'whats_new_view.dart' show FeatureSwitchRow;
import '../../../l10n/l10n.dart';

enum MediaShowcasePage { hero, modes, player, skip, sources, next }

class MediaShowcaseView extends ConsumerWidget {
  const MediaShowcaseView({super.key, required this.notes, required this.onDone, this.initialPage = 0});
  final ReleaseNotes notes;
  final VoidCallback onDone;
  final int initialPage;

  /// The page's backdrop tint.
  static Color tint(MediaShowcasePage page, int tick, {required Palette palette, required bool dark}) => switch (page) {
        MediaShowcasePage.hero => const [ShowcaseColors.pink, ShowcaseColors.purple, ShowcaseColors.orange][tick % 3],
        MediaShowcasePage.modes => ShowcaseModes.mode(tick).tint(palette, dark: dark),
        MediaShowcasePage.player => ShowcaseColors.purple,
        MediaShowcasePage.skip => ShowcaseColors.orange,
        MediaShowcasePage.sources => ShowcaseColors.teal,
        MediaShowcasePage.next => ShowcaseColors.indigo,
      };

  /// "Continue", then "Start watching" (or "Done" with the feature off) on the last page.
  static String buttonTitle(MediaShowcasePage page, {required bool featureEnabled, L10n? l10n}) {
    final strings = l10n ?? currentL10n();
    if (page != MediaShowcasePage.next) return strings.coreOnboardingContinue;
    return featureEnabled ? strings.coreWhatsNewStartWatching : strings.commonDone;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final dark = context.isDark;
    final enabled = ref.watch(modeProvider.select((s) => s.flags.isMediaOn));
    const pages = MediaShowcasePage.values;
    return ShowcaseFrame(
      pageCount: pages.length,
      initialPage: initialPage,
      tint: (i, tick) => tint(pages[i], tick, palette: palette, dark: dark),
      buttonTitle: (i) => buttonTitle(pages[i], featureEnabled: enabled, l10n: context.l10n),
      onDone: onDone,
      // `advance()` on the last page: Anime when the feature is on, then close. Skip only closes.
      onFinish: () {
        if (enabled) ref.read(modeProvider.notifier).switchTo(LibraryMode.anime);
        onDone();
      },
      page: (context, i, tick) => switch (pages[i]) {
        MediaShowcasePage.hero => _HeroPage(tick: tick, title: notes.title),
        MediaShowcasePage.modes => _ModesPage(tick: tick),
        MediaShowcasePage.player => _PlayerPage(tick: tick),
        MediaShowcasePage.skip => _SkipPage(tick: tick),
        MediaShowcasePage.sources => _SourcesPage(tick: tick),
        MediaShowcasePage.next => _NextPage(tick: tick),
      },
    );
  }
}

/// Page one: the three modes as a poster fan, the title, and the switch.
class _HeroPage extends ConsumerWidget {
  const _HeroPage({required this.tick, required this.title});
  final int tick;
  final String title;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final tint = ShowcaseTint.of(context);
    const modes = [LibraryMode.manga, LibraryMode.anime, LibraryMode.moviesTV];
    Widget poster(int index) {
      final mode = modes[(index + tick) % 3];
      return Transform.translate(
        offset: Offset((index - 1) * 84.0, index == 1 ? -10 : 14),
        child: Transform.rotate(
          angle: (index - 1) * 12 * math.pi / 180,
          child: SizedBox(
            width: 128,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(ShowcasePoster.radius),
                boxShadow: const [BoxShadow(color: Color(0x4D000000), blurRadius: 14, offset: Offset(0, 8))],
              ),
              child: ShowcasePoster(seed: '${mode.rawValue}-hero', icon: modeIcon(mode), label: mode.title),
            ),
          ),
        ),
      );
    }

    return Column(children: [
      const SizedBox(height: 12),
      ExcludeSemantics(
        child: SizedBox(
          height: 230,
          // `.zIndex(index == 1 ? 1 : 0)`.
          child: Stack(alignment: Alignment.center, clipBehavior: Clip.none, children: [poster(0), poster(2), poster(1)]),
        ),
      ),
      const SizedBox(height: 26),
      Text('NEW IN ${ref.watch(appInfoProvider).name.toUpperCase()}', style: IosType.footnote.bold.copyWith(color: tint)),
      const SizedBox(height: 10),
      Semantics(
        header: true,
        child: Text(title, textAlign: TextAlign.center, style: ShowcaseType.largeHeavy.copyWith(color: palette.onSurface)),
      ),
      const SizedBox(height: 10),
      Text(
        'Watch anime, shows and movies right next to your manga. Same app, same look, three modes.',
        textAlign: TextAlign.center,
        style: IosType.body.copyWith(color: palette.secondaryText),
      ),
      const SizedBox(height: 26),
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: ShapeDecoration(
            color: palette.card(dark: context.isDark),
            shape: const RoundedSuperellipseBorder(borderRadius: BorderRadius.all(Radius.circular(18))),
          ),
          child: const FeatureSwitchRow(feature: FeatureSwitchKind.media),
        ),
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.only(left: 16),
          child: Text('Off means nothing changes. You can switch it in Settings any time.',
              style: IosType.footnote.copyWith(color: palette.secondaryText)),
        ),
      ]),
    ]);
  }
}

/// Page two: the mode chip switching, and the library under it changing with it.
class _ModesPage extends StatelessWidget {
  const _ModesPage({required this.tick});
  final int tick;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final dark = context.isDark;
    final mode = ShowcaseModes.mode(tick);
    final modeTint = mode.tint(palette, dark: dark);
    return Column(children: [
      ExcludeSemantics(
        child: ShowcaseDevice(
          height: 400,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 600),
            layoutBuilder: (current, previous) =>
                Stack(alignment: Alignment.topCenter, children: [...previous, ?current]),
            child: Column(
              key: ValueKey(mode),
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  AnimatedScale(
                    scale: tick % 3 == 0 ? 1.06 : 1,
                    duration: const Duration(milliseconds: 600),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: ShapeDecoration(
                        shape: const StadiumBorder(),
                        color: palette.onSurface.withValues(alpha: 0.08),
                      ),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(modeIcon(mode), size: 15, color: modeTint),
                        const SizedBox(width: 5),
                        Text(mode.title, style: IosType.subheadline.semibold.copyWith(color: palette.onSurface)),
                        const SizedBox(width: 5),
                        Icon(CupertinoIcons.chevron_down, size: 10, color: palette.secondaryText),
                      ]),
                    ),
                  ),
                  const Spacer(),
                  Icon(CupertinoIcons.slider_horizontal_3, size: 18, color: palette.secondaryText),
                ]),
                const SizedBox(height: 12),
                Text(mode == LibraryMode.manga ? 'Library' : mode.title,
                    style: IosType.title2.bold.copyWith(color: palette.onSurface)),
                if (mode.isMedia) ...[
                  const SizedBox(height: 12),
                  ClipRSuperellipse(
                    borderRadius: BorderRadius.circular(10),
                    child: AspectRatio(
                      aspectRatio: 16 / 9,
                      child: Stack(fit: StackFit.expand, children: [
                        MediaPlaceholderBox(seed: '${mode.rawValue}-continue'),
                        Align(
                          alignment: Alignment.bottomCenter,
                          child: Padding(
                            padding: const EdgeInsets.all(10),
                            child: MediaProgressBar(value: 0.62, tint: modeTint),
                          ),
                        ),
                      ]),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                GridView.count(
                  crossAxisCount: 3,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  padding: EdgeInsets.zero,
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                  childAspectRatio: 2 / 3,
                  children: [
                    for (var i = 0; i < (mode.isMedia ? 3 : 6); i++)
                      ShowcasePoster(seed: '${mode.rawValue}-$i', icon: modeIcon(mode)),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
      const SizedBox(height: 22),
      const ShowcaseHeading(
        title: 'One chip, three modes',
        detail: 'Manga, Anime and Movies & TV each keep their own library, recents, browse and search. '
            'Tap the chip at the top to switch. On a keyboard: ⌃⌘1, 2, 3.',
        icon: CupertinoIcons.rectangle_stack_badge_person_crop,
      ),
    ]);
  }
}

/// Page three: the player's gestures, played one after another.
class _PlayerPage extends StatelessWidget {
  const _PlayerPage({required this.tick});
  final int tick;

  static const gestures = [
    ('Double-tap to seek', CupertinoIcons.goforward_10),
    ('Swipe for volume', CupertinoIcons.speaker_3_fill),
    ('Hold for 2×', CupertinoIcons.forward_fill),
    ('Pinch to fill', CupertinoIcons.arrow_up_left_arrow_down_right),
  ];

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final tint = ShowcaseTint.of(context);
    final step = tick % gestures.length;
    const white = Color(0xFFFFFFFF);
    final overlay = switch (step) {
      0 => Align(
          alignment: Alignment.centerRight,
          child: Container(
            width: 120,
            height: 120,
            margin: const EdgeInsets.only(right: 10),
            decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0x26FFFFFF)),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              const Icon(CupertinoIcons.goforward_10, size: 28, color: white),
              const SizedBox(height: 4),
              Text('+10 s', style: IosType.caption.bold.copyWith(color: white)),
            ]),
          ),
        ),
      1 => Align(
          alignment: Alignment.centerRight,
          child: Padding(
            padding: const EdgeInsets.only(right: 26),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Icon(CupertinoIcons.speaker_3_fill, size: 17, color: white),
              const SizedBox(height: 8),
              Container(
                width: 6,
                height: 90,
                alignment: Alignment.bottomCenter,
                decoration: ShapeDecoration(shape: const StadiumBorder(), color: white.withValues(alpha: 0.25)),
                child: Container(
                  width: 6,
                  height: 70,
                  decoration: const ShapeDecoration(shape: StadiumBorder(), color: white),
                ),
              ),
              const SizedBox(height: 8),
              Text('140%', style: IosType.caption2.bold.copyWith(color: white)),
            ]),
          ),
        ),
      2 => Align(
          alignment: Alignment.topCenter,
          child: Container(
            margin: const EdgeInsets.only(top: 14),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            decoration: const ShapeDecoration(shape: StadiumBorder(), color: Color(0x40FFFFFF)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(CupertinoIcons.forward_fill, size: 15, color: white),
              const SizedBox(width: 6),
              Text('2×', style: IosType.headline.copyWith(color: white)),
            ]),
          ),
        ),
      _ => const Center(
          child: Icon(CupertinoIcons.arrow_up_left_arrow_down_right, size: 41, color: white),
        ),
    };
    return Column(children: [
      ExcludeSemantics(
        child: ShowcaseVideo(seed: 'player', child: ShowcaseSwitcher(child: KeyedSubtree(key: ValueKey(step), child: overlay))),
      ),
      const SizedBox(height: 22),
      for (final (index, gesture) in gestures.indexed) ...[
        if (index > 0) const SizedBox(height: 8),
        AnimatedContainer(
          duration: const Duration(milliseconds: 600),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: ShapeDecoration(
            shape: const RoundedSuperellipseBorder(borderRadius: BorderRadius.all(Radius.circular(12))),
            color: index == step
                ? ShowcaseColors.purple.withValues(alpha: 0.16)
                : palette.onSurface.withValues(alpha: 0.05),
          ),
          child: Row(children: [
            SizedBox(width: 26, child: Icon(gesture.$2, size: 17, color: palette.onSurface)),
            const SizedBox(width: 12),
            Expanded(child: Text(gesture.$1, style: IosType.subheadline.semibold.copyWith(color: palette.onSurface))),
            AnimatedScale(
              scale: index == step ? 1 : 0,
              duration: const Duration(milliseconds: 300),
              child: Icon(CupertinoIcons.hand_point_right_fill, size: 17, color: tint),
            ),
          ]),
        ),
      ],
      const SizedBox(height: 22),
      const ShowcaseHeading(
        title: 'A player that feels native',
        detail: 'Glass controls like the reader, subtitles from the source, quality and server switching, '
            'and it remembers where you stopped.',
      ),
    ]);
  }
}

/// Page four: the seek bar with its opening marked, the Skip intro pill, then Up next.
class _SkipPage extends StatelessWidget {
  const _SkipPage({required this.tick});
  final int tick;

  @override
  Widget build(BuildContext context) {
    const white = Color(0xFFFFFFFF);
    final phase = tick % 4;
    final position = const [0.08, 0.2, 0.55, 0.97][phase];
    final pill = switch (phase) {
      1 => Container(
          key: const ValueKey('skip'),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: const ShapeDecoration(shape: StadiumBorder(), color: white),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            const Icon(CupertinoIcons.forward_end_fill, size: 14, color: Color(0xFF000000)),
            const SizedBox(width: 6),
            Text('Skip intro', style: IosType.subheadline.semibold.copyWith(color: const Color(0xFF000000))),
          ]),
        ),
      3 => Container(
          key: const ValueKey('next'),
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(color: const Color(0x40FFFFFF), borderRadius: BorderRadius.circular(12)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: const SizedBox(width: 64, height: 36, child: MediaPlaceholderBox(seed: 'next')),
            ),
            const SizedBox(width: 10),
            Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text('Up next in 5', style: IosType.caption.bold.copyWith(color: white)),
              Text('S1·E6', style: IosType.caption2.copyWith(color: white.withValues(alpha: 0.8))),
            ]),
          ]),
        ),
      _ => const SizedBox.shrink(key: ValueKey('none')),
    };
    return Column(children: [
      ExcludeSemantics(
        child: ShowcaseVideo(
          seed: 'skip',
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(children: [
              const Spacer(),
              Align(
                alignment: Alignment.centerRight,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 600),
                  transitionBuilder: (child, animation) => FadeTransition(
                    opacity: animation,
                    child: SlideTransition(
                      position: Tween(begin: const Offset(0.5, 0), end: Offset.zero).animate(animation),
                      child: child,
                    ),
                  ),
                  child: pill,
                ),
              ),
              SizedBox(
                height: 12,
                child: LayoutBuilder(
                  builder: (context, box) {
                    final w = box.maxWidth;
                    Widget bar(double width, Color color, {double left = 0}) => Positioned(
                          left: left,
                          top: 4,
                          child: Container(
                            width: width,
                            height: 4,
                            decoration: ShapeDecoration(shape: const StadiumBorder(), color: color),
                          ),
                        );
                    return TweenAnimationBuilder<double>(
                      tween: Tween(end: position),
                      duration: const Duration(milliseconds: 600),
                      curve: Curves.easeInOut,
                      builder: (context, p, _) => Stack(clipBehavior: Clip.none, children: [
                        bar(w, white.withValues(alpha: 0.3)),
                        bar(w * 0.18, ShowcaseColors.orange.withValues(alpha: 0.9), left: w * 0.1),
                        bar(w * p, white),
                        Positioned(
                          left: w * p - 6,
                          top: 0,
                          child: Container(
                            width: 12,
                            height: 12,
                            decoration: const BoxDecoration(shape: BoxShape.circle, color: white),
                          ),
                        ),
                      ]),
                    );
                  },
                ),
              ),
            ]),
          ),
        ),
      ),
      const SizedBox(height: 22),
      const ShowcaseHeading(
        title: 'Skip the intro. Keep going.',
        detail: 'Openings and endings are marked on the seek bar. Skip them in one tap, and the next '
            'episode lines up on its own.',
        icon: CupertinoIcons.forward_end_alt_fill,
      ),
    ]);
  }
}

enum _ServerState { waiting, trying, failed, playing }

/// Page five: sources from repos, verified or not, sub/dub, and failover finding a stream.
class _SourcesPage extends StatelessWidget {
  const _SourcesPage({required this.tick});
  final int tick;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final failed = tick % 3 >= 1;
    final playing = tick % 3 == 2;
    return Column(children: [
      _sourceCard(context, 'Anime source', 'From a repository you added', verified: true),
      const SizedBox(height: 8),
      _sourceCard(context, 'Another source', 'Same repository', verified: true),
      const SizedBox(height: 8),
      _sourceCard(context, 'Community repo', 'Added by you', verified: false),
      const SizedBox(height: 22),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        _serverPill(context, 'Server 1', failed ? _ServerState.failed : _ServerState.trying),
        const SizedBox(width: 10),
        Icon(CupertinoIcons.arrow_right, size: 17, color: palette.secondaryText),
        const SizedBox(width: 10),
        _serverPill(
          context,
          'Server 2',
          playing ? _ServerState.playing : (failed ? _ServerState.trying : _ServerState.waiting),
        ),
      ]),
      const SizedBox(height: 22),
      Container(
        width: 200,
        padding: const EdgeInsets.all(3),
        decoration: ShapeDecoration(shape: const StadiumBorder(), color: palette.onSurface.withValues(alpha: 0.06)),
        child: Row(children: [
          for (final kind in const ['Sub', 'Dub'])
            Expanded(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 600),
                padding: const EdgeInsets.symmetric(vertical: 8),
                alignment: Alignment.center,
                decoration: ShapeDecoration(
                  shape: const StadiumBorder(),
                  color: (kind == 'Sub') == tick.isEven
                      ? ShowcaseColors.teal.withValues(alpha: 0.25)
                      : const Color(0x00000000),
                ),
                child: Text(kind, style: IosType.subheadline.semibold.copyWith(color: palette.onSurface)),
              ),
            ),
        ]),
      ),
      const SizedBox(height: 22),
      const ShowcaseHeading(
        title: 'Sources you choose',
        detail: 'Install anime sources from repos. Long-press Play to pick a server, flip between sub and '
            'dub, and if a server fails the next one takes over.',
        icon: CupertinoIcons.rectangle_stack_fill,
      ),
    ]);
  }

  Widget _sourceCard(BuildContext context, String name, String detail, {required bool verified}) {
    final palette = context.palette;
    return MergeSemantics(
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: ShapeDecoration(
          shape: const RoundedSuperellipseBorder(borderRadius: BorderRadius.all(Radius.circular(14))),
          color: palette.onSurface.withValues(alpha: 0.05),
        ),
        child: Row(children: [
          // `MediaSourceIcon(url: nil, name:)`: the initial on a pink gradient tile.
          ExcludeSemantics(
            child: Container(
              width: 32,
              height: 32,
              alignment: Alignment.center,
              decoration: ShapeDecoration(
                shape: const RoundedSuperellipseBorder(borderRadius: BorderRadius.all(Radius.circular(8))),
                gradient: _systemGradient(ShowcaseColors.pink),
              ),
              child: Text(name.substring(0, 1), style: IosType.headline.copyWith(color: const Color(0xFFFFFFFF))),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name, style: IosType.subheadline.semibold.copyWith(color: palette.onSurface)),
              const SizedBox(height: 2),
              Text(detail, style: IosType.caption.copyWith(color: palette.secondaryText)),
            ]),
          ),
          if (verified)
            const Icon(CupertinoIcons.checkmark_seal_fill, size: 20, color: ShowcaseColors.teal)
          else
            const UnverifiedBadge(),
        ]),
      ),
    );
  }

  Widget _serverPill(BuildContext context, String title, _ServerState state) {
    final palette = context.palette;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: ShapeDecoration(shape: const StadiumBorder(), color: palette.onSurface.withValues(alpha: 0.06)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        switch (state) {
          _ServerState.waiting => Icon(CupertinoIcons.circle, size: 14, color: palette.secondaryText),
          _ServerState.trying => const CupertinoActivityIndicator(radius: 6),
          _ServerState.failed => const Icon(CupertinoIcons.xmark_circle_fill, size: 14, color: ShowcaseColors.red),
          _ServerState.playing => const Icon(CupertinoIcons.play_circle_fill, size: 14, color: ShowcaseColors.green),
        },
        const SizedBox(width: 6),
        Text(state == _ServerState.playing ? 'Playing' : title,
            style: IosType.caption.semibold.copyWith(color: palette.onSurface)),
      ]),
    );
  }
}

/// Page six: what comes in the next updates.
class _NextPage extends StatelessWidget {
  const _NextPage({required this.tick});
  final int tick;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Column(children: [
      const ShowcaseHeading(
        title: "And there's more coming",
        detail: 'This is the first batch. Next up:',
        icon: CupertinoIcons.sparkles,
      ),
      const SizedBox(height: 18),
      _teaser(
        context,
        'Tracking',
        'AniList, MAL and Kitsu update as you watch, with Undo.',
        CupertinoIcons.arrow_2_circlepath,
        ShowcaseColors.blue,
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: ShapeDecoration(shape: const StadiumBorder(), color: palette.onSurface.withValues(alpha: 0.06)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 20,
              height: 20,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: ShowcaseColors.blue, borderRadius: BorderRadius.circular(5)),
              child: Text('AL',
                  style: IosType.caption2.copyWith(fontWeight: FontWeight.w800, color: const Color(0xFFFFFFFF))),
            ),
            const SizedBox(width: 6),
            Text('Watching · ${5 + tick % 3}/28 · ★8',
                style: IosType.caption.semibold.tabular.copyWith(color: palette.onSurface)),
            const SizedBox(width: 6),
            const Icon(CupertinoIcons.checkmark, size: 11, color: ShowcaseColors.green),
          ]),
        ),
      ),
      const SizedBox(height: 18),
      _teaser(
        context,
        'Discover',
        'Trending, this season and what airs today, with reminders.',
        CupertinoIcons.compass_fill,
        ShowcaseColors.pink,
        Row(mainAxisSize: MainAxisSize.min, children: [
          for (var i = 0; i < 4; i++) ...[
            if (i > 0) const SizedBox(width: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: SizedBox(width: 44, height: 62, child: MediaPlaceholderBox(seed: 'discover-${(i + tick) % 7}')),
            ),
          ],
        ]),
      ),
      const SizedBox(height: 18),
      _teaser(
        context,
        'Stremio add-ons',
        'Shows and movies from the add-ons you paste in.',
        CupertinoIcons.square_grid_2x2_fill,
        ShowcaseColors.orange,
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: ShapeDecoration(
            shape: const StadiumBorder(),
            color: ShowcaseColors.orange.withValues(alpha: 0.15),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(CupertinoIcons.link, size: 12, color: palette.onSurface),
            const SizedBox(width: 5),
            Text('Paste an add-on URL', style: IosType.caption.semibold.copyWith(color: palette.onSurface)),
          ]),
        ),
      ),
    ]);
  }

  Widget _teaser(BuildContext context, String title, String detail, IconData icon, Color color, Widget visual) {
    final palette = context.palette;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: ShapeDecoration(
        shape: const RoundedSuperellipseBorder(borderRadius: BorderRadius.all(Radius.circular(18))),
        color: palette.onSurface.withValues(alpha: 0.05),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SettingsIcon(icon: icon, color: color, size: 34),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: IosType.headline.copyWith(color: palette.onSurface)),
              const SizedBox(height: 2),
              Text(detail, style: IosType.subheadline.copyWith(color: palette.secondaryText)),
            ]),
          ),
        ]),
        const SizedBox(height: 10),
        ExcludeSemantics(child: visual),
      ]),
    );
  }
}

/// SwiftUI's `Color.gradient`.
LinearGradient _systemGradient(Color color) {
  final hsl = HSLColor.fromColor(color);
  HSLColor shift(double by) => hsl.withLightness((hsl.lightness + by).clamp(0.0, 1.0));
  return LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [shift(0.06).toColor(), shift(-0.06).toColor()],
  );
}
