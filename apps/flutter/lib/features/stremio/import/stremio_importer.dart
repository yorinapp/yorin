/// Settings > Library > "Import from Stremio" (`docs/stremio-import.md`, port of `StremioImporter.swift`): link code,
/// read the library once, preview, import in the background, result. Read-only on Stremio's side; merging never loses
/// anything ([StremioImportRules]).
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/db/providers.dart';
import '../data/stremio_hub.dart';
import 'stremio_account.dart';
import 'stremio_account_client.dart';
import 'stremio_import_rules.dart';
import 'stremio_import_worker.dart';
import '../../../l10n/l10n.dart';

sealed class ImportPhase {
  const ImportPhase();
}

class ImportIdle extends ImportPhase {
  const ImportIdle();
}

/// Showing the code until the user confirms on stremio.com.
class ImportLinking extends ImportPhase {
  const ImportLinking(this.link);
  final StremioLinkCode link;
}

class ImportLoading extends ImportPhase {
  const ImportLoading();
}

class ImportPreviewPhase extends ImportPhase {
  const ImportPreviewPhase();
}

class ImportRunning extends ImportPhase {
  const ImportRunning(this.done, this.total);
  final int done;
  final int total;
}

class ImportFinished extends ImportPhase {
  const ImportFinished();
}

class ImportFailed extends ImportPhase {
  const ImportFailed(this.message, {this.signInAgain = false});
  final String message;
  final bool signInAgain;
}

class StremioImportPreview {
  const StremioImportPreview({
    this.email = '',
    this.movies = 0,
    this.shows = 0,
    this.anime = 0,
    this.inProgress = 0,
    this.episodesWatched = 0,
    this.cantPlace = 0,
    this.libraryCount = 0,
    this.addons = 0,
  });
  final String email;
  final int movies;
  final int shows;
  final int anime;
  final int inProgress;
  final int episodesWatched;
  final int cantPlace;
  final int libraryCount;
  final int addons;
}

class StremioImporterState {
  const StremioImporterState({
    this.phase = const ImportIdle(),
    this.preview = const StremioImportPreview(),
    this.result,
    this.current = '',
    this.importLibrary = true,
    this.importProgress = true,
    this.importAddons = true,
    this.dismissed = false,
  });

  final ImportPhase phase;
  final StremioImportPreview preview;
  final StremioImportResult? result;
  final String current;
  final bool importLibrary;
  final bool importProgress;
  final bool importAddons;
  final bool dismissed;

  bool get isRunning => phase is ImportLinking || phase is ImportLoading || phase is ImportRunning;
  bool get isImporting => phase is ImportRunning;

  /// The sheet shows while there is something to show and the user has not closed it.
  bool get showsSheet => phase is! ImportIdle && !dismissed;

  StremioImporterState copyWith({
    ImportPhase? phase,
    StremioImportPreview? preview,
    StremioImportResult? result,
    String? current,
    bool? importLibrary,
    bool? importProgress,
    bool? importAddons,
    bool? dismissed,
  }) => StremioImporterState(
    phase: phase ?? this.phase,
    preview: preview ?? this.preview,
    result: result ?? this.result,
    current: current ?? this.current,
    importLibrary: importLibrary ?? this.importLibrary,
    importProgress: importProgress ?? this.importProgress,
    importAddons: importAddons ?? this.importAddons,
    dismissed: dismissed ?? this.dismissed,
  );
}

/// The account API the importer uses (tests and debug builds override it with a stub).
final stremioAccountApiProvider = Provider<StremioAccountApi>((ref) => StremioAccountClient(ref.watch(stremioHttpProvider)));

final stremioImporterProvider = NotifierProvider<StremioImporterNotifier, StremioImporterState>(StremioImporterNotifier.new);

class StremioImporterNotifier extends Notifier<StremioImporterState> {
  List<StremioFetchedItem> _fetched = const [];
  Map<String, Object?>? _collection;

  /// Bumped to cancel whatever is running: work started under an older number stops touching the state.
  int _run = 0;

  @override
  StremioImporterState build() => const StremioImporterState();

  bool _live(int run) => ref.mounted && run == _run;

  void setImportLibrary(bool value) => state = state.copyWith(importLibrary: value);
  void setImportProgress(bool value) => state = state.copyWith(importProgress: value);
  void setImportAddons(bool value) => state = state.copyWith(importAddons: value);

  /// Lets the sheet open again after the user closed it during an import.
  void showSheet() => state = state.copyWith(dismissed: false);

  /// The settings row: sign in when there is no session, else read the library again.
  Future<void> begin() async {
    if (state.isImporting) return;
    state = state.copyWith(dismissed: false);
    if (ref.read(stremioAccountProvider).isConnected) {
      await loadPreview();
    } else {
      await startLinking();
    }
  }

  Future<void> startLinking() async {
    final run = ++_run;
    state = state.copyWith(dismissed: false);
    final api = ref.read(stremioAccountApiProvider);
    final account = ref.read(stremioAccountProvider.notifier);
    try {
      final link = await api.createLink();
      if (!_live(run)) return;
      state = state.copyWith(phase: ImportLinking(link));
      final key = await StremioLinking.waitForKey(api, link.code, cancelled: () => !_live(run));
      if (!_live(run)) return;
      String email;
      try {
        email = await api.email(key);
      } catch (_) {
        email = '';
      }
      await account.connect(authKey: key, email: email);
      if (!_live(run)) return;
      state = state.copyWith(phase: const ImportLoading());
      await _read(api, key, email, run);
    } catch (error) {
      if (isLinkCancelled(error) || !_live(run)) return;
      _fail(error);
    }
  }

  Future<void> loadPreview() async {
    final account = ref.read(stremioAccountProvider.notifier);
    final key = await account.authKey();
    if (key == null) return startLinking();
    final run = ++_run;
    state = state.copyWith(phase: const ImportLoading());
    final api = ref.read(stremioAccountApiProvider);
    try {
      var email = ref.read(stremioAccountProvider).email ?? '';
      if (email.isEmpty) {
        try {
          email = await api.email(key);
        } catch (_) {}
      }
      await _read(api, key, email, run);
    } catch (error) {
      if (!_live(run)) return;
      _fail(error);
    }
  }

  Future<void> _read(StremioAccountApi api, String authKey, String email, int run) async {
    final items = await api.libraryItems(authKey, since: ref.read(stremioAccountProvider).lastMtime);
    Map<String, Object?>? collection;
    try {
      collection = await api.addonCollection(authKey);
    } catch (_) {}
    if (!_live(run)) return;
    _fetched = items;
    _collection = collection;
    final summary = ImportSummary(items.map((i) => i.item));
    var watched = 0;
    for (final fetched in items) {
      final field = fetched.item.entry?.watchedField;
      if (field != null) watched += StremioImportRules.watchedCount(field) ?? 0;
    }
    final addons = collection == null ? 0 : (await _plan(collection)).add.length;
    if (!_live(run)) return;
    state = state.copyWith(
      preview: StremioImportPreview(
        email: email,
        movies: summary.kinds[ImportKind.movie] ?? 0,
        shows: summary.kinds[ImportKind.series] ?? 0,
        anime: summary.kinds[ImportKind.anime] ?? 0,
        inProgress: summary.inProgress,
        libraryCount: summary.library,
        cantPlace: cantPlace(summary),
        episodesWatched: watched,
        addons: addons,
      ),
      phase: const ImportPreviewPhase(),
    );
  }

  /// Titles Stremio has that Yorin cannot place: an id it does not know, or a type it has no place for.
  static int cantPlace(ImportSummary summary) =>
      (summary.skipped[ImportSkipReason.unknownId] ?? 0) +
      (summary.skipped[ImportSkipReason.unsupportedType] ?? 0) +
      (summary.skipped[ImportSkipReason.malformed] ?? 0);

  static bool isUnplaceable(ImportItem item) =>
      item is ImportSkipped &&
      (item.reason == ImportSkipReason.unknownId ||
          item.reason == ImportSkipReason.unsupportedType ||
          item.reason == ImportSkipReason.malformed);

  void cancel() {
    _run++;
    state = state.copyWith(phase: state.isImporting ? const ImportFinished() : const ImportIdle());
  }

  /// Closes the sheet; an import goes on in the background.
  void dismiss() {
    if (state.isImporting) {
      state = state.copyWith(dismissed: true);
    } else {
      reset();
    }
  }

  void reset() {
    _run++;
    _fetched = const [];
    _collection = null;
    state = StremioImporterState(
      importLibrary: state.importLibrary,
      importProgress: state.importProgress,
      importAddons: state.importAddons,
    );
  }

  /// Ends the session on Stremio and deletes the key. What was imported stays.
  Future<void> disconnect() async {
    final account = ref.read(stremioAccountProvider.notifier);
    final key = await account.authKey();
    final api = ref.read(stremioAccountApiProvider);
    reset();
    await account.forget();
    if (key != null) unawaited(api.logout(key));
  }

  void _fail(Object error) {
    final again = error is StremioSessionEnded;
    state = state.copyWith(phase: ImportFailed(error is StremioAccountError ? error.message : '$error', signInAgain: again));
  }

  Future<void> retry() async {
    final phase = state.phase;
    if (phase is ImportFailed && phase.signInAgain) await ref.read(stremioAccountProvider.notifier).forget();
    await begin();
  }

  // Import

  Future<void> start() async {
    if (state.phase is! ImportPreviewPhase) return;
    final items = _fetched;
    final collection = _collection;
    final options = ImportOptions(library: state.importLibrary, progress: state.importProgress);
    final addons = state.importAddons;
    final run = ++_run;
    state = state.copyWith(phase: ImportRunning(0, items.length));
    await _runImport(items, collection, options, addons, run);
  }

  Future<void> _runImport(
    List<StremioFetchedItem> items,
    Map<String, Object?>? collection,
    ImportOptions options,
    bool addons,
    int run,
  ) async {
    final output = StremioImportResult();
    final worker = StremioImportWorker(
      repo: ref.read(mediaRepositoryProvider),
      hub: ref.read(stremioHubProvider.notifier),
      http: ref.read(stremioHttpProvider),
      options: options,
    );
    if (options.library || options.progress) {
      for (final (index, item) in items.indexed) {
        if (!_live(run)) break;
        state = state.copyWith(phase: ImportRunning(index, items.length), current: item.name ?? '');
        await worker.apply(item, output);
        // Let the UI breathe: an import of thousands of titles must not freeze it.
        if (index % 20 == 0) await Future<void>.delayed(Duration.zero);
      }
    }
    if (addons && collection != null && _live(run)) {
      state = state.copyWith(current: 'Add-ons');
      final plan = await _plan(collection);
      output.addonsAdded = await worker.install(plan, collection);
      output.addonsSkipped = plan.skip.length + (plan.add.length - output.addonsAdded);
    }
    for (final item in items) {
      if (isUnplaceable(item.item)) output.skippedTitles.add(item.name ?? currentL10n().browseUnknownTitle);
    }
    output.skippedTitles.addAll(worker.unmapped);
    if (!ref.mounted) return;
    if (_live(run)) {
      final previous = ref.read(stremioAccountProvider).lastMtime;
      await ref
          .read(stremioAccountProvider.notifier)
          .imported(mtime: StremioImportRules.watermark(previous: previous, mtimes: [for (final i in items) ?i.mtime]));
    }
    if (!ref.mounted) return;
    state = state.copyWith(result: output, phase: const ImportFinished());
  }

  Future<ImportAddonPlan> _plan(Map<String, Object?> collection) async {
    final hub = ref.read(stremioHubProvider.notifier);
    await hub.start();
    final installed = [
      for (final a in hub.state.addons) ImportInstalledAddon(url: a.ref.manifestUrl, manifestId: a.manifest.id),
    ];
    return StremioImportRules.addons(collection: collection, installed: installed);
  }
}
