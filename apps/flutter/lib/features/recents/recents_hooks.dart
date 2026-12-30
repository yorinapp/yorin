/// What Recents needs from features that other phases build (downloads, recaps, statistics, "continue on"). Each is
/// an interface with a default that shows nothing, overridden when that feature lands, so Recents compiles and runs
/// on its own.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/records.dart';
import '../../l10n/l10n.dart';

/// A chapter's download state (iOS `DownloadIndicator`). Equal states compare equal, so a row can rebuild only when
/// its own chapters' states change ([RecentRow] selects them).
sealed class DownloadIndicator {
  const DownloadIndicator();

  @override
  bool operator ==(Object other) => other.runtimeType == runtimeType;

  @override
  int get hashCode => runtimeType.hashCode;
}

class DownloadNone extends DownloadIndicator {
  const DownloadNone();
}

class DownloadQueued extends DownloadIndicator {
  const DownloadQueued();
}

class DownloadRunning extends DownloadIndicator {
  const DownloadRunning(this.progress);

  /// 0 to 1.
  final double progress;

  @override
  bool operator ==(Object other) => other is DownloadRunning && other.progress == progress;

  @override
  int get hashCode => Object.hash(DownloadRunning, progress);
}

class DownloadFailed extends DownloadIndicator {
  const DownloadFailed();
}

class DownloadDone extends DownloadIndicator {
  const DownloadDone();
}

extension DownloadIndicatorText on DownloadIndicator {
  /// Queued and downloading count as downloaded for "show download buttons", so their progress stays visible.
  bool get countsAsDownloaded => this is! DownloadNone && this is! DownloadFailed;

  /// The download state as VoiceOver says it, null when not downloaded (iOS `DownloadIndicator.spoken`).
  String? get spoken => spokenIn(currentL10n());

  /// [spoken] in [l10n]'s language.
  String? spokenIn(L10n l10n) => switch (this) {
        DownloadNone() => null,
        DownloadQueued() => l10n.detailsSpokenDownloadQueued,
        DownloadFailed() => l10n.detailsSpokenDownloadFailed,
        DownloadDone() => l10n.detailsSpokenDownloaded,
        DownloadRunning(:final progress) => l10n.detailsSpokenDownloading((progress * 100).round()),
      };

  /// The row's download action (iOS `DownloadIndicator.actionTitle`).
  String get actionTitle => actionTitleIn(currentL10n());

  /// [actionTitle] in [l10n]'s language.
  String actionTitleIn(L10n l10n) => switch (this) {
        DownloadDone() => l10n.detailsDeleteDownload,
        DownloadQueued() || DownloadRunning() => l10n.detailsCancelDownload,
        DownloadFailed() => l10n.recentsRetryDownload,
        DownloadNone() => l10n.detailsDownload,
      };
}

/// The download buttons on Recents rows. The downloads feature implements it and overrides
/// [recentsDownloadsProvider]; an implementation that changes its states should be a provider that rebuilds.
abstract interface class RecentsDownloads {
  /// Whether [manga] can download (the local source never does).
  bool supports(MangaRecord manga);

  DownloadIndicator indicator(ChapterRecord chapter);

  /// Downloads a chapter, cancels a queued one or deletes a downloaded one, by its state.
  void toggle(ChapterRecord chapter, MangaRecord manga);

  /// Marks which of these chapters are on disk (iOS `downloads.scan`), after rows load.
  void scan(MangaRecord manga, List<ChapterRecord> chapters);
}

class NoRecentsDownloads implements RecentsDownloads {
  const NoRecentsDownloads();
  @override
  bool supports(MangaRecord manga) => false;
  @override
  DownloadIndicator indicator(ChapterRecord chapter) => const DownloadNone();
  @override
  void toggle(ChapterRecord chapter, MangaRecord manga) {}
  @override
  void scan(MangaRecord manga, List<ChapterRecord> chapters) {}
}

final recentsDownloadsProvider = Provider<RecentsDownloads>((ref) => const NoRecentsDownloads());

/// Where the Recents tab sends the user for things other phases build. A null action does nothing.
class RecentsActions {
  const RecentsActions({
    this.openDownloads,
    this.openStats,
    this.openRecaps,
    this.openToday,
    this.openUpcoming,
    this.header = const [],
    this.afterStats = const [],
    this.habitsHeader,
  });

  final void Function(BuildContext context)? openDownloads;
  final void Function(BuildContext context)? openStats;
  final void Function(BuildContext context)? openRecaps;
  final void Function(BuildContext context)? openToday;
  final void Function(BuildContext context)? openUpcoming;

  /// Cards above the view picker ("Continue on"), built by their features.
  final List<WidgetBuilder> header;

  /// Cards after the reading stats card (the recap-ready card), as iOS `RecentsView` lists them.
  final List<WidgetBuilder> afterStats;

  /// iOS `HabitsHeader(showsPickUpAgain: true, showsToday:)` under the view picker: the Today pill (chapters
  /// finished today, from the habit store) and the Pick up again row. Null shows the plain [TodayCard] fallback.
  final Widget Function(BuildContext context, bool showsToday)? habitsHeader;
}

final recentsActionsProvider = Provider<RecentsActions>((ref) => const RecentsActions());
