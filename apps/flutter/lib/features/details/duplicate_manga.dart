/// The duplicate check when adding to the library (iOS `DuplicateManga.swift` and `DuplicateMangaDialog.swift`):
/// titles compared the way a reader would, then a sheet listing the library entries that match, with Show entry,
/// Migrate (the migration options inline), Add anyway and Cancel.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/records.dart';
import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/cover_image.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/palette_extras.dart';
import '../../design/widgets/yorin_nav_bar.dart';
import '../../l10n/l10n.dart';
import '../../sources/manga_source.dart';
import '../sources/migration_logic.dart' show MigrationTarget;
import '../sources/migration_screens.dart' show MigrationConfirmSheet;
import '../../design/widgets/page_sheet.dart';

/// Titles compared the way a reader would (iOS `TitleNormalizer`): case, accents, width, punctuation and spacing
/// don't matter, so "Kaguya-sama: Love Is War" and "kaguya sama love is war" are the same series.
abstract final class TitleNormalizer {
  static final _keep = RegExp(r'[\p{L}\p{N}]', unicode: true);

  static String normalize(String title) {
    final out = StringBuffer();
    for (final rune in title.toLowerCase().runes) {
      var r = rune;
      // Full-width ASCII (U+FF01-FF5E) to its narrow form.
      if (r >= 0xFF01 && r <= 0xFF5E) r -= 0xFEE0;
      var char = String.fromCharCode(r).toLowerCase();
      char = _folded[char] ?? char;
      // Letters and digits of any script survive; everything else separates words, and is dropped so "Re:Zero"
      // and "Re Zero" meet.
      if (_keep.hasMatch(char)) out.write(char);
    }
    return out.toString();
  }

  static const _folded = {
    'à': 'a', 'á': 'a', 'â': 'a', 'ã': 'a', 'ä': 'a', 'å': 'a', 'ā': 'a', 'ă': 'a', 'ą': 'a', //
    'ç': 'c', 'ć': 'c', 'č': 'c', 'ĉ': 'c', 'ċ': 'c', 'ď': 'd', 'đ': 'd', //
    'è': 'e', 'é': 'e', 'ê': 'e', 'ë': 'e', 'ē': 'e', 'ĕ': 'e', 'ė': 'e', 'ę': 'e', 'ě': 'e', //
    'ĝ': 'g', 'ğ': 'g', 'ġ': 'g', 'ģ': 'g', 'ĥ': 'h', 'ħ': 'h', //
    'ì': 'i', 'í': 'i', 'î': 'i', 'ï': 'i', 'ĩ': 'i', 'ī': 'i', 'ĭ': 'i', 'į': 'i', 'ı': 'i', //
    'ĵ': 'j', 'ķ': 'k', 'ĺ': 'l', 'ļ': 'l', 'ľ': 'l', 'ŀ': 'l', 'ł': 'l', //
    'ñ': 'n', 'ń': 'n', 'ņ': 'n', 'ň': 'n', //
    'ò': 'o', 'ó': 'o', 'ô': 'o', 'õ': 'o', 'ö': 'o', 'ø': 'o', 'ō': 'o', 'ŏ': 'o', 'ő': 'o', //
    'ŕ': 'r', 'ŗ': 'r', 'ř': 'r', 'ś': 's', 'ŝ': 's', 'ş': 's', 'š': 's', 'ţ': 't', 'ť': 't', 'ŧ': 't', //
    'ù': 'u', 'ú': 'u', 'û': 'u', 'ü': 'u', 'ũ': 'u', 'ū': 'u', 'ŭ': 'u', 'ů': 'u', 'ű': 'u', 'ų': 'u', //
    'ŵ': 'w', 'ý': 'y', 'ÿ': 'y', 'ŷ': 'y', 'ź': 'z', 'ż': 'z', 'ž': 'z', //
  };
}

/// J2K's duplicate check (`getDuplicateLibraryManga`), widened to normalised titles and every source (iOS
/// `DuplicateFinder`).
abstract final class DuplicateFinder {
  /// Library entries that are probably the same series as [manga]: another favourite whose normalised title equals
  /// [manga]'s. Entries on other sources come first.
  static List<MangaRecord> duplicates(MangaRecord manga, Iterable<MangaRecord> library) {
    final wanted = TitleNormalizer.normalize(manga.title);
    if (wanted.isEmpty) return const [];
    final matches = [
      for (final candidate in library)
        if (candidate.favorite && candidate.id != manga.id && TitleNormalizer.normalize(candidate.title) == wanted) candidate,
    ];
    final other = [for (final m in matches) if (m.source != manga.source) m];
    final same = [for (final m in matches) if (m.source == manga.source) m];
    return [...other, ...same];
  }
}

/// What the duplicate sheet ended with.
sealed class DuplicateChoice {
  const DuplicateChoice();
}

class DuplicateCancel extends DuplicateChoice {
  const DuplicateCancel();
}

class DuplicateAddAnyway extends DuplicateChoice {
  const DuplicateAddAnyway();
}

class DuplicateShow extends DuplicateChoice {
  const DuplicateShow(this.manga);
  final MangaRecord manga;
}

class DuplicateMigrated extends DuplicateChoice {
  const DuplicateMigrated();
}

/// Shows the sheet for [matches] of [manga] (on [source]); answers what the reader chose ([DuplicateCancel] when
/// they swiped it away).
Future<DuplicateChoice> showDuplicateSheet(
  BuildContext context, {
  required MangaRecord manga,
  required MangaSource? source,
  required List<MangaRecord> matches,
}) async {
  final choice = await Navigator.of(context, rootNavigator: true).push<DuplicateChoice>(
    pageSheetRoute<DuplicateChoice>((_) => DuplicateMangaSheet(manga: manga, source: source, matches: matches),
    ),
  );
  return choice ?? const DuplicateCancel();
}

/// J2K's "You have an entry in your library with the same name" dialog: the matches with cover and source, then Add
/// anyway, Migrate, Show entry or Cancel.
class DuplicateMangaSheet extends ConsumerStatefulWidget {
  const DuplicateMangaSheet({super.key, required this.manga, required this.source, required this.matches});

  /// The manga being added.
  final MangaRecord manga;
  final MangaSource? source;
  final List<MangaRecord> matches;

  @override
  ConsumerState<DuplicateMangaSheet> createState() => _DuplicateMangaSheetState();
}

class _DuplicateMangaSheetState extends ConsumerState<DuplicateMangaSheet> {
  MangaRecord? _migratingFrom;

  void _finish(DuplicateChoice choice) => Navigator.of(context).pop(choice);

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final from = _migratingFrom;
    final source = widget.source;
    if (from != null && source != null) {
      return CupertinoPageScaffold(
        backgroundColor: palette.background,
        navigationBar: YorinNavigationBar(
          automaticallyImplyLeading: false,
          backgroundColor: palette.background,
          leading: CupertinoButton(
            padding: EdgeInsets.zero,
            minimumSize: const Size(44, 44),
            onPressed: () => setState(() => _migratingFrom = null),
            child: Icon(CupertinoIcons.chevron_back, color: palette.primary),
          ),
          middle: Text(context.l10n.detailsMigrationTitle),
        ),
        child: SafeArea(
          child: MigrationConfirmSheet(
            from: from,
            to: MigrationTarget(source: source, manga: widget.manga.sourceManga),
            onDone: () => _finish(const DuplicateMigrated()),
          ),
        ),
      );
    }
    final card = palette.card(dark: context.isDark);
    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      navigationBar: YorinNavigationBar(
        automaticallyImplyLeading: false,
        backgroundColor: palette.background,
        leading: CupertinoButton(
          padding: EdgeInsets.zero,
          minimumSize: const Size(44, 44),
          onPressed: () => _finish(const DuplicateCancel()),
          child: Text(context.l10n.commonCancel, style: IosType.body.copyWith(color: palette.primary)),
        ),
        middle: Text(context.l10n.detailsDuplicateTitle),
      ),
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(Spacing.l, Spacing.l, Spacing.l, Spacing.xl),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(Spacing.l, 0, Spacing.l, 6),
              child: Text(
                context.l10n.detailsDuplicateMessage(widget.matches.length),
                style: IosType.footnote.copyWith(color: palette.secondaryText),
              ),
            ),
            DecoratedBox(
              decoration: ShapeDecoration(color: card, shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(14))),
              child: Column(
                children: [
                  for (var i = 0; i < widget.matches.length; i++) ...[
                    if (i > 0)
                      Padding(
                        padding: const EdgeInsets.only(left: Spacing.l),
                        child: Container(height: 0.5, color: palette.separator),
                      ),
                    _MatchRow(
                      manga: widget.matches[i],
                      canMigrate: source != null,
                      onShow: () => _finish(DuplicateShow(widget.matches[i])),
                      onMigrate: () => setState(() => _migratingFrom = widget.matches[i]),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: Spacing.xl),
            DecoratedBox(
              decoration: ShapeDecoration(color: card, shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(14))),
              child: CupertinoButton(
                padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 11),
                onPressed: () => _finish(const DuplicateAddAnyway()),
                child: Row(
                  children: [
                    Icon(CupertinoIcons.heart, size: 20, color: palette.readableAccent(card)),
                    const SizedBox(width: 12),
                    Text(context.l10n.detailsDuplicateAddAnyway, style: IosType.body.copyWith(color: palette.readableAccent(card))),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MatchRow extends ConsumerWidget {
  const _MatchRow({required this.manga, required this.canMigrate, required this.onShow, required this.onMigrate});
  final MangaRecord manga;
  final bool canMigrate;
  final VoidCallback onShow;
  final VoidCallback onMigrate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final source = ref.watch(sourceByIdProvider(manga.source));
    final sourceName = source?.name ?? context.l10n.detailsSourceFallbackName(manga.source);
    Widget button(String label, IconData icon, VoidCallback? onTap) => CupertinoButton(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          minimumSize: const Size(28, 28),
          color: palette.primary.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(14),
          onPressed: onTap,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 14, color: palette.primary),
              const SizedBox(width: 5),
              Text(label, style: IosType.subheadline.copyWith(color: palette.primary)),
            ],
          ),
        );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SizedBox(width: 44, height: 62, child: CoverImage(url: manga.thumbnailUrl, headers: source?.headers ?? const {})),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(manga.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: IosType.body.copyWith(color: palette.onSurface)),
                    Text(sourceName, maxLines: 1, style: IosType.subheadline.copyWith(color: palette.secondaryText)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              button(context.l10n.detailsDuplicateShowEntry, CupertinoIcons.book, onShow),
              const SizedBox(width: 10),
              button(context.l10n.detailsDuplicateMigrate, CupertinoIcons.arrow_right_arrow_left, canMigrate ? onMigrate : null),
            ],
          ),
        ],
      ),
    );
  }
}
