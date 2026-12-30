/// The Cast, Relations, Details and More like this tabs (port of `ShowTabs.swift`, `ShowMoreLikeThis.swift`).
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../design/theme.dart';
import '../../../design/widgets/ios_type.dart';
import '../media_widgets.dart';
import 'anilist_show.dart';
import 'show_info.dart';
import 'show_parts.dart';
import 'tmdb_client.dart';
import '../../../l10n/l10n.dart';

class ShowAvatar extends StatelessWidget {
  const ShowAvatar({super.key, required this.url, required this.size});
  final String? url;
  final double size;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return ExcludeSemantics(
      child: ClipOval(
        child: Container(
          width: size,
          height: size,
          color: palette.onSurface.withValues(alpha: 0.08),
          child: url == null
              ? Icon(CupertinoIcons.person_fill, size: size * 0.5, color: palette.secondaryText)
              : MediaImage(url: url, seed: url!),
        ),
      ),
    );
  }
}

class ShowCastTab extends StatefulWidget {
  const ShowCastTab({super.key, this.characters = const [], this.people = const [], this.names = const []});
  final List<ShowCharacter> characters;
  final List<TmdbCastMember> people;
  final List<String> names;

  @override
  State<ShowCastTab> createState() => _ShowCastTabState();
}

class _ShowCastTabState extends State<ShowCastTab> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    const pad = EdgeInsets.symmetric(horizontal: 20, vertical: 8);
    final rows = <Widget>[];
    if (widget.characters.isEmpty && widget.people.isNotEmpty) {
      for (final p in widget.people) {
        rows.add(Padding(
          padding: pad,
          child: Row(children: [
            ShowAvatar(url: p.profileUrl, size: 48),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.subheadline.semibold.copyWith(color: palette.onSurface)),
                if (p.character != null)
                  Text(p.character!, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.footnote.copyWith(color: palette.secondaryText)),
              ]),
            ),
          ]),
        ));
      }
    } else if (widget.characters.isEmpty) {
      for (final n in widget.names) {
        rows.add(Padding(
          padding: pad,
          child: Row(children: [
            const ShowAvatar(url: null, size: 40),
            const SizedBox(width: 14),
            Expanded(child: Text(n, style: IosType.subheadline.semibold.copyWith(color: palette.onSurface))),
          ]),
        ));
      }
    } else {
      final shown = _expanded ? widget.characters : widget.characters.take(10).toList();
      for (final c in shown) {
        rows.add(_characterRow(context, c, pad));
      }
      if (!_expanded && widget.characters.length > 10) {
        rows.add(Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
          child: GestureDetector(
            onTap: () => setState(() => _expanded = true),
            child: Container(
              height: 44,
              alignment: Alignment.center,
              decoration: ShapeDecoration(shape: const StadiumBorder(), color: palette.onSurface.withValues(alpha: 0.07)),
              child: Text(context.l10n.mediaShowAllCount(widget.characters.length),
                  style: IosType.subheadline.semibold.copyWith(color: palette.onSurface)),
            ),
          ),
        ));
      }
    }
    return Padding(padding: const EdgeInsets.only(top: 8), child: Column(children: rows));
  }

  Widget _characterRow(BuildContext context, ShowCharacter c, EdgeInsets pad) {
    final palette = context.palette;
    final role = AniListShowClient.humanize(c.role);
    return Padding(
      padding: pad,
      child: Row(children: [
        ShowAvatar(url: c.person.image, size: 48),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(c.person.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.subheadline.semibold.copyWith(color: palette.onSurface)),
            if (role != null) Text(role, style: IosType.footnote.copyWith(color: palette.secondaryText)),
          ]),
        ),
        const SizedBox(width: 8),
        if (c.voiceActor != null) ...[
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 120),
              child: Text(c.voiceActor!.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.subheadline.copyWith(color: palette.onSurface)),
            ),
            Text(context.l10n.mediaJapanese, style: IosType.footnote.copyWith(color: palette.secondaryText)),
          ]),
          const SizedBox(width: 14),
          ShowAvatar(url: c.voiceActor!.image, size: 40),
        ],
      ]),
    );
  }
}

class ShowRelationsTab extends StatelessWidget {
  const ShowRelationsTab({super.key, required this.relations, required this.resolving, required this.onOpen});
  final List<ShowRelation> relations;
  final int? resolving;
  final ValueChanged<ShowRelation> onOpen;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(children: [
        for (final r in relations)
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: resolving == null ? () => onOpen(r) : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
              child: Row(children: [
                SizedBox(width: 52, height: 74, child: MediaPoster(title: r.title, coverUrl: r.cover, radius: 6)),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(AniListShowClient.humanize(r.relation) ?? context.l10n.mediaRelated,
                        style: IosType.caption.copyWith(fontWeight: FontWeight.w500, color: palette.secondaryText)),
                    const SizedBox(height: 3),
                    Text(r.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: IosType.subheadline.semibold.copyWith(color: palette.onSurface)),
                    Builder(builder: (_) {
                      final meta = [
                        AniListShowClient.humanize(r.format),
                        r.year?.toString(),
                        AniListShowClient.humanize(r.status),
                      ].whereType<String>().join(' · ');
                      return meta.isEmpty ? const SizedBox.shrink() : Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Text(meta, style: IosType.footnote.copyWith(color: palette.secondaryText)),
                      );
                    }),
                  ]),
                ),
                if (resolving == r.anilistId) const CupertinoActivityIndicator(),
              ]),
            ),
          ),
      ]),
    );
  }
}

class ShowDetailsTab extends StatelessWidget {
  const ShowDetailsTab({super.key, required this.details});
  final ShowDetails details;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (details.rows.isNotEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(color: palette.onSurface.withValues(alpha: 0.05), borderRadius: BorderRadius.circular(14)),
            child: Column(children: [
              for (var i = 0; i < details.rows.length; i++) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(details.rows[i].label, style: IosType.subheadline.copyWith(color: palette.secondaryText)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(details.rows[i].value,
                          textAlign: TextAlign.right, style: IosType.subheadline.copyWith(color: palette.onSurface)),
                    ),
                  ]),
                ),
                if (i < details.rows.length - 1) Container(height: 0.5, color: palette.onSurface.withValues(alpha: 0.08)),
              ],
            ]),
          ),
        if (details.genres.isNotEmpty) ..._chips(context.l10n.mediaGenres, details.genres),
        if (details.tags.isNotEmpty) ..._chips(context.l10n.mediaTags, details.tags),
        if (details.alsoKnownAs.isNotEmpty) ...[
          const SizedBox(height: 22),
          ShowSectionTitle(context.l10n.mediaAlsoKnownAs),
          for (final n in details.alsoKnownAs)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(n, style: IosType.subheadline.copyWith(color: palette.secondaryText)),
            ),
        ],
        if (details.links.isNotEmpty) ...[
          const SizedBox(height: 22),
          ShowSectionTitle(context.l10n.mediaLinks),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final l in details.links)
              ShowChip(l.site, trailing: CupertinoIcons.arrow_up_right, onTap: () => _open(l.url)),
          ]),
        ],
      ]),
    );
  }

  static Future<void> _open(String url) async {
    final uri = Uri.tryParse(url);
    if (uri != null) await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  List<Widget> _chips(String title, List<String> items) => [
        const SizedBox(height: 22),
        ShowSectionTitle(title),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [for (final i in items) ShowChip(i)]),
      ];
}

/// A title in More like this.
class ShowSimilarTitle {
  const ShowSimilarTitle({
    required this.id,
    required this.title,
    this.year,
    this.posterUrl,
    required this.isMovie,
    this.imdbId,
    this.tmdb,
  });

  final String id;
  final String title;
  final int? year;
  final String? posterUrl;
  final bool isMovie;
  final String? imdbId;
  final TmdbTitle? tmdb;
}

class ShowMoreLikeThisTab extends StatelessWidget {
  const ShowMoreLikeThisTab({super.key, required this.titles, required this.loading, required this.onOpen, this.resolving});
  final List<ShowSimilarTitle>? titles;
  final bool loading;
  final ValueChanged<ShowSimilarTitle> onOpen;
  final String? resolving;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final list = titles;
    if (list == null || (list.isEmpty && loading)) {
      return const Padding(padding: EdgeInsets.only(top: 40), child: Center(child: CupertinoActivityIndicator()));
    }
    if (list.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(top: 40),
        child: Center(child: Text(context.l10n.mediaNothingSimilar, style: IosType.subheadline.copyWith(color: palette.secondaryText))),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
      child: GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          mainAxisSpacing: 16,
          crossAxisSpacing: 10,
          childAspectRatio: 0.5,
        ),
        itemCount: list.length,
        itemBuilder: (context, i) {
          final t = list[i];
          return GestureDetector(
            onTap: resolving == null ? () => onOpen(t) : null,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Stack(alignment: Alignment.center, children: [
                MediaPoster(title: t.title, coverUrl: t.posterUrl),
                if (resolving == t.id) const CupertinoActivityIndicator(),
              ]),
              const SizedBox(height: 5),
              Text(t.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: IosType.caption.copyWith(fontWeight: FontWeight.w500, color: palette.onSurface)),
              if (t.year != null) Text('${t.year}', style: IosType.caption2.copyWith(color: palette.secondaryText)),
            ]),
          );
        },
      ),
    );
  }
}

/// A TMDB recommendation as a More like this entry.
ShowSimilarTitle similarFromTmdb(TmdbTitle t) => ShowSimilarTitle(
      id: 'tmdb:${t.isTv ? 'tv' : 'movie'}:${t.id}',
      title: t.title,
      year: t.year,
      posterUrl: t.posterUrl,
      isMovie: !t.isTv,
      tmdb: t,
    );

/// Metahub's poster and background for an IMDb id (what Stremio shows).
abstract final class StremioPosters {
  static String poster(String imdbId) => 'https://images.metahub.space/poster/medium/$imdbId/img';
  static String background(String imdbId) => 'https://images.metahub.space/background/medium/$imdbId/img';
}

