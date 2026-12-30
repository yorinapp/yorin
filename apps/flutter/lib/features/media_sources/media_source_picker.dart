/// "Where to watch E5" (port of `App/Media/MediaSourcePicker.swift`): step one picks a source (the current one, or
/// another installed source that has the title), step two picks a server and quality from its streams. Titles from
/// Stremio go straight to the add-on and plugin stream list; a Stremio anime lists that and then each anime source
/// matched through AniList.
///
/// What the picker needs from the title is passed in as plain data and callbacks ([MediaSourcePickerConfig]), so the
/// details screen, Play's "Ask where to watch" and downloads all open the same picker.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';

import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/grouped_section.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/palette_extras.dart';
import '../../design/widgets/source_label.dart';
import '../../domain/media/media.dart' hide PluginStreamOrder, StreamProvider;
import '../media_providers/ui/provider_widgets.dart';
import '../sources/sheet_frame.dart';
import 'play_quick_start.dart';
import 'stream_lookup.dart';
import 'stremio_stream_picker.dart';
import '../recents/recents_options_sheet.dart' show DetentSheet;
import '../settings/widgets/settings_icon.dart' show PuzzlePieceGlyph;
import '../../design/widgets/yorin_page_route.dart';
import '../../l10n/l10n.dart';

/// The episode (or movie) being picked for.
class PickerEpisode {
  const PickerEpisode({required this.id, required this.shortLabel, required this.numberLabel, this.season, required this.number});

  final int id;

  /// "E5".
  final String shortLabel;

  /// "episode 5".
  final String numberLabel;
  final int? season;
  final double number;
}

/// An installed source offered in step one.
class PickerSource {
  const PickerSource({
    required this.id,
    required this.name,
    this.isVerified = true,
    this.caption,
    this.kind,
    this.iconUrl,
    this.extensionList,
  });

  final int id;
  final String name;
  final bool isVerified;

  /// The kind badge and icon every source row shows (`SourceLabel`).
  final WatchSourceKind? kind;
  final String? iconUrl;

  /// A CloudStream extension's row: its streams for the episode, its own entry found by title (iOS
  /// `extensionStreams`). Null for an installed source.
  final StremioListConfig? extensionList;

  /// "Current source", "Matched through AniList", "Searches for this title".
  final String? caption;
}

/// How a source's entry was found for an anime on another source (`docs/anime-match.md`).
sealed class ServerEntry {
  const ServerEntry();
}

class ServerEntryMatched extends ServerEntry {
  const ServerEntryMatched({required this.title, required this.source, required this.confidence, this.canChoose = false});

  final String title;
  final String source;

  /// "Picked before", "High confidence"…
  final String confidence;

  /// Offers "Not right? Choose another".
  final bool canChoose;
}

class ServerEntryNotFound extends ServerEntry {
  const ServerEntryNotFound({required this.title, required this.source});

  final String title;
  final String source;
}

class ServerEntrySearch extends ServerEntry {
  const ServerEntrySearch({required this.label, required this.source, required this.results});

  final String label;
  final String source;
  final List<ServerEntryItem> results;
}

class ServerEntryItem {
  const ServerEntryItem({required this.url, required this.title, this.cover});

  final String url;
  final String title;
  final String? cover;
}

/// What one source's streams for the episode came to.
class ServerStreams {
  const ServerStreams({this.streams, this.entry, this.error});

  /// Null while the source still has to be chosen (an entry to pick) or on [error].
  final List<MediaStream>? streams;
  final ServerEntry? entry;
  final String? error;
}

class MediaSourcePickerConfig {
  const MediaSourcePickerConfig({
    required this.isMovie,
    required this.episode,
    required this.onPick,
    this.purpose = StreamPickerPurpose.play,
    this.quickStart,
    this.stremio,
    this.askAnimeSources = false,
    this.animeSources = const [],
    this.sources = const [],
    this.isAnime = false,
    this.animeAddons,
    this.loadServer,
    this.chooseServerEntry,
    this.chooseEntryManually,
    this.onKindPicked,
    this.preferredKind,
    this.supportsMkv = true,
    this.onRememberAddon,
  });

  final bool isMovie;
  final PickerEpisode episode;
  final StreamPickerPurpose purpose;
  final PlayQuickStart? quickStart;

  /// The streams, the picked one first and the others behind it for failover.
  final ValueChanged<List<MediaStream>> onPick;

  /// A Stremio title: the add-on and plugin list for it.
  final StremioListConfig? stremio;

  /// Stremio anime (stored as anime, `docs/stremio-anime-detect.md`): the anime sources to offer under the add-ons.
  final bool askAnimeSources;
  final List<PickerSource> animeSources;

  /// Other titles: the installed sources, current first.
  final List<PickerSource> sources;
  final bool isAnime;

  /// An anime on a source list: "Add-ons & plugins" asked by anime ids, shown above the sources.
  final StremioListConfig? animeAddons;

  /// A source's streams for the episode ([chosen]: the entry the user picked from its own search).
  final Future<ServerStreams> Function(int sourceId, {ServerEntryItem? chosen})? loadServer;
  final Future<void> Function(int sourceId, ServerEntryItem item)? chooseServerEntry;

  /// "Choose manually" / "Not right? Choose another": the app's own entry search; resolves the pick.
  final Future<ServerEntryItem?> Function(int sourceId)? chooseEntryManually;

  /// A sub or dub stream picked becomes the title's choice.
  final ValueChanged<StreamKind>? onKindPicked;
  final StreamKind? preferredKind;
  final bool supportsMkv;
  final void Function(String addonName, String entryUrl)? onRememberAddon;
}

/// The add-on and plugin stream list of one title.
class StremioListConfig {
  const StremioListConfig({
    required this.title,
    this.entryUrl,
    required this.lookupKey,
    required this.jobs,
    this.showsKind = false,
    this.torrentEpisode,
    this.providerNames,
    this.onKindPicked,
    this.originId,
  });

  final String title;
  final String? entryUrl;
  final String lookupKey;
  final Future<List<StreamProviderJob>> Function() jobs;
  final bool showsKind;
  final ({int season, int number})? torrentEpisode;

  /// "Add-on A · Plugin B", the caption of the "Add-ons & plugins" row.
  final String? providerNames;

  /// A Sub or Dub stream picked in this list becomes the title's choice (iOS: the anime "Add-ons & plugins" row, only
  /// while the title shows Sub/Dub).
  final ValueChanged<StreamKind>? onKindPicked;

  /// The add-on (manifest URL) the title was opened from: listed first.
  final String? originId;
}

/// Shows the picker over [context]'s screen. Picking a stream closes it, then calls `onPick`.
///
/// iOS `MediaDetailView`: a `.sheet` with `.presentationDetents([.medium, .large])` that opens at half height over the
/// details page, its pages pushed inside it (its own `NavigationStack`), tinted with the title kind's accent
/// (`.showKind(kind, base:)`: [accent] and [onAccent]; gold for movies, purple for TV, pink for anime).
Future<void> showMediaSourcePicker(
  BuildContext context,
  MediaSourcePickerConfig config, {
  Color? accent,
  Color? onAccent,
}) {
  final navigator = Navigator.of(context, rootNavigator: true);
  late final Route<void> route;
  void close() => navigator.popUntil((r) => r == route || !navigator.canPop());
  final base = context.palette;
  final dark = context.isDark;
  final cupertino = CupertinoTheme.of(context);
  final palette = accent == null
      ? base
      : Palette(
          primary: accent,
          secondary: accent,
          onPrimary: onAccent ?? const Color(0xFFFFFFFF),
          background: base.background,
          onSurface: base.onSurface,
        );
  Widget themed(Widget child) => YorinTheme(
        palette: palette,
        dark: dark,
        child: CupertinoTheme(
          data: accent == null
              ? cupertino
              : cupertino.copyWith(primaryColor: accent, primaryContrastingColor: onAccent ?? const Color(0xFFFFFFFF)),
          child: child,
        ),
      );
  Widget sheet(Widget root) => themed(
        DetentSheet(
          child: Builder(builder: (context) {
            final media = MediaQuery.of(context);
            // The pages' bars sit below the grabber, as iOS sheet toolbars do.
            return MediaQuery(
              data: media.copyWith(
                padding: media.padding.copyWith(top: SheetMetrics.barTop),
                viewPadding: media.viewPadding.copyWith(top: SheetMetrics.barTop),
              ),
              child: _PickerClose(
                close: () {
                  if (route.isCurrent) {
                    navigator.pop();
                  } else if (route.isActive) {
                    navigator.removeRoute(route);
                  }
                },
                child: Navigator(
                  onGenerateRoute: (_) => YorinPageRoute<void>(builder: (_) => themed(root)),
                ),
              ),
            );
          }),
        ),
      );
  route = CupertinoModalPopupRoute<void>(
    barrierColor: const Color(0x66000000),
    builder: (_) => sheet(MediaSourcePicker(
      config: MediaSourcePickerConfig(
        isMovie: config.isMovie,
        episode: config.episode,
        purpose: config.purpose,
        quickStart: config.quickStart == null
            ? null
            : PlayQuickStart(
                remembered: config.quickStart!.remembered,
                note: config.quickStart!.note,
                continueWithRemembered: () {
                  close();
                  navigator.pop();
                  config.quickStart!.continueWithRemembered();
                },
                playBest: () {
                  close();
                  navigator.pop();
                  config.quickStart!.playBest();
                },
              ),
        stremio: config.stremio,
        askAnimeSources: config.askAnimeSources,
        animeSources: config.animeSources,
        sources: config.sources,
        isAnime: config.isAnime,
        animeAddons: config.animeAddons,
        loadServer: config.loadServer,
        chooseServerEntry: config.chooseServerEntry,
        chooseEntryManually: config.chooseEntryManually,
        onKindPicked: config.onKindPicked,
        preferredKind: config.preferredKind,
        supportsMkv: config.supportsMkv,
        onRememberAddon: config.onRememberAddon,
        onPick: (streams) {
          close();
          navigator.pop();
          config.onPick(streams);
        },
      ),
    )),
  );
  return navigator.push(route);
}

class MediaSourcePicker extends StatelessWidget {
  const MediaSourcePicker({super.key, required this.config});

  final MediaSourcePickerConfig config;

  bool get _download => config.purpose == StreamPickerPurpose.download;

  String get _stremioTitle {
    final label = config.episode.shortLabel;
    final l10n = currentL10n();
    if (_download) return config.isMovie ? l10n.mediaDownloadFromEllipsis : l10n.mediaDownloadEpisodeFrom(label);
    return config.isMovie ? l10n.mediaWhereToWatch : l10n.mediaWhereToWatchEpisode(label);
  }

  Widget _cancel(BuildContext context) => CupertinoButton(
    padding: EdgeInsets.zero,
    minimumSize: Size.zero,
    // Inside the sheet's own navigator, Cancel closes the whole sheet.
    onPressed: () => (_PickerClose.of(context) ?? Navigator.of(context).pop)(),
    child: Text(context.l10n.commonCancel),
  );

  Widget _stremioPicker(BuildContext context, StremioListConfig stremio, {String? title, bool root = true}) =>
      StremioStreamPicker(
        title: title ?? stremio.title,
        previousTitle: root ? null : _stremioTitle,
        leading: root ? _cancel(context) : null,
        entryUrl: stremio.entryUrl,
        originId: stremio.originId,
        lookupKey: stremio.lookupKey,
        jobs: stremio.jobs,
        showsKind: stremio.showsKind,
        episode: stremio.torrentEpisode,
        purpose: config.purpose,
        quickStart: root ? config.quickStart : null,
        supportsMkv: config.supportsMkv,
        onRememberAddon: config.onRememberAddon,
        onPick: (streams) {
          final kind = streams.firstOrNull?.kind;
          if (stremio.showsKind && (kind == StreamKind.sub || kind == StreamKind.dub)) stremio.onKindPicked?.call(kind!);
          config.onPick(streams);
        },
      );

  @override
  Widget build(BuildContext context) {
    final stremio = config.stremio;
    if (stremio != null && config.askAnimeSources && config.animeSources.isNotEmpty && !_download) {
      return _AnimeList(
        config: config,
        title: _stremioTitle,
        stremioBuilder: (c) => _stremioPicker(c, stremio.withTitle(_stremioTitle), root: false),
        stremioPicker: (c, list) => _stremioPicker(c, list, root: false),
        cancel: _cancel,
      );
    }
    if (stremio != null) {
      return _stremioPicker(context, StremioListConfig(
        title: _stremioTitle,
        entryUrl: stremio.entryUrl,
        lookupKey: stremio.lookupKey,
        jobs: stremio.jobs,
        showsKind: stremio.showsKind,
        torrentEpisode: stremio.torrentEpisode,
        originId: stremio.originId,
      ));
    }
    return _SourcesList(config: config, cancel: _cancel, stremioBuilder: (c, s) => _stremioPicker(c, s, root: false, title: s.title));
  }
}

extension on StremioListConfig {
  StremioListConfig withTitle(String value) => StremioListConfig(
    title: value,
    entryUrl: entryUrl,
    lookupKey: lookupKey,
    jobs: jobs,
    showsKind: showsKind,
    torrentEpisode: torrentEpisode,
    providerNames: providerNames,
    originId: originId,
  );
}

/// Opens a source row: a CloudStream extension's own stream list, or an installed source's server list.
void _openSource(
  BuildContext context,
  MediaSourcePickerConfig config,
  PickerSource source,
  Widget Function(BuildContext, StremioListConfig) stremioBuilder,
) {
  final list = source.extensionList;
  if (list != null) {
    _push(context, (c) => stremioBuilder(c, list));
  } else {
    _push(context, (_) => MediaServerList(config: config, source: source));
  }
}

/// A source row as "Watching from" lists it: the source's icon, name and kind badge, its caption under it (iOS
/// `rowLabel`).
class _PlaySourceRow extends StatelessWidget {
  const _PlaySourceRow({required this.source, this.caption, required this.onTap});

  final PickerSource source;
  final String? caption;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return PressableRow(
      onTap: onTap,
      minHeight: 52,
      child: Semantics(
        container: true,
        label: WatchSourceKind.spoken(name: source.name, kind: source.kind),
        excludeSemantics: true,
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: SourceLabel(
                      name: source.name,
                      kind: source.kind,
                      iconUrl: source.iconUrl,
                      size: 26,
                      textStyle: IosType.body.copyWith(color: palette.onSurface),
                    ),
                  ),
                  if (caption != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(
                        caption!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: IosType.caption.copyWith(color: palette.secondaryText),
                      ),
                    ),
                ],
              ),
            ),
            if (!source.isVerified) ...[const SizedBox(width: 8), const UnverifiedBadge()],
            const SizedBox(width: 6),
            Icon(CupertinoIcons.chevron_right, size: 14, color: palette.secondaryText.withValues(alpha: 0.6)),
          ],
        ),
      ),
    );
  }
}

/// A row with a coloured icon tile, title and caption (the sources lists).
class _SourceRow extends StatelessWidget {
  const _SourceRow({
    required this.icon,
    required this.color,
    required this.title,
    this.caption,
    this.glyph,
    required this.onTap,
  });

  final IconData icon;

  /// A drawn glyph in place of [icon] (SF symbols with no CupertinoIcons twin).
  final Widget? glyph;
  final Color color;
  final String title;
  final String? caption;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return PressableRow(
      onTap: onTap,
      minHeight: 52,
      child: Row(
        children: [
          Container(
            width: 30,
            height: 30,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(7)),
            child: glyph != null ? SizedBox.square(dimension: 18, child: glyph) : Icon(icon, size: 17, color: const Color(0xFFFFFFFF)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.body.copyWith(color: palette.onSurface)),
                if (caption != null)
                  Text(caption!, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.caption.copyWith(color: palette.secondaryText)),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Icon(CupertinoIcons.chevron_right, size: 14, color: palette.secondaryText.withValues(alpha: 0.6)),
        ],
      ),
    );
  }
}

/// The badge for sources from a repo we don't verify (Zangetsu format, user-added).
class UnverifiedBadge extends StatelessWidget {
  const UnverifiedBadge({super.key});

  @override
  Widget build(BuildContext context) => Semantics(
    label: context.l10n.mediaUnverifiedSource,
    excludeSemantics: true,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: ShapeDecoration(color: const Color(0xFFFF9500).withValues(alpha: 0.14), shape: const StadiumBorder()),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(CupertinoIcons.shield_lefthalf_fill, size: 11, color: Color(0xFFFF9500)),
          const SizedBox(width: 3),
          Text(context.l10n.mediaUnverified, style: IosType.caption2.bold.copyWith(color: const Color(0xFFFF9500))),
        ],
      ),
    ),
  );
}

Future<void> _push(BuildContext context, WidgetBuilder builder) =>
    Navigator.of(context).push(YorinPageRoute<void>(builder: builder));

/// A Stremio anime: the add-ons and plugins as for any Stremio title, then each anime source matched through AniList.
class _AnimeList extends StatelessWidget {
  const _AnimeList({
    required this.config,
    required this.title,
    required this.stremioBuilder,
    required this.stremioPicker,
    required this.cancel,
  });

  final MediaSourcePickerConfig config;
  final String title;
  final Widget Function(BuildContext) stremioBuilder;
  final Widget Function(BuildContext, StremioListConfig) stremioPicker;
  final Widget Function(BuildContext) cancel;

  @override
  Widget build(BuildContext context) {
    return SettingsPage(
      title: title,
      leading: cancel(context),
      children: [
        if (config.quickStart != null) PlayQuickStartSection(quickStart: config.quickStart!),
        GroupedSection(
          children: [
            _SourceRow(
              icon: CupertinoIcons.square_grid_2x2_fill,
              glyph: const PuzzlePieceGlyph(), // SF puzzlepiece.extension.fill
              color: const Color(0xFFAF52DE),
              title: context.l10n.mediaAddonsPlugins,
              caption: context.l10n.mediaAddonsPluginsCaption,
              onTap: () => _push(context, stremioBuilder),
            ),
          ],
        ),
        GroupedSection(
          header: context.l10n.mediaAnimeSources,
          children: [
            for (final source in config.animeSources)
              _PlaySourceRow(
                source: source,
                caption: source.caption ?? context.l10n.mediaMatchedThroughAniList,
                onTap: () => _openSource(context, config, source, stremioPicker),
              ),
          ],
        ),
      ],
    );
  }
}

class _SourcesList extends StatelessWidget {
  const _SourcesList({required this.config, required this.cancel, required this.stremioBuilder});

  final MediaSourcePickerConfig config;
  final Widget Function(BuildContext) cancel;
  final Widget Function(BuildContext, StremioListConfig) stremioBuilder;

  @override
  Widget build(BuildContext context) {
    final addons = config.animeAddons;
    return SettingsPage(
      title: context.l10n.mediaWhereToWatchEpisode(config.episode.numberLabel),
      leading: cancel(context),
      children: [
        if (config.quickStart != null && config.purpose == StreamPickerPurpose.play) PlayQuickStartSection(quickStart: config.quickStart!),
        if (config.isAnime && addons != null)
          GroupedSection(
            children: [
              _SourceRow(
                icon: CupertinoIcons.square_grid_2x2_fill,
                glyph: const PuzzlePieceGlyph(), // SF puzzlepiece.extension.fill
                color: const Color(0xFFAF52DE),
                title: context.l10n.mediaAddonsPlugins,
                caption: addons.providerNames,
                onTap: () => _push(context, (c) => stremioBuilder(c, addons)),
              ),
            ],
          ),
        GroupedSection(
          children: [
            for (final source in config.sources)
              _PlaySourceRow(
                source: source,
                caption: source.caption,
                onTap: () => _openSource(context, config, source, stremioBuilder),
              ),
          ],
        ),
        SectionFooter(context.l10n.mediaPlayStartsFooter),
      ],
    );
  }
}

/// Step two: one source's streams for the episode, by sub/dub, each with its server and quality.
class MediaServerList extends StatefulWidget {
  const MediaServerList({super.key, required this.config, required this.source});

  final MediaSourcePickerConfig config;
  final PickerSource source;

  @override
  State<MediaServerList> createState() => _MediaServerListState();
}

class _MediaServerListState extends State<MediaServerList> {
  List<MediaStream>? _streams;
  String? _error;
  ServerEntry? _entry;
  var _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({ServerEntryItem? chosen}) async {
    setState(() {
      _loading = true;
      _streams = null;
      _error = null;
    });
    final loader = widget.config.loadServer;
    if (loader == null) {
      setState(() {
        _error = context.l10n.mediaSourceNotInstalledShort;
        _loading = false;
      });
      return;
    }
    try {
      final answer = await loader(widget.source.id, chosen: chosen);
      if (!mounted) return;
      setState(() {
        _streams = answer.streams;
        _entry = answer.entry ?? _entry;
        _error = answer.error;
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = lookupErrorText(e);
          _loading = false;
        });
      }
    }
  }

  Future<void> _chooseManually() async {
    final pick = await widget.config.chooseEntryManually?.call(widget.source.id);
    if (pick == null || !mounted) return;
    await _pickEntry(pick);
  }

  Future<void> _pickEntry(ServerEntryItem item) async {
    HapticFeedback.lightImpact();
    await widget.config.chooseServerEntry?.call(widget.source.id, item);
    await _load(chosen: item);
  }

  /// Sub first (dub first when the title is dubbed), then raw, then the rest.
  List<({StreamKind kind, List<MediaStream> streams})> _groups(List<MediaStream> streams) {
    final first = widget.config.preferredKind == StreamKind.dub ? [StreamKind.dub, StreamKind.sub] : [StreamKind.sub, StreamKind.dub];
    return [
      for (final kind in [...first, StreamKind.raw, StreamKind.unknown])
        if (streams.where((s) => SubDubChoice.effectiveKind(s) == kind).toList() case final matching when matching.isNotEmpty)
          (kind: kind, streams: matching),
    ];
  }

  Widget _row(MediaStream stream, StreamKind groupKind, List<MediaStream> all) {
    final palette = context.palette;
    final blocked = stream.container == StreamContainer.mkv && !widget.config.supportsMkv;
    final detail = [
      stream.container.name.toUpperCase(),
      stream.audioLang,
      stream.subtitles.isEmpty ? null : '${stream.subtitles.length} subtitles',
    ].whereType<String>().join(' · ');
    return PressableRow(
      minHeight: 52,
      onTap: blocked
          ? null
          : () {
              HapticFeedback.lightImpact();
              // A sub or dub server picked here becomes the title's choice.
              if (widget.config.isAnime &&
                  (groupKind == StreamKind.sub || groupKind == StreamKind.dub) &&
                  !SubDubChoice.isMultiAudio(stream)) {
                widget.config.onKindPicked?.call(groupKind);
              }
              widget.config.onPick([stream, ...all.where((s) => s != stream)]);
            },
      child: Opacity(
        opacity: blocked ? 0.4 : 1,
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Quality as the title with the server beside it, the details under it (as add-on streams are
                  // listed).
                  Row(children: [
                    Text(stream.quality ?? context.l10n.mediaAutoQuality, style: IosType.body.copyWith(color: palette.onSurface)),
                    if (stream.label case final server? when server.isNotEmpty) ...[
                      const SizedBox(width: 6),
                      Flexible(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: ShapeDecoration(
                            color: palette.onSurface.withValues(alpha: 0.08),
                            shape: const StadiumBorder(),
                          ),
                          child: Text(
                            server,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: IosType.caption2.bold.copyWith(color: palette.secondaryText),
                          ),
                        ),
                      ),
                    ],
                  ]),
                  Text(detail, maxLines: 2, overflow: TextOverflow.ellipsis, style: IosType.caption.copyWith(color: palette.secondaryText)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _entrySection() {
    final palette = context.palette;
    final accent = palette.readableAccent(palette.background);
    Widget link(String text, VoidCallback onTap) => GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Text(text, style: IosType.caption.semibold.copyWith(color: accent)),
      ),
    );
    final entry = _entry;
    switch (entry) {
      case null:
        return const SizedBox.shrink();
      case ServerEntryMatched():
        return GroupedSection(
          children: [
            Padding(
              padding: const EdgeInsets.all(Spacing.l),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(context.l10n.mediaMatchedEntry(entry.title, entry.source), maxLines: 2, style: IosType.subheadline.semibold.copyWith(color: palette.onSurface)),
                  const SizedBox(height: 4),
                  Text(entry.confidence, style: IosType.caption.copyWith(color: palette.secondaryText)),
                  if (entry.canChoose && widget.config.chooseEntryManually != null) link(context.l10n.mediaNotRightChooseAnother, _chooseManually),
                ],
              ),
            ),
          ],
        );
      case ServerEntryNotFound():
        return GroupedSection(
          children: [
            Padding(
              padding: const EdgeInsets.all(Spacing.l),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(context.l10n.mediaCouldNotFindOn(entry.title, entry.source), style: IosType.subheadline.semibold.copyWith(color: palette.onSurface)),
                  if (widget.config.chooseEntryManually != null) link(context.l10n.mediaChooseManually, _chooseManually),
                ],
              ),
            ),
          ],
        );
      case ServerEntrySearch():
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(Spacing.xl, 0, Spacing.xl, Spacing.s),
              child: Row(
                children: [
                  Icon(CupertinoIcons.exclamationmark_triangle, size: 14, color: palette.secondaryText),
                  const SizedBox(width: 6),
                  Expanded(child: Text(entry.label, style: IosType.footnote.copyWith(color: palette.secondaryText))),
                ],
              ),
            ),
            GroupedSection(
              children: [
                for (final item in entry.results)
                  PressableRow(
                    onTap: () => _pickEntry(item),
                    child: Text(item.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: IosType.body.copyWith(color: palette.onSurface)),
                  ),
                if (entry.results.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(Spacing.l),
                    child: Text(context.l10n.mediaNoResultsOn(entry.source), style: IosType.body.copyWith(color: palette.secondaryText)),
                  ),
              ],
            ),
          ],
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final streams = _streams;
    final entry = _entry;
    final waitsForChoice = entry is ServerEntryNotFound || entry is ServerEntrySearch;
    return Stack(
      children: [
        SettingsPage(
          title: widget.source.name,
          previousTitle: context.l10n.mediaWhereToWatch,
          children: [
            // The source being asked, with its real icon and kind, as the add-on groups are headed (iOS
            // `sourceHeader`).
            GroupedSection(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 12),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: SourceLabel(
                      name: widget.source.name,
                      kind: widget.source.kind,
                      iconUrl: widget.source.iconUrl,
                      size: 26,
                      textStyle: IosType.body.semibold.copyWith(color: context.palette.onSurface),
                    ),
                  ),
                ),
              ],
            ),
            _entrySection(),
            if (streams != null) ...[
              for (final group in _groups(streams))
                GroupedSection(
                  header: SubDubChoice.title(group.kind),
                  children: [for (final stream in group.streams) _row(stream, group.kind, streams)],
                ),
              if (streams.isEmpty)
                EmptyNote(
                  icon: CupertinoIcons.exclamationmark_circle,
                  title: context.l10n.mediaNoStreams,
                  message: context.l10n.mediaNoStreamsFor(widget.config.episode.numberLabel),
                ),
            ] else if (_error != null)
              EmptyNote(icon: CupertinoIcons.exclamationmark_triangle, title: context.l10n.mediaCouldNotCheck, message: _error!),
          ],
        ),
        if (_loading && streams == null && _error == null && !waitsForChoice)
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const CupertinoActivityIndicator(radius: 14),
                const SizedBox(height: 10),
                Text(context.l10n.mediaCheckingSource(widget.source.name), style: IosType.subheadline.copyWith(color: context.palette.secondaryText)),
              ],
            ),
          ),
      ],
    );
  }
}

/// Closes the whole picker sheet from any page of its own navigator.
class _PickerClose extends InheritedWidget {
  const _PickerClose({required this.close, required super.child});

  final VoidCallback close;

  static VoidCallback? of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<_PickerClose>()?.close;

  @override
  bool updateShouldNotify(_PickerClose oldWidget) => false;
}
