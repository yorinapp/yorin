/// Settings, Watching, Downloads and storage (port of `MediaStorageSettingsView.swift`): the download options, the
/// space downloads take (the three biggest titles), Remove all downloads, the cache limits and Clear media cache.
/// Names match Android's.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/downloads/chapter_download_logic.dart';
import '../../data/downloads/download_providers.dart';
import '../../data/downloads/download_settings.dart';
import '../../data/downloads/media_download_models.dart';
import '../../data/settings/setting_keys.dart';
import '../../data/settings/settings_providers.dart';
import '../../design/theme.dart';
import '../../design/widgets/ios_type.dart';
import '../../l10n/l10n.dart';
import '../settings/widgets/settings_group.dart';
import '../settings/widgets/settings_page.dart';
import 'download_settings_screen.dart';
import 'downloads_widgets.dart';
import 'media_downloads_screen.dart';
import '../../design/widgets/yorin_page_route.dart';

/// The media caches (images, show info, Stremio), owned by the media packages: they override this with their sizes and
/// a clear. Null hides the Clear media cache row.
class MediaCacheTools {
  const MediaCacheTools({required this.totalSize, required this.clearAll});
  final Future<int> Function() totalSize;
  final Future<void> Function() clearAll;
}

final mediaCacheToolsProvider = Provider<MediaCacheTools?>((ref) => null);

class MediaStorageSettingsScreen extends ConsumerStatefulWidget {
  const MediaStorageSettingsScreen({super.key});

  @override
  ConsumerState<MediaStorageSettingsScreen> createState() => _State();
}

class _State extends ConsumerState<MediaStorageSettingsScreen> {
  int? _cacheBytes;
  bool _clearing = false;

  @override
  void initState() {
    super.initState();
    _measure();
  }

  Future<void> _measure() async {
    final tools = ref.read(mediaCacheToolsProvider);
    if (tools == null) return;
    final size = await tools.totalSize();
    if (mounted) setState(() => _cacheBytes = size);
  }

  String _limit(L10n l10n, int mb) => mb >= 1000 ? l10n.downloadsSizeGb(mb ~/ 1000) : l10n.downloadsSizeMb(mb);

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final center = ref.watch(mediaDownloadCenterProvider).value;
    ref.watch(mediaDownloadItemsProvider);
    final tools = ref.watch(mediaCacheToolsProvider);
    bool flag(SettingKey<bool> key) => ref.watch(boolSettingProvider(key));
    int number(SettingKey<int> key) => ref.watch(intSettingProvider(key));
    Future<void> setNumber(SettingKey<int> key, int v) async {
      await ref.read(intSettingProvider(key).notifier).set(v);
      center?.settingsChanged();
    }

    final quality = number(DownloadKeys.mediaQuality);
    final total = center?.totalBytes ?? 0;
    // iOS sets no display mode, so the page keeps Watching's large title, collapsing as the Form scrolls.
    final l10n = context.l10n;
    return SettingsPage(
      title: l10n.downloadsAndStorage,
      largeTitle: true,
      firstGap: 12,
      children: [
        SettingsGroup(
          header: l10n.libraryDownloads,
          hasLeading: false,
          footer: l10n.downloadsVideoFooter,
          children: [
            SettingsRow(
              title: l10n.libraryDownloads,
              detail: l10n.downloadsInUse(formattedSize(total)),
              onTap: () => Navigator.of(context).push(YorinPageRoute<void>(builder: (_) => const MediaDownloadsScreen())),
            ),
            SettingsSwitchRow(
              title: l10n.downloadsVideoWifiOnly,
              value: flag(DownloadKeys.mediaWifiOnly),
              onChanged: (v) async {
                await ref.read(boolSettingProvider(DownloadKeys.mediaWifiOnly).notifier).set(v);
                center?.settingsChanged();
              },
            ),
            ChoiceRow<int>(
              title: l10n.downloadsAtOnce,
              value: number(DownloadKeys.mediaConcurrent),
              choices: [for (final c in DownloadKeys.mediaConcurrentChoices) (c, '$c')],
              onChanged: (v) => setNumber(DownloadKeys.mediaConcurrent, v),
            ),
            ChoiceRow<int>(
              title: l10n.downloadsQuality,
              value: DownloadKeys.mediaQualityChoices.contains(quality) || quality == 0 ? quality : 720,
              choices: [for (final q in DownloadKeys.mediaQualityChoices) (q ?? 0, q == null ? l10n.downloadsBestAvailable : '${q}p')],
              onChanged: (v) => ref.read(intSettingProvider(DownloadKeys.mediaQuality).notifier).set(v),
            ),
            SettingsSwitchRow(
              title: l10n.downloadsSaveSubtitles,
              value: flag(DownloadKeys.mediaSubtitles),
              onChanged: (v) => ref.read(boolSettingProvider(DownloadKeys.mediaSubtitles).notifier).set(v),
            ),
            SettingsSwitchRow(
              title: l10n.downloadsDeleteAfterWatching,
              value: flag(DownloadKeys.mediaDeleteAfterWatching),
              onChanged: (v) => ref.read(boolSettingProvider(DownloadKeys.mediaDeleteAfterWatching).notifier).set(v),
            ),
          ],
        ),
        SettingsGroup(
          header: l10n.downloadsStorage,
          hasLeading: false,
          children: [
            SettingsRow(
              title: l10n.downloadsUse,
              chevron: false,
              trailing: Text(formattedSize(total), style: IosType.body.tabular.copyWith(color: palette.secondaryText)),
            ),
            for (final title in (center?.bytesByTitle ?? const []).take(3))
              SettingsRow(
                title: title.title,
                chevron: false,
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(color: kindAccent(context, title.kind), shape: BoxShape.circle),
                    ),
                    const SizedBox(width: 8),
                    Text(formattedSize(title.bytes), style: IosType.subheadline.tabular.copyWith(color: palette.secondaryText)),
                  ],
                ),
              ),
            SettingsRow(
              title: l10n.downloadsRemoveAll,
              chevron: false,
              trailing: const SizedBox.shrink(),
              onTap: (center == null || center.items.isEmpty)
                  ? null
                  : () async {
                      final ok = await confirmDestructive(
                        context,
                        title: l10n.downloadsRemoveAllVideoConfirm,
                        action: l10n.downloadsRemoveSize(formattedSize(center.totalBytes)),
                      );
                      if (ok) await center.removeAll();
                    },
            ),
          ],
        ),
        if (tools != null)
          SettingsGroup(
            header: l10n.downloadsCaches,
            hasLeading: false,
            footer: l10n.downloadsCachesFooter,
            children: [
              ChoiceRow<int>(
                title: l10n.downloadsImageCache,
                value: number(DownloadKeys.mediaImageCacheMb),
                choices: [for (final c in DownloadKeys.imageCacheChoices) (c, _limit(l10n, c))],
                onChanged: (v) => ref.read(intSettingProvider(DownloadKeys.mediaImageCacheMb).notifier).set(v),
              ),
              ChoiceRow<int>(
                title: l10n.downloadsShowInfoCache,
                value: number(DownloadKeys.mediaInfoCacheMb),
                choices: [for (final c in DownloadKeys.infoCacheChoices) (c, _limit(l10n, c))],
                onChanged: (v) => ref.read(intSettingProvider(DownloadKeys.mediaInfoCacheMb).notifier).set(v),
              ),
              ChoiceRow<int>(
                title: l10n.downloadsStremioCache,
                value: number(DownloadKeys.mediaStremioCacheMb),
                choices: [for (final c in DownloadKeys.stremioCacheChoices) (c, _limit(l10n, c))],
                onChanged: (v) => ref.read(intSettingProvider(DownloadKeys.mediaStremioCacheMb).notifier).set(v),
              ),
              SettingsRow(
                title: l10n.downloadsClearMediaCache,
                chevron: false,
                trailing: _clearing
                    ? const CupertinoActivityIndicator()
                    : Text(
                        _cacheBytes == null ? '' : formattedSize(_cacheBytes!),
                        style: IosType.body.tabular.copyWith(color: palette.secondaryText),
                      ),
                onTap: _clearing
                    ? null
                    : () async {
                        setState(() => _clearing = true);
                        await tools.clearAll();
                        if (mounted) setState(() => _clearing = false);
                        await _measure();
                      },
              ),
            ],
          ),
      ],
    );
  }
}

/// Whether a phase counts as unfinished, for badges.
bool isUnfinished(MediaDownloadPhase phase) => phase != MediaDownloadPhase.downloaded;
