/// "Track your library" for anime: pick AniList or MyAnimeList and import its anime list into the media library.
/// Entries no installed source has are listed so they can be found by hand. Doubles as onboarding (port of
/// `AnimeListImportView.swift`).
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/ios_type.dart';
import '../settings/widgets/settings_controls.dart' show SettingsPickerRow;
import '../settings/widgets/settings_group.dart';
import 'anime_list_import.dart';
import 'media_tracking_providers.dart';
import 'tracker_models.dart';
import '../../l10n/l10n.dart';

/// Which half of "Track your library" shows.
enum LibraryTrackingScope {
  manga('Manga'),
  anime('Anime'),
  tv('Movies & TV');

  const LibraryTrackingScope(this.englishTitle);
  final String englishTitle;

  String get title => switch (this) {
        manga => currentL10n().mediaModeManga,
        anime => currentL10n().mediaModeAnime,
        tv => currentL10n().mediaModeMoviesTv,
      };
}

class AnimeListImportSections extends ConsumerStatefulWidget {
  const AnimeListImportSections({super.key});

  @override
  ConsumerState<AnimeListImportSections> createState() => _AnimeListImportSectionsState();
}

class _AnimeListImportSectionsState extends ConsumerState<AnimeListImportSections> {
  MediaTracker? _tracker;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final manager = ref.watch(mediaTrackingManagerProvider);
    ref.watch(mediaTrackingRevisionProvider);
    final importer = ref.watch(animeListImporterProvider);
    final trackers = manager == null
        ? <MediaTracker>[]
        : [MediaTracker.aniList, MediaTracker.myAnimeList].where(manager.service.isLoggedIn).toList();
    if (trackers.isEmpty) {
      return SettingsGroup(
        hasLeading: false,
        header: context.l10n.mediaModeAnime,
        children: [
          Padding(
            padding: const EdgeInsets.all(Spacing.l),
            child: Text(
              context.l10n.mediaImportAnimeLogIn,
              style: IosType.body.copyWith(color: palette.secondaryText),
            ),
          ),
        ],
      );
    }
    final tracker = _tracker != null && trackers.contains(_tracker) ? _tracker! : trackers.first;
    return ListenableBuilder(
      listenable: importer,
      builder: (context, _) {
        final phase = importer.phase;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SettingsGroup(
              hasLeading: false,
              header: context.l10n.mediaModeAnime,
              footer: context.l10n.mediaImportAnimeFooter,
              children: [
                // A menu `Picker` (`AnimeListImportView.swift:37`).
                SettingsPickerRow<MediaTracker>(
                  title: context.l10n.mediaImportFrom,
                  value: tracker,
                  enabled: !importer.isRunning && trackers.length >= 2,
                  options: [for (final t in trackers) (t, t.title)],
                  onChanged: (picked) => setState(() => _tracker = picked),
                ),
                if (importer.isRunning) ...[
                  _Progress(phase: phase),
                  CupertinoButton(
                    padding: const EdgeInsets.all(Spacing.l),
                    alignment: Alignment.centerLeft,
                    onPressed: importer.cancel,
                    child: Text(context.l10n.mediaStop, style: IosType.body.copyWith(color: CupertinoColors.systemRed)),
                  ),
                ] else
                  SettingsRow(
                    title: context.l10n.mediaImportAnimeList,
                    icon: CupertinoIcons.arrow_down_doc,
                    chevron: false,
                    onTap: () async {
                      final service = await ref.read(animeImportServiceProvider.future);
                      importer.start(tracker, service);
                    },
                  ),
              ],
            ),
            if (importer.error != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Spacing.xl, vertical: Spacing.s),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(CupertinoIcons.exclamationmark_triangle_fill, size: 14, color: CupertinoColors.systemRed),
                    const SizedBox(width: 6),
                    Expanded(child: Text(importer.error!, style: IosType.footnote.copyWith(color: CupertinoColors.systemRed))),
                  ],
                ),
              ),
            if (phase is ImportFinished) _Results(importer: importer, tracker: tracker),
          ],
        );
      },
    );
  }
}

class _Progress extends StatelessWidget {
  const _Progress({required this.phase});
  final ImportPhase phase;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    if (phase case ImportRunning(:final done, :final total)) {
      return Padding(
        padding: const EdgeInsets.all(Spacing.l),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(context.l10n.mediaImportingProgress(done + 1, total), style: IosType.body.copyWith(color: palette.onSurface)),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: Container(
                height: 4,
                color: palette.onSurface.withValues(alpha: 0.12),
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(
                  widthFactor: total == 0 ? 0 : (done / total).clamp(0.0, 1.0),
                  child: Container(color: palette.primary),
                ),
              ),
            ),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.all(Spacing.l),
      child: Row(
        children: [
          const CupertinoActivityIndicator(),
          const SizedBox(width: 8),
          Text(context.l10n.mediaLoadingYourList, style: IosType.body.copyWith(color: palette.secondaryText)),
        ],
      ),
    );
  }
}

class _Results extends StatelessWidget {
  const _Results({required this.importer, required this.tracker});

  final AnimeListImporter importer;
  final MediaTracker tracker;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    Widget stat(String label, int value) => Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
          child: Row(
            children: [
              Expanded(child: Text(label, style: IosType.body.copyWith(color: palette.onSurface))),
              Text('$value', style: IosType.body.copyWith(color: palette.secondaryText)),
            ],
          ),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsGroup(
          hasLeading: false,
          header: context.l10n.mediaImportDoneHeader,
          children: [
            stat(context.l10n.mediaImportAdded, importer.added.length),
            stat(context.l10n.mediaImportAlreadyInLibrary, importer.alreadyThere),
            stat(context.l10n.mediaImportNotFound, importer.unmatched.length),
            if (importer.skippedDropped > 0) stat(context.l10n.mediaImportDroppedSkipped, importer.skippedDropped),
          ],
        ),
        if (importer.unmatched.isNotEmpty)
          SettingsGroup(
            hasLeading: false,
            header: context.l10n.mediaNotMatched,
            footer: context.l10n.mediaNotMatchedFooter,
            children: [
              for (final entry in importer.unmatched)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(entry.title, style: IosType.subheadline.semibold.copyWith(color: palette.onSurface)),
                      Text(entry.status.title(entry.tracker), style: IosType.caption.copyWith(color: palette.secondaryText)),
                    ],
                  ),
                ),
            ],
          ),
      ],
    );
  }
}
