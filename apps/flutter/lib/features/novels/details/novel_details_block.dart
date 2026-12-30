/// The catalog "Details" block under the head of a title page, and the match sheet behind "Find details" and
/// "Change match" (iOS `NovelDetailsBlock`, `NovelDetailsMatchSheet`, `NovelCatalogDetailsModel`).
library;

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../data/db/novel_records.dart';
import '../../../data/db/providers.dart';
import '../../../design/theme.dart';
import '../../../design/tokens.dart';
import '../../../design/widgets/ios_type.dart';
import '../../../domain/novels/novel_details.dart';
import '../../sources/sheet_frame.dart';
import '../library/novel_components.dart';
import 'novel_catalog_service.dart';
import '../../../design/widgets/bottom_inset.dart';
import '../../../design/widgets/search_field.dart' show ScrollQuiet;
import '../../../l10n/l10n.dart';

/// The catalog details of one novel: loaded on open, re-fetched when stale, linked and unlinked by hand.
class NovelCatalogDetailsNotifier extends Notifier<NovelDetailsStatus?> {
  NovelCatalogDetailsNotifier(this.novelId);
  final int novelId;

  NovelRecord? get _novel => ref.read(novelRepositoryProvider).byId(novelId);

  @override
  NovelDetailsStatus? build() {
    Future.microtask(() => load());
    return null;
  }

  bool get isLinked => switch (state) {
        DetailsStatusLinked() => true,
        _ => false,
      };

  Future<void> load({bool force = false}) async {
    final novel = _novel;
    if (novel == null) return;
    if (force) state = null;
    try {
      final service = await ref.read(novelDetailsServiceProvider.future);
      final status = await service.view(novel, force: force);
      if (ref.mounted) state = status;
    } catch (error) {
      if (ref.mounted) state = DetailsStatusError('$error');
    }
  }

  Future<void> choose(NovelCatalogDetails result) async {
    final novel = _novel;
    if (novel == null) return;
    final service = await ref.read(novelDetailsServiceProvider.future);
    final status = await service.choose(novel, result.catalog, result.id);
    if (ref.mounted) state = status;
  }

  Future<void> unlink() async {
    final novel = _novel;
    if (novel == null) return;
    final service = await ref.read(novelDetailsServiceProvider.future);
    service.unlink(novel);
    if (ref.mounted) state = const DetailsStatusUnlinked();
  }
}

final novelCatalogDetailsProvider =
    NotifierProvider.autoDispose.family<NovelCatalogDetailsNotifier, NovelDetailsStatus?, int>(
  NovelCatalogDetailsNotifier.new,
  name: 'novelCatalogDetails',
);

class NovelDetailsBlock extends StatelessWidget {
  const NovelDetailsBlock({super.key, required this.status, required this.onFind, required this.onRetry});
  final NovelDetailsStatus? status;
  final VoidCallback onFind;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final l10n = context.l10n;
    Widget quiet(String text, String action, VoidCallback onTap, {IconData? icon}) => Row(
          children: [
            if (icon != null) ...[Icon(icon, size: 14, color: context.novelsMuted), const SizedBox(width: 6)],
            Expanded(child: Text(text, style: IosType.footnote.copyWith(color: context.novelsMuted))),
            CupertinoButton(
              padding: EdgeInsets.zero,
              minimumSize: const Size(44, 44),
              onPressed: onTap,
              child: Text(action, style: IosType.footnote.semibold.copyWith(color: context.novelsAccentText)),
            ),
          ],
        );
    switch (status) {
      case null:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.novelsDetailsHeader, style: IosType.headline.copyWith(color: palette.onSurface)),
            for (var i = 0; i < 3; i++)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Container(height: 14, width: 220, decoration: BoxDecoration(color: palette.onSurface.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(4))),
              ),
          ],
        );
      case DetailsStatusNone():
        return quiet(l10n.novelsDetailsNone, l10n.novelsDetailsFind, onFind);
      case DetailsStatusUnlinked():
        return quiet(l10n.novelsDetailsUnlinked, l10n.novelsDetailsFind, onFind);
      case DetailsStatusError():
        return quiet(l10n.novelsDetailsLoadFailed, l10n.commonRetry, onRetry, icon: CupertinoIcons.wifi_slash);
      case DetailsStatusLinked(:final details, :final manual):
        final merged = NovelDetailsPage.merge(const NovelEntryFields(genres: []), details);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (merged.rows.isNotEmpty) ...[
              Row(children: [
                Semantics(header: true, child: Text(l10n.novelsDetailsHeader, style: IosType.headline.copyWith(color: palette.onSurface))),
                if (merged.stars case final stars?) ...[
                  const SizedBox(width: 10),
                  for (var i = 0; i < 5; i++)
                    Icon(
                      i < stars.full ? CupertinoIcons.star_fill : (i == stars.full && stars.half ? CupertinoIcons.star_lefthalf_fill : CupertinoIcons.star),
                      size: 13,
                      color: context.novelsAccent,
                    ),
                ],
              ]),
              const SizedBox(height: 8),
              for (final row in merged.rows)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(width: 110, child: Text(row.label, style: IosType.subheadline.copyWith(color: context.novelsMuted))),
                      Expanded(child: Text(row.value, style: IosType.subheadline.copyWith(color: palette.onSurface))),
                    ],
                  ),
                ),
            ],
            if (merged.source != null)
              CupertinoButton(
                padding: EdgeInsets.zero,
                minimumSize: const Size(44, 44),
                alignment: Alignment.centerLeft,
                onPressed: merged.sourceUrl == null ? null : () => launchUrl(Uri.parse(merged.sourceUrl!), mode: LaunchMode.externalApplication),
                child: Text(merged.source!, style: IosType.footnote.semibold.copyWith(color: context.novelsAccentText)),
              ),
            Text(
              manual ? l10n.novelsDetailsYourMatch(details.title) : l10n.novelsDetailsMatchedAuto(details.title),
              style: IosType.footnote.copyWith(color: context.novelsMuted),
            ),
          ],
        );
    }
  }
}

/// "Find details" / "Change match": search the catalogs, pick one by hand.
Future<void> showNovelMatchSheet(BuildContext context, WidgetRef ref, NovelRecord novel, {required bool isLinked}) =>
    showSourcesSheet<void>(
      context,
      title: isLinked ? context.l10n.novelsDetailsChangeMatch : context.l10n.novelsDetailsFind,
      doneLabel: context.l10n.commonCancel,
      heightFactor: 0.94,
      builder: (sheet) => _MatchSheet(novel: novel, isLinked: isLinked, close: () => Navigator.of(sheet).pop()),
    );

class _MatchSheet extends ConsumerStatefulWidget {
  const _MatchSheet({required this.novel, required this.isLinked, required this.close});
  final NovelRecord novel;
  final bool isLinked;
  final VoidCallback close;

  @override
  ConsumerState<_MatchSheet> createState() => _MatchSheetState();
}

class _MatchSheetState extends ConsumerState<_MatchSheet> {
  late final _query = TextEditingController(text: widget.novel.title);
  Timer? _debounce;
  List<NovelCatalogDetails> _results = const [];
  List<String> _failed = const [];
  bool _searching = true;
  String? _error;
  String? _choosing;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _search(immediately: true);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    super.dispose();
  }

  void _typed() {
    _debounce?.cancel();
    setState(() => _searching = true);
    _debounce = Timer(const Duration(milliseconds: 450), _search);
  }

  Future<void> _search({bool immediately = false}) async {
    final generation = ++_generation;
    setState(() => _searching = true);
    try {
      final service = await ref.read(novelDetailsServiceProvider.future);
      final answer = await service.search(widget.novel, _query.text);
      if (!mounted || generation != _generation) return;
      setState(() {
        _results = answer.results;
        _failed = answer.failed;
        _error = null;
        _searching = false;
      });
    } catch (error) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _results = const [];
        _error = '$error';
        _searching = false;
      });
    }
  }

  Future<void> _choose(NovelCatalogDetails result) async {
    final key = '${result.catalog.raw}:${result.id}';
    setState(() => _choosing = key);
    try {
      await ref.read(novelCatalogDetailsProvider(widget.novel.id ?? -1).notifier).choose(result);
      if (mounted) widget.close();
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = '$error';
          _choosing = null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final current = switch (ref.watch(novelCatalogDetailsProvider(widget.novel.id ?? -1))) {
      DetailsStatusLinked(:final details) => details,
      _ => null,
    };
    return ListView(
      padding: const EdgeInsets.fromLTRB(Spacing.l, 0, Spacing.l, 40).plusBottomInset(context),
      children: [
        ScrollQuiet(child: CupertinoSearchTextField(
          controller: _query,
          placeholder: context.l10n.novelsDetailsSearchPlaceholder,
          autocorrect: false,
          onChanged: (_) => _typed(),
          onSubmitted: (_) => _search(),
        )),
        const SizedBox(height: 12),
        if (_searching && _results.isEmpty)
          const Padding(padding: EdgeInsets.all(24), child: Center(child: CupertinoActivityIndicator()))
        else if (_error != null)
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(CupertinoIcons.wifi_slash, size: 14, color: context.novelsMuted),
              const SizedBox(width: 6),
              Expanded(child: Text(_error!, style: IosType.footnote.copyWith(color: context.novelsMuted))),
            ]),
            NovelCapsuleButton(title: context.l10n.commonRetry, onPressed: _search, filled: false),
          ])
        else if (_results.isEmpty)
          Text(context.l10n.novelsDetailsNoResults, style: IosType.body.copyWith(color: context.novelsMuted)),
        for (final result in _results)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(width: 44, child: NovelCover(title: result.title, coverUrl: result.coverUrl, radius: 4)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(result.title, maxLines: 3, overflow: TextOverflow.ellipsis, style: IosType.subheadline.semibold.copyWith(color: palette.onSurface)),
                      if ([result.authors.firstOrNull, result.year?.toString()].whereType<String>().join(' · ') case final by when by.isNotEmpty)
                        Text(by, style: IosType.footnote.copyWith(color: context.novelsMuted)),
                      Text(result.catalog.label, style: IosType.caption.copyWith(color: context.novelsMuted)),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (current != null && current.catalog == result.catalog && current.id == result.id)
                  Text(context.l10n.novelsDetailsCurrent, style: IosType.footnote.semibold.copyWith(color: context.novelsMuted))
                else if (_choosing == '${result.catalog.raw}:${result.id}')
                  const CupertinoActivityIndicator()
                else
                  NovelCapsuleButton(title: context.l10n.novelsDetailsUseThis, filled: false, onPressed: () => _choose(result)),
              ],
            ),
          ),
        if (_failed.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(context.l10n.novelsDetailsDidNotAnswer(_failed.reduce(context.l10n.novelsDetailsListAnd)), style: IosType.footnote.copyWith(color: context.novelsMuted)),
          ),
      ],
    );
  }
}
