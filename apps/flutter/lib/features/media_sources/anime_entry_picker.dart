/// "Not right? Choose another" / "Choose manually" in Where to watch (port of `AnimeEntryPicker` in
/// `App/Media/AnimeSourceMatch.swift`): the source's own search for the title, best AniList score first, editable.
library;

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';

import '../../design/theme.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/page_sheet.dart';
import '../../design/widgets/yorin_nav_bar.dart';
import '../../sources/media/media_models.dart';
import '../../sources/media/media_source_host.dart';
import '../media_show/catalog/catalog_models.dart';
import '../media_show/media_widgets.dart' show MediaPoster;
import 'anime_where_to_watch.dart';
import '../../design/widgets/search_field.dart' show ScrollQuiet;
import '../../l10n/l10n.dart';

/// Shows the picker as a sheet; resolves the picked entry, or null on Cancel.
Future<MediaItem?> showAnimeEntryPicker(
  BuildContext context, {
  required MediaSourceHost host,
  required String sourceName,
  required String title,
  CatalogMedia? catalog,
}) =>
    Navigator.of(context).push<MediaItem>(pageSheetRoute<MediaItem>(
      (_) => AnimeEntryPicker(host: host, sourceName: sourceName, title: title, catalog: catalog),
    ));

class AnimeEntryPicker extends StatefulWidget {
  const AnimeEntryPicker({super.key, required this.host, required this.sourceName, required this.title, this.catalog});

  final MediaSourceHost host;
  final String sourceName;
  final String title;
  final CatalogMedia? catalog;

  @override
  State<AnimeEntryPicker> createState() => _AnimeEntryPickerState();
}

class _AnimeEntryPickerState extends State<AnimeEntryPicker> {
  late final _query = TextEditingController(text: widget.catalog?.romaji ?? widget.title);
  List<MediaItem>? _results;
  String? _error;
  var _search = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_run());
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    final text = _query.text.trim();
    if (text.isEmpty) return;
    final search = ++_search;
    setState(() {
      _results = null;
      _error = null;
    });
    try {
      final found = await AnimeSourceMatch.search(widget.host, text, widget.catalog);
      if (!mounted || search != _search) return;
      setState(() => _results = found);
    } on Object catch (e) {
      if (!mounted || search != _search) return;
      setState(() => _error = '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final results = _results;
    final error = _error;
    Widget centered(String head, String? body) => Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(mainAxisSize: MainAxisSize.min, spacing: 6, children: [
              Text(head, textAlign: TextAlign.center, style: IosType.headline.copyWith(color: palette.onSurface)),
              if (body != null) Text(body, textAlign: TextAlign.center, style: IosType.subheadline.copyWith(color: palette.secondaryText)),
            ]),
          ),
        );
    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      navigationBar: YorinNavigationBar(
        automaticallyImplyLeading: false,
        backgroundColor: palette.background,
        leading: CupertinoButton(
          padding: EdgeInsets.zero,
          minimumSize: const Size(44, 44),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.l10n.commonCancel, style: IosType.body.copyWith(color: palette.primary)),
        ),
        middle: Text(widget.sourceName),
      ),
      child: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: ScrollQuiet(child: CupertinoSearchTextField(controller: _query, onSubmitted: (_) => unawaited(_run()))),
          ),
          Expanded(
            child: error != null
                ? centered(context.l10n.mediaCouldNotSearch, error)
                : results == null
                    ? const Center(child: CupertinoActivityIndicator())
                    : results.isEmpty
                        ? centered(context.l10n.mediaNoResultsFor(_query.text), null)
                        : ListView.separated(
                            itemCount: results.length,
                            separatorBuilder: (_, _) =>
                                Container(height: 0.5, margin: const EdgeInsets.only(left: 72), color: palette.separator),
                            itemBuilder: (context, i) {
                              final item = results[i];
                              return GestureDetector(
                                key: Key('anime.entry.$i'),
                                behavior: HitTestBehavior.opaque,
                                onTap: () => Navigator.of(context).pop(item),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                                  child: Row(children: [
                                    SizedBox(width: 44, child: MediaPoster(title: item.title, coverUrl: item.cover, radius: 6)),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Text(item.title,
                                          maxLines: 2, overflow: TextOverflow.ellipsis, style: IosType.body.copyWith(color: palette.onSurface)),
                                    ),
                                  ]),
                                ),
                              );
                            },
                          ),
          ),
        ]),
      ),
    );
  }
}
