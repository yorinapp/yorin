/// Settings › Watching › Torrent streaming (the desktop's TorrentSettings, port of `TorrentSettingsView`). On by
/// default; "Only with a VPN" is opt-in (when on, torrent streams stay hidden without a VPN); the plain explanation
/// (P2P, your IP address) shows once, the first time a torrent stream is picked. Upload is off, nothing is seeded after
/// playback, and the data is deleted when the player closes.
library;

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../design/theme.dart';
import '../../../design/tokens.dart';
import '../../../design/widgets/ios_type.dart';
import '../../recents/recents_options_sheet.dart' show DetentSheet;
import '../../sources/sheet_frame.dart';
import '../../../design/widgets/yorin_nav_bar.dart';
import '../core/torrent_models.dart';
import '../providers.dart';
import '../torrent/torrent_settings.dart';
import '../../settings/widgets/settings_controls.dart';
import '../../settings/widgets/settings_group.dart';
import '../../settings/widgets/settings_page.dart' as settings_ui;
import '../../../design/widgets/bottom_inset.dart';
import '../../../l10n/l10n.dart';

class TorrentSettingsScreen extends ConsumerStatefulWidget {
  const TorrentSettingsScreen({super.key});

  @override
  ConsumerState<TorrentSettingsScreen> createState() => _TorrentSettingsScreenState();
}

class _TorrentSettingsScreenState extends ConsumerState<TorrentSettingsScreen> {
  int? _cacheBytes;
  VpnCheck _vpn = const VpnCheck(active: false);
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    _poll = Timer.periodic(const Duration(seconds: 5), (_) => _look());
    WidgetsBinding.instance.addPostFrameCallback((_) => _look());
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  /// The cache size and the VPN line follow the device while the page is open.
  Future<void> _look() async {
    if (!mounted || !ref.read(torrentSettingsProvider).enabled) return;
    final streaming = ref.read(torrentStreamingProvider);
    final vpn = await streaming.refreshVpn();
    final bytes = await streaming.cacheBytes();
    if (mounted) {
      setState(() {
        _vpn = vpn;
        _cacheBytes = bytes;
      });
    }
  }

  String get _vpnLine {
    if (!ref.read(torrentSettingsProvider).requireVpn) return context.l10n.mediaTorrentsWithoutVpn;
    if (_vpn.active) return _vpn.interface == null ? context.l10n.mediaVpnDetected : context.l10n.mediaVpnDetectedInterface(_vpn.interface!);
    return context.l10n.mediaNoVpnDetected;
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(torrentSettingsProvider);
    final notifier = ref.read(torrentSettingsProvider.notifier);
    final streaming = ref.watch(torrentStreamingProvider);
    final cache = _cacheBytes;
    // iOS: an inset-grouped `Form` with no display mode, so it keeps Watching's large title.
    return settings_ui.SettingsPage(
      title: context.l10n.mediaTorrentStreaming,
      largeTitle: true,
      children: [
        SettingsGroup(
          hasLeading: false,
          footer: streaming.isAvailable
              ? context.l10n.mediaTorrentFooter
              : '${context.l10n.mediaTorrentFooter}\n\n${context.l10n.mediaTorrentFooterUnavailable}',
          children: [
            SettingsSwitchRow(
              title: context.l10n.mediaTorrentStreaming,
              subtitle: context.l10n.mediaPeerToPeerP2P,
              value: settings.enabled,
              onChanged: (on) {
                notifier.setEnabled(on);
                if (on) _look();
              },
            ),
          ],
        ),
        if (settings.enabled)
          SettingsGroup(
            hasLeading: false,
            footer: cache == null
                ? context.l10n.mediaVpnFooter
                : '${context.l10n.mediaVpnFooter} ${context.l10n.mediaInCacheNow(formatByteCount(cache))}',
            children: [
              SettingsSwitchRow(
                title: context.l10n.mediaOnlyWithVpn,
                subtitle: _vpnLine,
                value: settings.requireVpn,
                onChanged: (on) async {
                  await notifier.setRequireVpn(on);
                  _look();
                },
              ),
              SettingsPickerRow<int>(
                title: context.l10n.mediaUpload,
                value: settings.uploadKbps,
                options: [for (final k in TorrentSettings.uploadChoices) (k, k == 0 ? context.l10n.commonOff : context.l10n.mediaKbPerSecond(k))],
                onChanged: notifier.setUploadKbps,
              ),
              SettingsPickerRow<int>(
                title: context.l10n.mediaCacheSize,
                value: settings.cacheGb,
                options: [for (final g in TorrentSettings.cacheChoices) (g, context.l10n.mediaGigabytes(g))],
                onChanged: notifier.setCacheGb,
              ),
              // `Button(role: .destructive)`, disabled while the cache is empty.
              SettingsButtonRow(
                title: context.l10n.mediaClearTorrentCache,
                destructive: true,
                onTap: (cache ?? 0) == 0
                    ? null
                    : () async {
                        await streaming.clearCache();
                        final bytes = await streaming.cacheBytes();
                        if (mounted) setState(() => _cacheBytes = bytes);
                      },
              ),
            ],
          ),
      ],
    );
  }
}

/// The one-time explanation, shown the first time a torrent stream is picked (iOS `TorrentExplanationSheet` with
/// `.presentationDetents([.medium, .large])`): "Torrent streaming" inline, Cancel top left, Play top right. Resolves
/// true when Play accepts it. From the player [dismissible] is false (`.interactiveDismissDisabled()`): only Cancel or
/// Play answers it.
Future<bool> showTorrentExplanation(BuildContext context, {bool dismissible = true}) async {
  // The sheet sits on the root navigator, above the title page's theme; its Cancel and Play take the presenting
  // view's tint as on iOS (the kind's accent on a title page), so the caller's themes go with it.
  final palette = context.palette;
  final dark = context.isDark;
  final themes = InheritedTheme.capture(from: context, to: Navigator.of(context, rootNavigator: true).context);
  final accepted = await showCupertinoModalPopup<bool>(
    context: context,
    barrierColor: const Color(0x66000000),
    barrierDismissible: dismissible,
    builder: (sheet) => themes.wrap(
      YorinTheme(
        palette: palette,
        dark: dark,
        // The iOS 26 default sheet: glass at the medium detent.
        child: DetentSheet(
          dismissible: dismissible,
          glass: true,
          child: TorrentExplanation(
            translucent: true,
            onAccept: () => Navigator.of(sheet).pop(true),
            onCancel: () => Navigator.of(sheet).pop(false),
          ),
        ),
      ),
    ),
  );
  return accepted ?? false;
}

class TorrentExplanation extends StatelessWidget {
  const TorrentExplanation({super.key, required this.onAccept, required this.onCancel, this.translucent = false});

  final VoidCallback onAccept;
  final VoidCallback onCancel;

  /// In a glass sheet: no background of its own, the sheet's shows through.
  final bool translucent;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    Widget point(IconData icon, List<InlineSpan> spans) => Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: const Color(0xFFFF9500)),
          const SizedBox(width: Spacing.m),
          Expanded(
            child: Text.rich(TextSpan(style: IosType.body.copyWith(color: palette.onSurface), children: spans)),
          ),
        ],
      ),
    );
    final media = MediaQuery.of(context);
    Widget barButton(String label, VoidCallback onTap, {bool bold = false, Key? key}) => CupertinoButton(
      key: key,
      padding: EdgeInsets.zero,
      minimumSize: const Size(44, 44),
      onPressed: onTap,
      child: Text(label, style: (bold ? IosType.body.semibold : IosType.body).copyWith(color: palette.primary)),
    );
    // A NavigationStack with an inline title: `.cancellationAction` Cancel, `.confirmationAction` Play (bold).
    return MediaQuery(
      data: media.copyWith(
        padding: media.padding.copyWith(top: SheetMetrics.barTop),
        viewPadding: media.viewPadding.copyWith(top: SheetMetrics.barTop),
      ),
      child: CupertinoPageScaffold(
        backgroundColor: translucent ? const Color(0x00000000) : palette.background,
        navigationBar: YorinNavigationBar(
          automaticallyImplyLeading: false,
          backgroundColor: translucent ? const Color(0x00000000) : palette.background,
          leading: barButton(context.l10n.commonCancel, onCancel, key: const Key('torrent.explain.cancel')),
          middle: Text(context.l10n.mediaTorrentStreaming),
          trailing: barButton(context.l10n.mediaPlay, onAccept, bold: true, key: const Key('torrent.explain.accept')),
        ),
        child: SafeArea(bottom: false, child: _points(context, point)),
      ),
    );
  }

  Widget _points(BuildContext context, Widget Function(IconData, List<InlineSpan>) point) {
    final palette = context.palette;
    return ListView(
      padding: const EdgeInsets.all(20).plusBottomInset(context),
      children: [
        Text(context.l10n.mediaBeforeYouPlayTorrent, style: IosType.title3.semibold.copyWith(color: palette.onSurface)),
        const SizedBox(height: 14),
        point(CupertinoIcons.person_2_fill, [TextSpan(text: context.l10n.mediaTorrentPointDownload)]),
        point(CupertinoIcons.eye_fill, [
          TextSpan(text: context.l10n.mediaTorrentPointShareStart),
          TextSpan(text: context.l10n.mediaTorrentPointShareBold, style: const TextStyle(fontWeight: FontWeight.w700)),
          TextSpan(text: context.l10n.mediaTorrentPointShareEnd),
        ]),
        point(CupertinoIcons.exclamationmark_triangle_fill, [TextSpan(text: context.l10n.mediaTorrentPointLegal)]),
        point(CupertinoIcons.lock_shield_fill, [TextSpan(text: context.l10n.mediaTorrentPointVpn)]),
      ],
    );
  }
}
