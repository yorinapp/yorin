/// The duplicate check before adding a title from Browse or global search (iOS `DuplicateCheck` and
/// `DuplicateMangaSheet`): with "Warn about duplicates" on, a title whose normalised name is already in the library
/// opens "Already in library?" with the matches (Show entry) and Add anyway.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../data/db/providers.dart';
import '../../data/db/records.dart';
import '../../data/settings/settings_providers.dart';
import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/cover_image.dart';
import '../../design/widgets/grouped_section.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/palette_extras.dart';
import '../../domain/manga.dart';
import '../../sources/manga_source.dart';
import '../search/search_logic.dart' show duplicateManga;
import '../settings/settings_keys.dart';
import '../sources/sheet_frame.dart';
import '../../l10n/l10n.dart';

/// What the user picked in the sheet.
enum DuplicateChoice { cancel, addAnyway, show }

/// Runs the check for [manga] and calls [proceed] when it may be added: straight away when the warning is off or
/// nothing matches, else after Add anyway. Show entry opens the match's title page.
Future<void> runDuplicateCheck(BuildContext context, WidgetRef ref, MangaRecord manga, void Function() proceed) async {
  if (!ref.read(boolSettingProvider(AppSettingKeys.warnDuplicatesOnAdd))) return proceed();
  final library = [for (final entry in ref.read(mangaRepositoryProvider).library()) entry.manga];
  final matches = duplicateManga(manga, library);
  if (matches.isEmpty) return proceed();
  final choice = await showSourcesSheet<(DuplicateChoice, MangaRecord?)>(
    context,
    title: context.l10n.browseDuplicateTitle,
    heightFactor: 0.6,
    doneLabel: '',
    leading: Builder(
      builder: (sheet) => CupertinoButton(
        padding: EdgeInsets.zero,
        minimumSize: const Size(44, 44),
        onPressed: () => Navigator.of(sheet).pop((DuplicateChoice.cancel, null)),
        child: Text(sheet.l10n.commonCancel, style: IosType.body.copyWith(color: sheet.palette.primary)),
      ),
    ),
    builder: (sheet) => DuplicateMatches(matches: matches, onChoice: (choice, match) => Navigator.of(sheet).pop((choice, match))),
  );
  if (!context.mounted || choice == null) return;
  switch (choice.$1) {
    case DuplicateChoice.addAnyway:
      proceed();
    case DuplicateChoice.show:
      final match = choice.$2;
      if (match != null) {
        context.push(
          Routes.manga(match.source),
          extra: SourceManga(url: match.url, title: match.title, thumbnailUrl: match.thumbnailUrl, author: match.author),
        );
      }
    case DuplicateChoice.cancel:
      break;
  }
}

/// The sheet's list: the matches with cover, title and source, each with Show entry, then Add anyway.
class DuplicateMatches extends ConsumerWidget {
  const DuplicateMatches({super.key, required this.matches, required this.onChoice});
  final List<MangaRecord> matches;
  final void Function(DuplicateChoice choice, MangaRecord? match) onChoice;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final accent = palette.readableAccent(palette.background);
    return ListView(
      padding: const EdgeInsets.only(top: Spacing.m),
      children: [
        GroupedSection(
          header: context.l10n.browseDuplicateHeader(matches.length),
          children: [
            for (final match in matches)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        SizedBox(
                          width: 44,
                          child: CoverImage(
                            url: match.thumbnailUrl,
                            headers: ref.watch(sourceByIdProvider(match.source))?.headers ?? const {},
                            radius: 6,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(match.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: IosType.subheadline.semibold.copyWith(color: palette.onSurface)),
                              Text(
                                ref.watch(sourceByIdProvider(match.source))?.name ?? context.l10n.browseSourceNumber('${match.source}'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: IosType.caption.copyWith(color: palette.secondaryText),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    CupertinoButton(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                      minimumSize: Size.zero,
                      color: palette.primary.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(100),
                      onPressed: () => onChoice(DuplicateChoice.show, match),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(CupertinoIcons.book, size: 14, color: accent),
                          const SizedBox(width: 4),
                          Text(context.l10n.browseShowEntry, style: IosType.footnote.copyWith(color: accent)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
        GroupedSection(
          children: [
            PressableRow(
              onTap: () {
                HapticFeedback.selectionClick();
                onChoice(DuplicateChoice.addAnyway, null);
              },
              child: Row(
                children: [
                  Icon(CupertinoIcons.heart, size: 20, color: accent),
                  const SizedBox(width: 12),
                  Text(context.l10n.browseAddAnyway, style: IosType.body.copyWith(color: accent)),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
}
