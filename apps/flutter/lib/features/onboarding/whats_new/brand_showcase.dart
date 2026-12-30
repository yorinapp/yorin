/// "Shiori is now Yorin" (iOS `BrandShowcaseView`): two pages, the new name and icon, then what stays the same. No
/// backdrop and no feature switch.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../design/theme.dart';
import '../../../design/tokens.dart';
import '../../../design/widgets/ios_type.dart';
import '../../../design/widgets/palette_extras.dart';
import '../../../design/widgets/yorin_wordmark.dart';
import '../../settings/app_icon.dart' show AppIconOption;
import '../../settings/settings_providers.dart' show appInfoProvider;
import '../../settings/widgets/settings_icon.dart';
import '../onboarding_pages.dart' show WelcomeIcon;
import 'release_notes.dart';
import 'showcase_frame.dart';
import '../../../l10n/l10n.dart';

enum BrandShowcasePage { name, same }

class BrandShowcaseView extends StatelessWidget {
  const BrandShowcaseView({super.key, required this.notes, required this.onDone, this.initialPage = 0});
  final ReleaseNotes notes;
  final VoidCallback onDone;
  final int initialPage;

  @override
  Widget build(BuildContext context) => ShowcaseFrame(
        pageCount: BrandShowcasePage.values.length,
        initialPage: initialPage,
        onDone: onDone,
        buttonTitle: (i) =>
            BrandShowcasePage.values[i] == BrandShowcasePage.same ? context.l10n.commonDone : context.l10n.coreOnboardingContinue,
        page: (context, i, _) => switch (BrandShowcasePage.values[i]) {
          BrandShowcasePage.name => _NamePage(title: notes.title),
          BrandShowcasePage.same => const _SamePage(),
        },
      );
}

/// Page one: the icon floating in a night sky over a soft glow, the wordmark, how to say it, and the tagline.
class _NamePage extends ConsumerStatefulWidget {
  const _NamePage({required this.title});
  final String title;

  @override
  ConsumerState<_NamePage> createState() => _NamePageState();
}

class _NamePageState extends ConsumerState<_NamePage> with SingleTickerProviderStateMixin {
  /// `.easeInOut(duration: 2.6).repeatForever(autoreverses: true)`; still with reduce motion.
  late final AnimationController _float = AnimationController(vsync: this, duration: const Duration(milliseconds: 2600));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduce) {
      _float
        ..stop()
        ..value = 0;
    } else if (!_float.isAnimating) {
      _float.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _float.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final info = ref.watch(appInfoProvider);
    final palette = context.palette;
    return Column(children: [
      const SizedBox(height: 8),
      Semantics(
        label: '${info.brandName}, ${info.pronunciation}',
        excludeSemantics: true,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 22),
          decoration: const ShapeDecoration(
            shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.all(Radius.circular(28))),
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [YorinColors.night, YorinColors.primary, Color(0xFF2A2B6E)],
            ),
          ),
          child: Column(children: [
            SizedBox(
              height: 176,
              child: AnimatedBuilder(
                animation: _float,
                builder: (context, _) {
                  final t = Curves.easeInOut.transform(_float.value);
                  return Stack(alignment: Alignment.center, children: [
                    Container(
                      width: 184,
                      height: 184,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: RadialGradient(colors: [
                          YorinColors.accent.withValues(alpha: 0.2 + 0.22 * t),
                          YorinColors.accent.withValues(alpha: 0),
                        ]),
                      ),
                    ),
                    Transform.translate(
                      offset: Offset(0, 4 - 8 * t),
                      child: const DecoratedBox(
                        decoration: BoxDecoration(
                          boxShadow: [BoxShadow(color: Color(0x59000000), blurRadius: 16, offset: Offset(0, 8))],
                        ),
                        child: WelcomeIcon(option: AppIconOption.yorin),
                      ),
                    ),
                  ]);
                },
              ),
            ),
            const SizedBox(height: 10),
            const YorinWordmark(color: YorinColors.moon, height: 38),
            const SizedBox(height: 10),
            Text(
              info.pronunciation,
              style: IosType.subheadline.medium.copyWith(
                letterSpacing: 1,
                color: YorinColors.moon.withValues(alpha: 0.7),
              ),
            ),
          ]),
        ),
      ),
      const SizedBox(height: 22),
      ShowcaseHeading(
        title: widget.title,
        detail: 'A new name and a new icon. 夜輪 joins night and ring: everything you read and watch '
            'after dark, in one calm place.',
      ),
      const SizedBox(height: 22),
      Text(
        info.tagline,
        textAlign: TextAlign.center,
        style: IosType.title3.medium.copyWith(fontStyle: FontStyle.italic, color: palette.primary),
      ),
    ]);
  }
}

/// Page two: an update, not a new app; what stays where it was.
class _SamePage extends StatelessWidget {
  const _SamePage();

  static const kept = [
    (CupertinoIcons.book_fill, 'books.vertical.fill', ShowcaseColors.green, 'Your library and reading history'),
    (CupertinoIcons.gear_solid, 'gearshape.fill', ShowcaseColors.gray, 'Settings, categories and themes'),
    (CupertinoIcons.arrow_down_circle_fill, 'arrow.down.circle.fill', ShowcaseColors.blue, 'Downloads and backups'),
    (CupertinoIcons.arrow_2_circlepath, 'arrow.triangle.2.circlepath', ShowcaseColors.orange, 'Trackers and sign-ins'),
  ];

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Column(children: [
      const SizedBox(height: 20),
      ExcludeSemantics(
        child: Container(
          width: 76,
          height: 76,
          decoration: const BoxDecoration(shape: BoxShape.circle, color: YorinColors.primary),
          child: const Icon(CupertinoIcons.checkmark_seal_fill, size: 38, color: YorinColors.accent),
        ),
      ),
      const SizedBox(height: 22),
      const ShowcaseHeading(
        title: 'Same app, nothing to do',
        detail: 'This is an update, not a new app. Everything stays where it was:',
      ),
      const SizedBox(height: 22),
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          decoration: ShapeDecoration(
            color: palette.card(dark: context.isDark),
            shape: const RoundedSuperellipseBorder(borderRadius: BorderRadius.all(Radius.circular(18))),
          ),
          child: Column(children: [
            for (final (i, item) in kept.indexed) ...[
              if (i > 0) Container(height: 0.5, margin: const EdgeInsets.only(left: 58), color: palette.separator),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                child: Row(children: [
                  SettingsIcon(icon: item.$1, symbol: item.$2, color: item.$3),
                  const SizedBox(width: 14),
                  Expanded(child: Text(item.$4, style: IosType.body.copyWith(color: palette.onSurface))),
                ]),
              ),
            ],
          ]),
        ),
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.only(left: 16),
          child: Text('Updates keep arriving in the app, just as before.',
              style: IosType.footnote.copyWith(color: palette.secondaryText)),
        ),
      ]),
    ]);
  }
}
