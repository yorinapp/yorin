/// Settings › Discord (iOS `DiscordSettingsView`, `docs/discord-presence.md`): link a Discord account, then show what
/// you watch or read on your profile. Off by default; nothing leaves the device until it is on and Discord is linked.
///
/// Rich Presence itself needs the Discord Social SDK, a native library Yorin is built with or without
/// (`tool/discord-sdk.sh`). A build without it shows the account section as "Not in this build" and Settings hides the
/// row, exactly as iOS does; with it, [DiscordPresenceCenter] (`discord_center.dart`) links and shares.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/settings/setting_keys.dart';
import '../../../data/settings/setting_value.dart';
import '../../../data/settings/settings_providers.dart';
import '../../../design/theme.dart';
import '../contributors/contributors.dart';
import '../contributors/contributors_screen.dart';
import '../widgets/settings_group.dart';
import '../widgets/settings_page.dart';
import 'discord_center.dart';
import '../../../l10n/l10n.dart';

/// The per-device switches (`discord_presence_*` in iOS `UserDefaults`), never synced.
abstract final class DiscordKeys {
  static const enabled = BoolKey('discord_presence_enabled', SettingKind.bool, false, synced: false);
  static const showTitles = BoolKey('discord_presence_show_titles', SettingKind.bool, true, synced: false);
  static const showCovers = BoolKey('discord_presence_show_covers', SettingKind.bool, true, synced: false);
  static const anilistButton = BoolKey('discord_presence_anilist_button', SettingKind.bool, true, synced: false);
  static const hideAdult = BoolKey('discord_presence_hide_adult', SettingKind.bool, true, synced: false);
  static const shareVideo = BoolKey('discord_presence_share_video', SettingKind.bool, true, synced: false);
  static const shareManga = BoolKey('discord_presence_share_manga', SettingKind.bool, true, synced: false);
  static const shareBooks = BoolKey('discord_presence_share_books', SettingKind.bool, true, synced: false);
}

/// iOS `DiscordPresenceCenter.Link`.
sealed class DiscordLink {
  const DiscordLink();
}

/// Built without the Social SDK.
class DiscordUnavailable extends DiscordLink {
  const DiscordUnavailable();
}

class DiscordSignedOut extends DiscordLink {
  const DiscordSignedOut();
}

class DiscordConnecting extends DiscordLink {
  const DiscordConnecting();
}

class DiscordLinked extends DiscordLink {
  const DiscordLinked([this.name]);
  final String? name;
}

class DiscordFailed extends DiscordLink {
  const DiscordFailed(this.message);
  final String message;
}

/// What a Discord bridge does for the page: connect and disconnect the account.
abstract class DiscordAccount {
  Future<void> connect();
  void disconnect();
}

/// The account's link state; [DiscordUnavailable] without a Social SDK bridge.
final discordLinkProvider = Provider<DiscordLink>((ref) => ref.watch(discordCenterProvider));

/// iOS `DiscordPresenceCenter.isAvailable`: whether this build carries the Social SDK. Without it Settings hides the
/// Discord row and its search terms (`Section.shownWhenAvailable`).
final discordAvailableProvider = Provider<bool>((ref) => ref.watch(discordLinkProvider) is! DiscordUnavailable);

/// The bridge's account actions; null without one.
final discordAccountProvider = Provider<DiscordAccount?>(
  (ref) => ref.watch(discordLinkProvider) is DiscordUnavailable ? null : ref.read(discordCenterProvider.notifier),
);

class DiscordSettingsScreen extends ConsumerWidget {
  const DiscordSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final link = ref.watch(discordLinkProvider);
    final linked = link is DiscordLinked;
    bool flag(BoolKey key) => ref.watch(boolSettingProvider(key));
    ValueChanged<bool>? setter(BoolKey key, {bool enabled = true}) =>
        enabled ? (value) => ref.read(boolSettingProvider(key).notifier).set(value) : null;
    final on = flag(DiscordKeys.enabled);
    final titles = flag(DiscordKeys.showTitles);
    final l10n = context.l10n;
    // iOS: the `List` has no `.themedBackground()`, so the system grouped background shows whatever the theme; every
    // section, the account one included, has `.themedRows()`.
    return SettingsPage(
      title: 'Discord',
      systemBackground: true,
      children: [
        _AccountSection(link: link),
        if (link is! DiscordUnavailable) ...[
          SettingsGroup(
            footer: linked ? l10n.settingsDiscordShowOnFooter : l10n.settingsDiscordConnectFirst,
            children: [
              SettingsSwitchRow(title: l10n.settingsDiscordShowOn, value: on, onChanged: setter(DiscordKeys.enabled, enabled: linked)),
            ],
          ),
          SettingsGroup(
            header: l10n.settingsDiscordPrivacy,
            footer: l10n.settingsDiscordPrivacyFooter,
            children: [
              SettingsSwitchRow(title: l10n.settingsDiscordShowTitles, value: titles, onChanged: setter(DiscordKeys.showTitles, enabled: on)),
              SettingsSwitchRow(
                title: l10n.settingsDiscordShowCovers,
                value: flag(DiscordKeys.showCovers),
                onChanged: setter(DiscordKeys.showCovers, enabled: on && titles),
              ),
              SettingsSwitchRow(
                title: l10n.settingsDiscordAniListButton,
                value: flag(DiscordKeys.anilistButton),
                onChanged: setter(DiscordKeys.anilistButton, enabled: on && titles),
              ),
              SettingsSwitchRow(title: l10n.settingsDiscordHideAdult, value: flag(DiscordKeys.hideAdult), onChanged: setter(DiscordKeys.hideAdult, enabled: on)),
            ],
          ),
          SettingsGroup(
            header: l10n.settingsDiscordShare,
            footer: l10n.settingsDiscordShareFooter,
            // The footer's VStack (spacing 6): the credit 6 pt under the text, inside the footer. With no credit the
            // VStack holds the text alone, so no gap.
            footerBelow: Contributors.credit('discord-presence', ref.watch(contributorsProvider)) == null
                ? null
                : const FeatureCredit(feature: 'discord-presence'),
            children: [
              SettingsSwitchRow(title: l10n.settingsDiscordShareVideo, value: flag(DiscordKeys.shareVideo), onChanged: setter(DiscordKeys.shareVideo, enabled: on)),
              SettingsSwitchRow(title: l10n.settingsModesManga, value: flag(DiscordKeys.shareManga), onChanged: setter(DiscordKeys.shareManga, enabled: on)),
              SettingsSwitchRow(title: l10n.settingsModesBooks, value: flag(DiscordKeys.shareBooks), onChanged: setter(DiscordKeys.shareBooks, enabled: on)),
            ],
          ),
        ],
      ],
    );
  }
}

class _AccountSection extends ConsumerWidget {
  const _AccountSection({required this.link});

  final DiscordLink link;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final secondary = settingsSecondaryLabel(context);
    final accent = palette.primary;
    final account = ref.watch(discordAccountProvider);
    final red = CupertinoColors.systemRed.resolveFrom(context);
    final green = CupertinoColors.systemGreen.resolveFrom(context);
    final l10n = context.l10n;
    Widget connect() => SettingsRow(title: l10n.settingsDiscordConnect, titleColor: accent, chevron: false, onTap: account?.connect);
    final rows = <Widget>[
      ...switch (link) {
        DiscordUnavailable() => [
          SettingsLabelRow(title: l10n.settingsDiscordNotInBuild, leading: Icon(CupertinoIcons.nosign, size: 20, color: secondary), color: secondary),
        ],
        DiscordSignedOut() => [connect()],
        DiscordConnecting() => [SettingsRow(title: l10n.settingsDiscordConnecting, trailing: const CupertinoActivityIndicator())],
        DiscordLinked(:final name) => [
          SettingsLabelRow(
            title: name == null ? l10n.settingsDiscordConnected : l10n.settingsDiscordConnectedAs(name),
            leading: Icon(CupertinoIcons.checkmark_circle_fill, size: 20, color: green),
            color: green,
          ),
          SettingsRow(title: l10n.settingsDiscordDisconnect, titleColor: red, chevron: false, onTap: account?.disconnect),
        ],
        DiscordFailed(:final message) => [
          // `.font(.footnote)`: the message and its symbol at 13 pt.
          SettingsLabelRow(
            // The center's own messages are English data; the SDK's are shown as it gives them.
            title: switch (message) {
              'Sign-in failed' => l10n.settingsDiscordSignInFailed,
              'Discord did not connect.' => l10n.settingsDiscordDidNotConnect,
              _ => message,
            },
            leading: Icon(CupertinoIcons.exclamationmark_triangle_fill, size: 13, color: red),
            color: red,
            fontSize: 13,
          ),
          connect(),
        ],
      },
    ];
    final footer = switch (link) {
      DiscordUnavailable() => l10n.settingsDiscordUnavailableFooter,
      DiscordLinked() => null,
      _ => l10n.settingsDiscordSignInFooter,
    };
    // `.themedRows()`, as every other section: the theme's card colour.
    return SettingsGroup(header: l10n.settingsDiscordAccount, footer: footer, hasLeading: false, children: rows);
  }
}
