/// A media source's own listing (iOS `MediaSourceView`, `MediaSourceRowView`, `MediaItemGrid`): its `getHome` rows (a
/// row with an id opens all of it), search with paging as you type, and a poster grid whose last cells load the next
/// page. Opened with [pushMediaSource] from Browse's source rows.
library;

import '../sources/source_group_rows.dart';
import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/media_records.dart';
import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/search_field.dart';
import '../../design/widgets/sf_symbol.dart';
import '../../design/widgets/states.dart';
import '../../sources/media/media_errors.dart';
import '../../sources/media/media_models.dart';
import '../../sources/media/media_providers.dart';
import '../../sources/media/media_source_host.dart';
import '../browse/browse_prefs.dart';
import '../details/details_hooks.dart';
import '../media_show/detail/media_detail_screen.dart' show pushTitle;
import '../media_show/discover/discover_screen.dart' show MediaItemCaption;
import '../media_show/media_target.dart';
import '../media_show/media_widgets.dart';
import '../../design/widgets/yorin_nav_bar.dart';
import '../../design/widgets/yorin_page_route.dart';
import '../../l10n/l10n.dart';

/// A settings page for a source that declares settings; the media sources feature provides the builder.
final mediaSourceSettingsBuilderProvider = Provider<Widget Function(int sourceId)?>((ref) => null);

/// Opens [sourceId]'s listing on the current navigator.
Future<void> pushMediaSource(BuildContext context, int sourceId) => Navigator.of(context).push(
      YorinPageRoute<void>(
        builder: (_) => SwitchingSource(sourceId: sourceId, builder: (id) => MediaSourceScreen(sourceId: id)),
      ),
    );

/// A paged list of [MediaItem]s: search results or one home row. Stops when a page comes back empty or repeats.
class MediaPager extends ChangeNotifier {
  List<MediaItem> _items = const [];
  var _loading = false;
  var _exhausted = false;
  var _page = 0;
  String? _error;
  ChallengeRequired? _challenge;
  Future<List<MediaItem>> Function(int page)? _fetch;
  var _generation = 0;

  List<MediaItem> get items => _items;
  bool get loading => _loading;
  bool get exhausted => _exhausted;
  String? get error => _error;

  /// Set when the site showed a Cloudflare or captcha check.
  ChallengeRequired? get challenge => _challenge;

  Future<void> reset(Future<List<MediaItem>> Function(int page) fetch) async {
    _fetch = fetch;
    _generation++;
    _items = const [];
    _page = 0;
    _exhausted = false;
    _error = null;
    _challenge = null;
    _loading = false;
    notifyListeners();
    await loadMore();
  }

  Future<void> loadMore() async {
    final fetch = _fetch;
    if (fetch == null || _loading || _exhausted) return;
    final generation = _generation;
    _loading = true;
    notifyListeners();
    try {
      final next = await fetch(_page + 1);
      if (generation != _generation) return;
      final known = {for (final i in _items) i.url};
      final fresh = [for (final i in next) if (!known.contains(i.url)) i];
      if (fresh.isEmpty) {
        _exhausted = true;
      } else {
        _page += 1;
        _items = [..._items, ...fresh];
      }
    } on ChallengeRequired catch (c) {
      if (generation != _generation) return;
      _challenge = c;
      _exhausted = true;
    } on Object catch (e) {
      if (generation != _generation) return;
      _error = '$e';
      _exhausted = true;
    } finally {
      if (generation == _generation) {
        _loading = false;
        notifyListeners();
      }
    }
  }
}

MediaTarget _target(MediaItem item, int sourceId) =>
    MediaTarget(sourceId: sourceId, url: item.url, title: item.title, coverUrl: item.cover, kind: MediaKind.anime);

Future<MediaSourceHost?> _host(WidgetRef ref, int sourceId) async {
  final manager = await ref.read(mediaSourceManagerProvider.future);
  return manager.host(sourceId);
}

String _sourceName(WidgetRef ref, int sourceId) {
  final installed = ref.watch(installedMediaSourcesProvider).value ?? const [];
  for (final s in installed) {
    if (s.id == sourceId) return s.entry.name;
  }
  return currentL10n().mediaSourceFallback;
}

/// The check page of a site: "Open in WebView" when this build has one.
class _ChallengeNotice extends ConsumerWidget {
  const _ChallengeNotice({required this.challenge, required this.onPassed});
  final ChallengeRequired challenge;
  final VoidCallback onPassed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final platform = ref.watch(detailsPlatformProvider);
    return EmptyStateView(
      icon: CupertinoIcons.shield,
      title: context.l10n.mediaCheckNeeded,
      message: context.l10n.mediaCloudflareCheck(challenge.host),
      actions: [
        if (platform.canOpenWebView)
          CupertinoButton.filled(
            borderRadius: BorderRadius.circular(20),
            onPressed: () async {
              await platform.openWebView(context, challenge.url, title: challenge.host);
              onPassed();
            },
            child: Text(context.l10n.mediaOpenInWebView),
          ),
        CupertinoButton(onPressed: onPassed, child: Text(context.l10n.mediaTryAgain)),
      ],
    );
  }
}

class MediaSourceScreen extends ConsumerStatefulWidget {
  const MediaSourceScreen({super.key, required this.sourceId});
  final int sourceId;

  @override
  ConsumerState<MediaSourceScreen> createState() => _MediaSourceScreenState();
}

class _MediaSourceScreenState extends ConsumerState<MediaSourceScreen> {
  final _query = TextEditingController();
  final _search = MediaPager();
  List<MediaHomeSection> _sections = const [];
  var _loading = true;
  String? _error;
  ChallengeRequired? _challenge;
  var _searching = false;
  var _searchedText = '';
  Timer? _debounce;

  /// The large title has scrolled under the bar, which then shows the name inline.
  var _collapsed = false;

  bool _onScroll(ScrollNotification notification) {
    if (notification.depth != 0) return false;
    final collapsed = notification.metrics.pixels >= NavBarMetrics.largeTitleHeight - 8;
    if (collapsed != _collapsed) setState(() => _collapsed = collapsed);
    return false;
  }

  @override
  void initState() {
    super.initState();
    // Remember it as the last used media source.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(intSettingProvider(BrowseKeys.lastMedia).notifier).set(widget.sourceId);
    });
    _loadHome();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<void> _loadHome() async {
    setState(() {
      _loading = true;
      _challenge = null;
    });
    final host = await _host(ref, widget.sourceId);
    if (!mounted) return;
    if (host == null) {
      setState(() {
        _error = context.l10n.mediaSourceNotInstalledShort;
        _loading = false;
      });
      return;
    }
    try {
      final home = await host.getHome();
      if (!mounted) return;
      setState(() {
        _sections = [for (final s in home) if (s.items.isNotEmpty) s];
        _error = null;
      });
      _challengeOpened = false;
    } on ChallengeRequired catch (c) {
      if (mounted) setState(() => _challenge = c);
      _openChallenge(c);
    } on Object catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Whether the check's WebView opened by itself since the last load that got through.
  bool _challengeOpened = false;

  /// iOS `webViewSheet(page: challenge)`: a Cloudflare check opens the WebView by itself, and the page loads again
  /// when it closes. A second check in a row waits for the notice's button instead of opening again.
  void _openChallenge(ChallengeRequired challenge) {
    if (_challengeOpened) return;
    final platform = ref.read(detailsPlatformProvider);
    if (!platform.canOpenWebView) return;
    _challengeOpened = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await platform.openWebView(context, challenge.url, title: challenge.host);
      if (mounted) await _loadHome();
    });
  }

  Uri? _site(MediaSourceHost? host) {
    final url = Uri.tryParse(host?.description.info.baseUrl ?? '');
    return url != null && url.scheme.startsWith('http') ? url : null;
  }

  /// iOS `webViewSheet(page: $webPage)`: the source's site in the in-app browser. Once it closes the cookies and
  /// User-Agent are handed over, so a home that failed or came back empty loads again.
  Future<void> _openWebView(Uri url) async {
    await ref.read(detailsPlatformProvider).openWebView(context, url, title: _sourceName(ref, widget.sourceId));
    if (mounted && (_error != null || _sections.isEmpty)) await _loadHome();
  }

  void _onChanged(String value) {
    final text = value.trim();
    _debounce?.cancel();
    if (text.isEmpty) {
      setState(() {
        _searching = false;
        _searchedText = '';
      });
      return;
    }
    if (text.length < 2) return;
    // iOS `UnifiedSearchView.debounce`: 600 ms.
    _debounce = Timer(const Duration(milliseconds: 600), () {
      if (mounted && text != _searchedText) _runSearch();
    });
  }

  Future<void> _runSearch() async {
    final text = _query.text.trim();
    if (text.isEmpty) return;
    setState(() {
      _searching = true;
      _searchedText = text;
    });
    final host = await _host(ref, widget.sourceId);
    if (!mounted) return;
    if (host == null) return;
    await _search.reset((page) => host.search(text, page: page));
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final name = _sourceName(ref, widget.sourceId);
    final settings = ref.watch(mediaSourceSettingsBuilderProvider);
    final host = ref.watch(mediaSourceManagerProvider).value?.host(widget.sourceId);
    final hasSettings = settings != null && (host?.description.settings.isNotEmpty ?? false);
    // iOS `MediaSourceView.toolbar`: Open in WebView when the source has a site and this build has a WebView.
    final site = ref.watch(detailsPlatformProvider).canOpenWebView ? _site(host) : null;

    final textTheme = CupertinoTheme.of(context).textTheme;
    // iOS: the default (large) navigation title, `.searchable` in the bar's drawer under it, and a `gearshape` button.
    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      navigationBar: YorinNavigationBar(
        middle: SourceLanguageTitle(
          sourceId: widget.sourceId,
          kind: SourceTitleKind.media,
          title: name,
          plain: AnimatedOpacity(
            opacity: _collapsed ? 1 : 0,
            duration: const Duration(milliseconds: 180),
            child: ExcludeSemantics(excluding: !_collapsed, child: Text(name)),
          ),
        ),
        backgroundColor: palette.background.withValues(alpha: 0.92),
        border: null,
        trailing: site == null && !hasSettings
            ? null
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (site != null)
                    Semantics(
                      label: context.l10n.mediaOpenInWebView,
                      button: true,
                      excludeSemantics: true,
                      child: CupertinoButton(
                        padding: EdgeInsets.zero,
                        onPressed: () => _openWebView(site),
                        child: SfSymbol('globe', size: 19, color: palette.primary, fallback: CupertinoIcons.globe),
                      ),
                    ),
                  if (hasSettings)
                    Semantics(
                      label: context.l10n.mediaSourceSettings,
                      button: true,
                      excludeSemantics: true,
                      child: CupertinoButton(
                        padding: EdgeInsets.zero,
                        onPressed: () => Navigator.of(context).push(
                          YorinPageRoute<void>(
                            title: context.l10n.mediaSourceSettings,
                            builder: (_) => settings(widget.sourceId),
                          ),
                        ),
                        child: SfSymbol('gearshape', size: 19, color: palette.primary, fallback: CupertinoIcons.gear),
                      ),
                    ),
                ],
              ),
      ),
      child: SafeArea(
        bottom: false,
        child: NotificationListener<ScrollNotification>(
          onNotification: _onScroll,
          child: NestedScrollView(
            headerSliverBuilder: (context, _) => [
              SliverToBoxAdapter(
                child: SizedBox(
                  height: NavBarMetrics.largeTitleHeight,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(
                      NavBarMetrics.edge,
                      NavBarMetrics.largeTitleTop,
                      NavBarMetrics.edge,
                      0,
                    ),
                    child: Align(
                      alignment: Alignment.topLeft,
                      child: Semantics(
                        header: true,
                        child: Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.navLargeTitleTextStyle.copyWith(color: palette.onSurface),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: SearchFieldRow(
                  controller: _query,
                  placeholder: context.l10n.mediaSearchName(name),
                  onChanged: _onChanged,
                  onSubmitted: (_) => _runSearch(),
                ),
              ),
            ],
            body: _searching ? _ItemGrid(sourceId: widget.sourceId, pager: _search) : _home(context),
          ),
        ),
      ),
    );
  }

  Widget _home(BuildContext context) {
    final palette = context.palette;
    Widget message(Widget child) => CustomScrollView(
      slivers: [
        CupertinoSliverRefreshControl(onRefresh: _loadHome),
        SliverFillRemaining(hasScrollBody: false, child: child),
      ],
    );
    if (_challenge != null) {
      return message(_ChallengeNotice(challenge: _challenge!, onPassed: _loadHome));
    }
    if (_loading && _sections.isEmpty) return const Center(child: CupertinoActivityIndicator());
    if (_error != null && _sections.isEmpty) {
      // iOS `ContentUnavailableView("Couldn't load", systemImage: "wifi.exclamationmark")`, no Retry: pull to
      // refresh loads again.
      return message(
        EmptyStateView(icon: CupertinoIcons.wifi_exclamationmark, title: context.l10n.mediaCouldNotLoad, message: _error),
      );
    }
    if (_sections.isEmpty) {
      return message(
        EmptyStateView(
          icon: CupertinoIcons.search,
          title: context.l10n.mediaSearchToStart,
          message: context.l10n.mediaNoHomePage,
        ),
      );
    }
    return CustomScrollView(
      slivers: [
        CupertinoSliverRefreshControl(onRefresh: _loadHome),
        SliverPadding(
          padding: const EdgeInsets.only(top: Spacing.m, bottom: 40),
          sliver: SliverList.builder(
            itemCount: _sections.length,
            itemBuilder: (context, i) {
              final section = _sections[i];
              final rowId = section.id;
              return Padding(
                padding: const EdgeInsets.only(bottom: 22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(Spacing.l, 0, Spacing.l, 10),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(section.title, style: IosType.title3.semibold.copyWith(color: palette.onSurface)),
                          ),
                          if (rowId != null)
                            CupertinoButton(
                              padding: EdgeInsets.zero,
                              minimumSize: const Size(44, 30),
                              onPressed: () => Navigator.of(context).push(
                                YorinPageRoute<void>(
                                  builder: (_) => MediaSourceRowScreen(sourceId: widget.sourceId, rowId: rowId, title: section.title),
                                ),
                              ),
                              child: Text(context.l10n.mediaSeeAll, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: palette.primary)),
                            ),
                        ],
                      ),
                    ),
                    SizedBox(
                      height: 250,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
                        itemCount: section.items.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 12),
                        itemBuilder: (context, j) {
                          final item = section.items[j];
                          return SizedBox(
                            width: 118,
                            child: MediaPosterCell(
                              title: item.title,
                              coverUrl: item.cover,
                              subtitle: MediaItemCaption.text(item),
                              onTap: () => pushTitle(context, _target(item, widget.sourceId)),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// One home row, all of it, paged through `getHomePage`.
class MediaSourceRowScreen extends ConsumerStatefulWidget {
  const MediaSourceRowScreen({super.key, required this.sourceId, required this.rowId, required this.title});
  final int sourceId;
  final String rowId;
  final String title;

  @override
  ConsumerState<MediaSourceRowScreen> createState() => _MediaSourceRowScreenState();
}

class _MediaSourceRowScreenState extends ConsumerState<MediaSourceRowScreen> {
  final _pager = MediaPager();

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void dispose() {
    _pager.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    final host = await _host(ref, widget.sourceId);
    if (!mounted || host == null) return;
    await _pager.reset((page) => host.getHomePage(widget.rowId, page));
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      navigationBar: YorinNavigationBar(
        middle: Text(widget.title),
        backgroundColor: palette.background.withValues(alpha: 0.92),
        border: null,
      ),
      child: SafeArea(child: _ItemGrid(sourceId: widget.sourceId, pager: _pager, onChallengePassed: _start)),
    );
  }
}

/// A poster grid over a pager; the last cells load the next page.
class _ItemGrid extends StatelessWidget {
  const _ItemGrid({required this.sourceId, required this.pager, this.onChallengePassed});
  final int sourceId;
  final MediaPager pager;
  final VoidCallback? onChallengePassed;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return ListenableBuilder(
      listenable: pager,
      builder: (context, _) {
        final items = pager.items;
        final challenge = pager.challenge;
        if (challenge != null) {
          return _ChallengeNotice(
            challenge: challenge,
            onPassed: () {
              HapticFeedback.selectionClick();
              onChallengePassed?.call();
            },
          );
        }
        if (items.isEmpty && !pager.loading) {
          final error = pager.error;
          return error != null
              ? ErrorStateView(message: error)
              : EmptyStateView(icon: CupertinoIcons.search, title: context.l10n.mediaNoResults, message: context.l10n.mediaTryDifferentSearch);
        }
        return CustomScrollView(
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.all(Spacing.l),
              sliver: SliverGrid.builder(
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 130,
                  mainAxisSpacing: Spacing.m,
                  crossAxisSpacing: Spacing.m,
                  childAspectRatio: 0.52,
                ),
                itemCount: items.length,
                itemBuilder: (context, i) {
                  final item = items[i];
                  if (i >= items.length - 3) scheduleMicrotask(pager.loadMore);
                  return MediaPosterCell(
                    title: item.title,
                    coverUrl: item.cover,
                    subtitle: MediaItemCaption.text(item),
                    onTap: () => pushTitle(context, _target(item, sourceId)),
                  );
                },
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 24),
                child: pager.loading
                    ? const Center(child: CupertinoActivityIndicator())
                    : pager.error != null && items.isNotEmpty
                    ? Padding(
                        padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
                        child: Text(pager.error!, style: IosType.footnote.copyWith(color: palette.secondaryText)),
                      )
                    : const SizedBox.shrink(),
              ),
            ),
          ],
        );
      },
    );
  }
}
