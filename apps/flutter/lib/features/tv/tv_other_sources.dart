/// "Where to watch" for anime and other-source titles on TV (Android `TvSourcesPicker.kt` over a source list): the
/// same right-hand panel, every row reachable with the D-pad. Its first page lists the add-ons and plugins (anime),
/// the Stremio list and the sources; a source opens its streams grouped Sub, Dub and raw, with the entry found for it
/// (matched, not found, or to pick from its own search). Back goes one page back, then closes the panel.
library;

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';

import '../../design/tokens.dart';
import '../../design/tv/tv.dart';
import '../../domain/media/media.dart' hide StreamProvider;
import '../../l10n/l10n.dart';
import '../media_sources/media_source_picker.dart';
import '../media_sources/play_quick_start.dart';
import '../media_sources/stream_lookup.dart' show lookupErrorText;
import 'tv_sources_picker.dart';

Future<void> showTvMediaSourcePicker(BuildContext context, MediaSourcePickerConfig config) => showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: context.l10n.mediaWhereToWatch,
      barrierColor: const Color(0xB3000000),
      transitionDuration: const Duration(milliseconds: 160),
      pageBuilder: (dialog, _, _) => TvShortcuts(
        child: TvOtherSources(
          config: config,
          quickStart: tvQuickStart(dialog, config.quickStart),
          onPick: (streams) {
            Navigator.of(dialog).pop();
            config.onPick(streams);
          },
        ),
      ),
    );

/// One page of the panel.
sealed class _Page {
  const _Page();
}

class _Root extends _Page {
  const _Root();
}

class _Stremio extends _Page {
  const _Stremio(this.list);
  final StremioListConfig list;
}

class _Server extends _Page {
  const _Server(this.source);
  final PickerSource source;
}

class TvOtherSources extends StatefulWidget {
  const TvOtherSources({super.key, required this.config, required this.onPick, this.quickStart});

  final MediaSourcePickerConfig config;
  final ValueChanged<List<MediaStream>> onPick;
  final PlayQuickStart? quickStart;

  @override
  State<TvOtherSources> createState() => _TvOtherSourcesState();
}

class _TvOtherSourcesState extends State<TvOtherSources> {
  final _pages = <_Page>[const _Root()];

  /// The source row that opened the page being left, so Back puts focus on it again.
  int? _opened;

  List<PickerSource> get _rootSources => widget.config.askAnimeSources ? widget.config.animeSources : widget.config.sources;

  void _push(_Page page) => setState(() => _pages.add(page));

  void _back() {
    if (_pages.length > 1) setState(_pages.removeLast);
  }

  void _pickStremio(StremioListConfig list, List<MediaStream> streams) {
    final kind = streams.firstOrNull?.kind;
    if (list.showsKind && (kind == StreamKind.sub || kind == StreamKind.dub)) list.onKindPicked?.call(kind!);
    widget.onPick(streams);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final config = widget.config;
    final page = _pages.last;
    final String title;
    final Widget body;
    switch (page) {
      case _Root():
        title = config.isMovie ? l10n.mediaWhereToWatch : l10n.mediaWhereToWatchEpisode(config.episode.shortLabel);
        body = _TvSourceRoot(config: config, quickStart: widget.quickStart, onOpen: (source) {
          _opened = _rootSources.indexOf(source);
          _push(source.extensionList != null ? _Stremio(source.extensionList!) : _Server(source));
        }, restore: _opened, onStremio: (list) {
          _opened = null;
          _push(_Stremio(list));
        });
      case _Stremio(:final list):
        title = '${l10n.mediaWhereToWatch}: ${list.title}';
        body = TvStreamList(
          key: ValueKey(list.lookupKey),
          config: list,
          supportsMkv: config.supportsMkv,
          onRememberAddon: config.onRememberAddon,
          onPick: (streams) => _pickStremio(list, streams),
        );
      case _Server(:final source):
        title = source.name;
        body = _TvServerStreams(key: ValueKey('server-${source.id}-${source.name}'), config: config, source: source, onPick: widget.onPick);
    }
    return PopScope(
      canPop: _pages.length <= 1,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: TvPanelShell(title: title, child: body),
    );
  }
}

/// Runs [once] on the first frame a row exists: the first row takes focus once, later changes must not pull it.
mixin _FocusFirst<T extends StatefulWidget> on State<T> {
  final first = FocusNode(debugLabel: 'TvOtherSources first');
  bool _taken = false;

  void focusFirst() {
    if (_taken) return;
    _taken = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) first.requestFocus();
    });
  }

  @override
  void dispose() {
    first.dispose();
    super.dispose();
  }
}

class _TvSourceRoot extends StatefulWidget {
  const _TvSourceRoot({required this.config, this.quickStart, this.restore, required this.onOpen, required this.onStremio});

  final MediaSourcePickerConfig config;
  final PlayQuickStart? quickStart;
  final ValueChanged<PickerSource> onOpen;
  final int? restore;
  final ValueChanged<StremioListConfig> onStremio;

  @override
  State<_TvSourceRoot> createState() => _TvSourceRootState();
}

class _TvSourceRootState extends State<_TvSourceRoot> with _FocusFirst {
  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final layout = TvLayout.of(context);
    final config = widget.config;
    final rows = <Widget>[];
    // Coming back from a source, focus returns to its row; nothing else takes it then.
    var taken = widget.restore != null;
    FocusNode? node() {
      if (taken) return null;
      taken = true;
      return first;
    }

    void stremio(StremioListConfig list, String title, {String? caption}) {
      rows.add(TvPickRow(title: title, subtitle: caption, focusNode: node(), icon: CupertinoIcons.square_stack_3d_up, onSelect: () => widget.onStremio(list)));
    }

    if (widget.quickStart case final quick?) rows.addAll(tvQuickStartRows(context, quick, node));
    final addons = config.animeAddons;
    if (addons != null) stremio(addons, l10n.mediaAddonsPlugins, caption: addons.providerNames);
    final list = config.stremio;
    if (list != null && config.askAnimeSources) stremio(list, list.title);
    final sources = config.askAnimeSources ? config.animeSources : config.sources;
    if (sources.isNotEmpty && (addons != null || list != null)) rows.add(TvPickHeading(l10n.mediaWhereToWatch));
    final restore = widget.restore;
    for (final (index, s) in sources.indexed) {
      rows.add(TvPickRow(
        title: s.name,
        subtitle: s.caption,
        focusNode: restore == null ? node() : (restore == index ? first : null),
        icon: CupertinoIcons.tv,
        onSelect: () => widget.onOpen(s),
      ));
    }
    if (rows.isEmpty) rows.add(TvPickMessage(l10n.mediaNoStreams));
    if (taken) focusFirst();
    return SingleChildScrollView(
      clipBehavior: Clip.none,
      padding: EdgeInsets.only(bottom: layout.px(TvMetrics.safeVertical)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: layout.px(8), children: rows),
    );
  }
}

/// One source's streams for the episode, with the entry found for it.
class _TvServerStreams extends StatefulWidget {
  const _TvServerStreams({super.key, required this.config, required this.source, required this.onPick});

  final MediaSourcePickerConfig config;
  final PickerSource source;
  final ValueChanged<List<MediaStream>> onPick;

  @override
  State<_TvServerStreams> createState() => _TvServerStreamsState();
}

class _TvServerStreamsState extends State<_TvServerStreams> with _FocusFirst {
  List<MediaStream>? _streams;
  String? _error;
  ServerEntry? _entry;
  var _loading = true;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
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
        _error = currentL10n().mediaSourceNotInstalledShort;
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
    final firstKinds = widget.config.preferredKind == StreamKind.dub ? [StreamKind.dub, StreamKind.sub] : [StreamKind.sub, StreamKind.dub];
    return [
      for (final kind in [...firstKinds, StreamKind.raw, StreamKind.unknown])
        if (streams.where((s) => SubDubChoice.effectiveKind(s) == kind).toList() case final matching when matching.isNotEmpty)
          (kind: kind, streams: matching),
    ];
  }

  void _choose(MediaStream stream, StreamKind groupKind, List<MediaStream> all) {
    HapticFeedback.lightImpact();
    if (widget.config.isAnime && (groupKind == StreamKind.sub || groupKind == StreamKind.dub) && !SubDubChoice.isMultiAudio(stream)) {
      widget.config.onKindPicked?.call(groupKind);
    }
    widget.onPick([stream, ...all.where((s) => s != stream)]);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final layout = TvLayout.of(context);
    final rows = <Widget>[];
    var taken = false;
    FocusNode? node() {
      if (taken) return null;
      taken = true;
      return first;
    }

    final entry = _entry;
    final manual = widget.config.chooseEntryManually != null;
    switch (entry) {
      case null:
        break;
      case ServerEntryMatched():
        rows.add(TvPickHeading(l10n.mediaMatchedEntry(entry.title, entry.source)));
        rows.add(TvPickCaption(entry.confidence));
        if (entry.canChoose && manual) {
          rows.add(TvPickRow(title: l10n.mediaNotRightChooseAnother, focusNode: node(), accent: true, icon: CupertinoIcons.search, onSelect: _chooseManually));
        }
      case ServerEntryNotFound():
        rows.add(TvPickHeading(l10n.mediaCouldNotFindOn(entry.title, entry.source)));
        if (manual) {
          rows.add(TvPickRow(title: l10n.mediaChooseManually, focusNode: node(), accent: true, icon: CupertinoIcons.search, onSelect: _chooseManually));
        }
      case ServerEntrySearch():
        rows.add(TvPickHeading(entry.label, accent: true));
        for (final item in entry.results) {
          rows.add(TvPickRow(title: item.title, focusNode: node(), icon: CupertinoIcons.search, onSelect: () => _pickEntry(item)));
        }
        if (entry.results.isEmpty) rows.add(TvPickCaption(l10n.mediaNoResultsOn(entry.source)));
        if (manual) {
          rows.add(TvPickRow(title: l10n.mediaChooseManually, focusNode: node(), accent: true, icon: CupertinoIcons.search, onSelect: _chooseManually));
        }
    }
    final streams = _streams;
    if (streams != null) {
      for (final group in _groups(streams)) {
        rows.add(TvPickHeading(SubDubChoice.title(group.kind)));
        for (final stream in group.streams) {
          final detail = [
            stream.container.name.toUpperCase(),
            stream.audioLang,
            stream.subtitles.isEmpty ? null : '${stream.subtitles.length} subtitles',
          ].whereType<String>().join(' · ');
          final label = stream.label;
          rows.add(TvPickRow(
            title: [stream.quality ?? l10n.mediaAutoQuality, if (label != null && label.isNotEmpty) label].join(' · '),
            subtitle: detail,
            focusNode: node(),
            enabled: stream.container != StreamContainer.mkv || widget.config.supportsMkv,
            onSelect: () => _choose(stream, group.kind, streams),
          ));
        }
      }
      if (streams.isEmpty) {
        rows.add(TvPickHeading(l10n.mediaNoStreams));
        rows.add(TvPickCaption(l10n.mediaNoStreamsFor(widget.config.episode.numberLabel)));
      }
    } else if (_error != null) {
      rows.add(TvPickHeading(l10n.mediaCouldNotCheck));
      rows.add(TvPickCaption(_error!));
      rows.add(TvPickRow(title: l10n.commonRetry, focusNode: node(), accent: true, icon: CupertinoIcons.refresh, onSelect: _load));
    } else if (_loading && !(entry is ServerEntryNotFound || entry is ServerEntrySearch)) {
      rows.add(TvPickMessage(l10n.mediaCheckingSource(widget.source.name)));
    }
    if (taken) focusFirst();
    return SingleChildScrollView(
      clipBehavior: Clip.none,
      padding: EdgeInsets.only(bottom: layout.px(TvMetrics.safeVertical)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: layout.px(8), children: rows),
    );
  }
}
