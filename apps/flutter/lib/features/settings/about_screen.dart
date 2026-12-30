import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../design/theme.dart';
import '../../design/widgets/palette_extras.dart';
import '../../design/widgets/yorin_wordmark.dart';
import '../onboarding/onboarding_state.dart';
import '../onboarding/whats_new/whats_new_state.dart';
import 'contributors/contributors_screen.dart';
import 'platform_screens.dart';
import 'settings_providers.dart';
import 'updater/app_update_view.dart';
import 'widgets/settings_group.dart';
import 'widgets/settings_page.dart';
import '../../l10n/l10n.dart';

/// Where the links of About and Help go.
abstract final class AppLinks {
  static final sourceCode = Uri.parse('https://github.com/yorinapp/yorin');
  static final discord = Uri.parse('https://discord.gg/T8rUAeHfu2');
  static final help = Uri.parse('https://yorin.app/#faq');
}

/// Opens [url] in the browser; used by every link of the settings pages. Tests override [linkOpenerProvider].
final linkOpenerProvider = Provider<Future<bool> Function(Uri)>(
  (ref) => (url) => launchUrl(url, mode: LaunchMode.externalApplication),
);

/// A row that opens a link, with the small arrow of iOS `Link` rows. [tinted] draws it as SwiftUI draws a `Link` in a
/// list (About): the title in the accent and the arrow in the accent at tertiary strength.
class SettingsLinkRow extends ConsumerWidget {
  const SettingsLinkRow({
    super.key,
    required this.title,
    required this.icon,
    required this.color,
    required this.url,
    this.tinted = false,
    this.symbol,
  });

  final String title;
  final IconData icon;

  /// The SF Symbol in the icon square (see [SettingsRow.symbol]).
  final String? symbol;
  final Color color;
  final Uri url;
  final bool tinted;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accent = context.palette.readableAccent(settingsCardColor(context));
    return SettingsRow(
      title: title,
      icon: icon,
      symbol: symbol,
      color: color,
      chevron: false,
      titleColor: tinted ? accent : null,
      onTap: () => ref.read(linkOpenerProvider)(url),
      trailing: Icon(
        CupertinoIcons.arrow_up_right,
        size: 13,
        color: tinted ? accent.withValues(alpha: 0.3) : context.palette.secondaryText,
      ),
    );
  }
}

/// J2K's About screen, reduced to what applies here, with the Yorin icon, wordmark and tagline on top (iOS
/// `AboutView`).
class AboutScreen extends ConsumerWidget {
  const AboutScreen({super.key});

  // Measured against the iPhone app: the icon's top 175 pt from the screen top, the first card 419 pt.
  static const double _headerTop = 58;
  static const double _headerBottom = 24;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final info = ref.watch(appInfoProvider);
    // SwiftUI resolves `.foregroundStyle(.primary)` inside a list Button to the button's tint.
    final buttonTint = palette.readableAccent(settingsCardColor(context));
    final l10n = context.l10n;
    return SettingsPage(
      title: l10n.settingsSectionAbout,
      children: [
        // iOS: a clear first List section, a VStack (spacing 10) of the 84-pt icon, the 34-pt wordmark (4 pt more
        // above), the tagline in italic subheadline and the version in footnote, tertiary.
        Padding(
          padding: const EdgeInsets.only(top: _headerTop, bottom: _headerBottom),
          child: Column(
            children: [
              Container(
                width: 84,
                height: 84,
                decoration: const BoxDecoration(
                  boxShadow: [BoxShadow(color: Color(0x26000000), blurRadius: 16, offset: Offset(0, 4))],
                  borderRadius: BorderRadius.all(Radius.circular(84 * 0.225)),
                ),
                child: ClipRSuperellipse(
                  borderRadius: BorderRadius.circular(84 * 0.225),
                  child: Image.asset('assets/icons/YorinLogo.png', width: 84, height: 84, fit: BoxFit.cover),
                ),
              ),
              const SizedBox(height: 14),
              Semantics(header: true, child: YorinWordmark(color: palette.onSurface, height: 34, semanticLabel: info.brandName)),
              if (info.name != info.brandName) ...[
                const SizedBox(height: 10),
                Text(info.name, style: TextStyle(fontSize: 17, height: 22 / 17, fontWeight: FontWeight.w600, color: palette.onSurface)),
              ],
              const SizedBox(height: 10),
              Text(
                info.tagline,
                style: TextStyle(fontSize: 15, height: 20 / 15, letterSpacing: -0.23, fontStyle: FontStyle.italic, color: palette.secondaryText),
              ),
              // VStack spacing 10, less the taller lines Flutter gives the italic tagline.
              const SizedBox(height: 6),
              Text(
                l10n.settingsAboutVersion(info.versionWithBuild),
                style: TextStyle(fontSize: 13, height: 18 / 13, letterSpacing: -0.08, color: CupertinoColors.tertiaryLabel.resolveFrom(context)),
              ),
              if (info.nightlyLabel case final label?) ...[
                const SizedBox(height: 10),
                Text(
                  'Nightly $label',
                  style: TextStyle(fontSize: 13, height: 18 / 13, letterSpacing: -0.08, fontWeight: FontWeight.w500, color: palette.secondaryText),
                ),
              ],
            ],
          ),
        ),
        SettingsGroup(
          footer: l10n.settingsAboutFooter,
          children: [
            SettingsLinkRow(
              title: l10n.settingsAboutSourceCode,
              icon: CupertinoIcons.chevron_left_slash_chevron_right,
              symbol: 'chevron.left.forwardslash.chevron.right',
              color: CupertinoColors.systemGrey,
              url: AppLinks.sourceCode,
              tinted: true,
            ),
            SettingsRow(
              title: l10n.settingsContributorsTitle,
              icon: CupertinoIcons.person_2_fill,
              symbol: 'person.2.fill',
              color: CupertinoColors.systemTeal,
              onTap: () => pushSettingsPage(context, l10n.settingsContributorsTitle, const ContributorsScreen()),
            ),
            SettingsRow(
              title: l10n.settingsLicensesTitle,
              icon: CupertinoIcons.doc_text_fill,
              symbol: 'doc.text.fill',
              color: CupertinoColors.systemGrey,
              onTap: () => pushSettingsPage(context, l10n.settingsLicensesTitle, const OpenSourceLicensesScreen()),
            ),
            SettingsLinkRow(
              title: 'Discord',
              icon: CupertinoIcons.bubble_left_bubble_right_fill,
              symbol: 'bubble.left.and.bubble.right.fill',
              color: CupertinoColors.systemIndigo,
              url: AppLinks.discord,
              tinted: true,
            ),
            SettingsLinkRow(
              title: l10n.settingsHelp,
              icon: CupertinoIcons.question,
              symbol: 'questionmark',
              color: CupertinoColors.systemBlue,
              url: AppLinks.help,
              tinted: true,
            ),
            if (info.isNightly)
              SettingsLinkRow(
                title: l10n.settingsAboutReportNightlyBug,
                icon: CupertinoIcons.ant_fill,
                symbol: 'ladybug.fill',
                color: CupertinoColors.systemOrange,
                url: AppInfo.nightlyBugReport,
                tinted: true,
              ),
          ],
        ),
        const AppUpdateSettingsSection(),
        SettingsGroup(
          children: [
            SettingsRow(
              title: l10n.settingsAboutWhatsNew,
              icon: CupertinoIcons.gift_fill,
              symbol: 'gift.fill',
              color: CupertinoColors.systemPink,
              chevron: false,
              titleColor: buttonTint,
              onTap: () => ref.read(whatsNewProvider.notifier).present(),
            ),
            SettingsRow(
              title: l10n.settingsAboutShowWelcomeAgain,
              icon: CupertinoIcons.sparkles,
              symbol: 'sparkles',
              color: CupertinoColors.systemOrange,
              chevron: false,
              titleColor: buttonTint,
              onTap: () => ref.read(onboardingProvider.notifier).present(),
            ),
          ],
        ),
      ],
    );
  }
}
