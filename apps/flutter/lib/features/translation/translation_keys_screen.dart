/// Settings › Translation › My AI keys (board tr2-i-keys): the providers with a key first, marked Added (tap to
/// edit), then the others with a short description and an Add pill. Each opens the key editor.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../data/translation/translation_settings.dart';
import '../../domain/translation/providers.dart';
import '../../l10n/l10n.dart';
import '../settings/settings_providers.dart';
import '../settings/widgets/settings_group.dart';
import '../settings/widgets/settings_page.dart';
import 'translation_key_screen.dart';

/// A provider's short name in the list ("Claude", "ChatGPT").
String translationKeyName(L10n l10n, TranslationProvider p) => switch (p.id) {
  'anthropic' => 'Claude',
  'openai' => 'ChatGPT',
  'gemini' => 'Gemini',
  'custom' => l10n.translationKeyOtherName,
  _ => p.name,
};

/// The one line under a provider without a key: who makes it, and a free tier where there is one.
String translationKeyHint(L10n l10n, TranslationProvider p) => switch (p.id) {
  'anthropic' => 'Anthropic',
  'openai' => 'OpenAI',
  'gemini' => l10n.translationKeyGoogleFree,
  'groq' => l10n.translationKeyGroq,
  'openrouter' => l10n.translationKeyOpenRouter,
  'ollama' || 'lmstudio' => l10n.translationKeyLocal,
  'custom' => l10n.translationKeyOther,
  _ => p.freeTier ? l10n.translationKeyFreeTier : p.name,
};

/// The monogram tile's colour: a system colour per provider.
CupertinoDynamicColor _tile(String id) => switch (id) {
  'anthropic' => CupertinoColors.systemOrange,
  'openai' => CupertinoColors.systemTeal,
  'gemini' => CupertinoColors.systemBlue,
  'deepl' => CupertinoColors.systemIndigo,
  'groq' => CupertinoColors.systemRed,
  'openrouter' => CupertinoColors.systemPurple,
  'deepseek' => CupertinoColors.systemCyan,
  'ollama' || 'lmstudio' => CupertinoColors.systemBrown,
  _ => CupertinoColors.systemGrey,
};

/// A provider's logo (assets/providers, Simple Icons 16.41.0, CC0) and brand colour; null keeps the monogram tile
/// (OpenAI, Groq and Other are not in Simple Icons).
(String, Color)? translationProviderLogo(String id) => switch (id) {
  'anthropic' => ('claude', const Color(0xFFD97757)),
  'gemini' => ('googlegemini', const Color(0xFF8E75B2)),
  'deepl' => ('deepl', const Color(0xFF0F2B46)),
  'openrouter' => ('openrouter', const Color(0xFF94A3B8)),
  'deepseek' => ('deepseek', const Color(0xFF5786FE)),
  'ollama' => ('ollama', const Color(0xFF000000)),
  'lmstudio' => ('lmstudio', const Color(0xFF000000)),
  _ => null,
};

/// The logo tile's background: a neutral fill, so the logo keeps its brand colour.
const translationLogoTile = CupertinoColors.systemGrey5;

/// The logo in its brand colour, or the label colour when the brand colour is (nearly) black, so it shows in dark
/// mode.
class TranslationProviderGlyph extends StatelessWidget {
  const TranslationProviderGlyph({super.key, required this.asset, required this.color, this.size = 18});

  final String asset;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final tint = color.computeLuminance() < 0.05 ? CupertinoColors.label.resolveFrom(context) : color;
    return SvgPicture.asset(
      'assets/providers/$asset.svg',
      width: size,
      height: size,
      colorFilter: ColorFilter.mode(tint, BlendMode.srcIn),
      excludeFromSemantics: true,
    );
  }
}

/// The icon square's glyph and colour for a provider: its logo on a neutral tile, else a white monogram on [_tile].
(Widget, Color) translationProviderTile(L10n l10n, TranslationProvider p, {double logoSize = 18, double fontSize = 15}) {
  if (translationProviderLogo(p.id) case (final asset, final color)) {
    return (TranslationProviderGlyph(asset: asset, color: color, size: logoSize), translationLogoTile);
  }
  final name = translationKeyName(l10n, p);
  return (
    Text(
      name == l10n.translationKeyOtherName ? '…' : name.substring(0, 1),
      style: TextStyle(color: CupertinoColors.white, fontSize: fontSize, fontWeight: FontWeight.w700),
    ),
    _tile(p.id),
  );
}

class TranslationKeysScreen extends ConsumerWidget {
  const TranslationKeysScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final shown = ref.watch(translationKeysShownProvider).value ?? const <String, String>{};
    final chosen = ref.watch(stringSettingProvider(TranslationKeys.provider));
    final model = ref.watch(stringSettingProvider(TranslationKeys.model));
    final providers = [for (final p in translationProviders) if (p.mode == 'key') p];
    final added = [for (final p in providers) if (shown.containsKey(p.id)) p];
    final others = [for (final p in providers) if (!shown.containsKey(p.id)) p];
    final green = CupertinoColors.systemGreen.resolveFrom(context);
    final accent = CupertinoTheme.of(context).primaryColor;
    void edit(TranslationProvider p) => Navigator.of(context)
        .push(CupertinoPageRoute<void>(builder: (_) => TranslationKeyScreen(provider: p)))
        .then((_) => ref.invalidate(translationKeysShownProvider));
    return SettingsPage(
      title: l10n.translationMyKeys,
      largeTitle: true,
      firstGap: 4,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(SettingsMetrics.inset + 4, 0, SettingsMetrics.inset + 4, 4),
          child: Text(
            l10n.translationKeysIntro,
            style: TextStyle(color: settingsSecondaryLabel(context), fontSize: 13, height: 1.35),
          ),
        ),
        if (added.isNotEmpty)
          SettingsGroup(
            header: l10n.translationKeysAddedHeader,
            children: [
              for (final p in added)
                SettingsRow(
                  icon: CupertinoIcons.lock_fill,
                  glyph: translationProviderTile(l10n, p).$1,
                  color: translationProviderTile(l10n, p).$2,
                  title: translationKeyName(l10n, p),
                  subtitle: [
                    translationKeyHint(l10n, p),
                    if (p.id == chosen && model.isNotEmpty) model else shown[p.id]!,
                  ].join(' · '),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(CupertinoIcons.checkmark_alt, size: 16, color: green),
                      const SizedBox(width: 4),
                      Text(l10n.translationKeysAddedHeader, style: TextStyle(color: green, fontSize: 15, fontWeight: FontWeight.w600)),
                    ],
                  ),
                  onTap: () => edit(p),
                ),
            ],
          ),
        SettingsGroup(
          header: l10n.translationKeysAddHeader,
          children: [
            for (final p in others)
              SettingsRow(
                icon: CupertinoIcons.lock_fill,
                glyph: translationProviderTile(l10n, p).$1,
                color: translationProviderTile(l10n, p).$2,
                title: translationKeyName(l10n, p),
                subtitle: translationKeyHint(l10n, p),
                trailing: TranslationPill(label: l10n.translationAdd, color: accent, onTap: () => edit(p)),
                onTap: () => edit(p),
              ),
          ],
        ),
        // The logo credit is the list's last footer, centred, scrolling with it (iOS cadd2750c).
        Padding(
          padding: const EdgeInsets.fromLTRB(
            SettingsMetrics.margin + SettingsMetrics.inset,
            SettingsMetrics.footerTop + 8,
            SettingsMetrics.margin + SettingsMetrics.inset,
            0,
          ),
          child: Text(
            l10n.settingsLicensesProviderLogos,
            key: const ValueKey('translation.keys.credit'),
            textAlign: TextAlign.center,
            style: settingsFooterStyle(context),
          ),
        ),
      ],
    );
  }
}

/// A small capsule button tinted with [color] ("Add", "Download"), shared by the translation screens.
class TranslationPill extends StatelessWidget {
  const TranslationPill({super.key, required this.label, required this.color, required this.onTap, this.icon});

  final String label;
  final Color color;
  final VoidCallback? onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => CupertinoButton(
    padding: EdgeInsets.zero,
    minimumSize: const Size(44, 32),
    onPressed: onTap,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      decoration: ShapeDecoration(color: color.withValues(alpha: 0.16), shape: const StadiumBorder()),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 14, color: color), const SizedBox(width: 4)],
          Text(label, style: TextStyle(color: color, fontSize: 15, fontWeight: FontWeight.w600)),
        ],
      ),
    ),
  );
}
