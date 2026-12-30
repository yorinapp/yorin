/// The Books library's update (iOS `NovelLibraryModel.update`, `NovelLibraryUpdate`): Update library or one category
/// fetches the web and light novels again with [refreshNovel], one at a time, shows "Updating 3 of 12 · Title" with
/// Cancel while it runs and what it found for a few seconds after; "Surprise me" picks a novel to open.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/db/novel_records.dart';
import '../../../data/db/providers.dart';
import '../../../data/db/repositories/novel_repository.dart' show LibraryNovel;
import '../../../domain/novels/novel_ids.dart';
import '../../update_errors/update_errors_store.dart' show updateErrorsProvider;
import '../../update_errors/update_failures.dart';
import '../browse/novel_hub.dart' show novelHubProvider;
import '../details/novel_refresher.dart';
import '../../../l10n/l10n.dart';

/// Which novels a library update (or one category's update) refreshes: the ones with a plugin source, that is web and
/// light novels. Books, imported files and tracker imports have nothing to fetch.
abstract final class NovelLibraryUpdate {
  /// [categoryId] null: the whole library. [trackerSourceId] is the source of novels imported from a tracker.
  static List<NovelRecord> candidates(List<LibraryNovel> items, {int? categoryId, required int trackerSourceId}) => [
        for (final item in items)
          if ((categoryId == null || item.categoryIds.contains(categoryId)) &&
              item.novel.filePath == null &&
              item.novel.sourceId != trackerSourceId &&
              (item.novel.kind == NovelKind.web || item.novel.kind == NovelKind.light))
            item.novel,
      ];

  /// "5 new chapters in 2 novels", "Nothing new", with the failures counted: the line the library shows when done.
  static String summary(List<int> newChapters, {required int failed, L10n? l10n}) {
    final t = l10n ?? currentL10n();
    final fresh = newChapters.where((n) => n > 0).toList();
    final total = fresh.fold(0, (a, b) => a + b);
    var line = fresh.isEmpty ? t.novelsUpdateNothingNew : t.novelsUpdateNewChapters(total, fresh.length);
    if (failed > 0) line += ' · ${t.novelsUpdateFailed(failed)}';
    return line;
  }

  /// A random novel to open: one that is started and not finished first, then unread ones, then any. [random] picks
  /// an index below its argument (injectable for tests).
  static LibraryNovel? surprise(List<LibraryNovel> items, {int Function(int count)? random}) {
    final pick = random ?? math.Random().nextInt;
    final started = [for (final i in items) if (i.readCount > 0 && i.unread > 0) i];
    final unread = [for (final i in items) if (i.unread > 0) i];
    for (final pool in [started, unread, items]) {
      if (pool.isEmpty) continue;
      return pool[math.min(pool.length - 1, math.max(0, pick(pool.length)))];
    }
    return null;
  }
}

/// Where a library update is: the novels done and in all, and the one being fetched.
class NovelUpdateProgress {
  const NovelUpdateProgress({required this.done, required this.total, required this.current});
  final int done;
  final int total;
  final String current;
}

/// The update's state: running ([updating]) or just done ([summary], shown for five seconds).
class NovelLibraryUpdateState {
  const NovelLibraryUpdateState({this.updating, this.summary});
  final NovelUpdateProgress? updating;
  final String? summary;
}

class NovelLibraryUpdater extends Notifier<NovelLibraryUpdateState> {
  int _token = 0;
  Timer? _summaryTimer;

  /// How one novel is fetched again: the number of new chapters. Tests replace it.
  static Future<int> Function(Ref ref, NovelRecord novel) refresh = refreshNovel;

  @override
  NovelLibraryUpdateState build() {
    ref.onDispose(() => _summaryTimer?.cancel());
    return const NovelLibraryUpdateState();
  }

  bool get running => state.updating != null;

  /// Fetches the web and light novels of [items] again (the whole library, or one category) and says what came of it.
  Future<void> update(List<LibraryNovel> items, {int? categoryId}) async {
    if (running) return;
    final targets = NovelLibraryUpdate.candidates(items, categoryId: categoryId, trackerSourceId: NovelIds.trackerSourceId);
    if (targets.isEmpty) {
      _show(currentL10n().novelsUpdateNothingToUpdate);
      return;
    }
    final token = ++_token;
    final errors = ref.read(updateErrorsProvider.notifier);
    // A full run replaces the last run's failures; a category's run adds its own.
    if (categoryId == null) errors.starting(const {UpdateFailureKind.novel});
    state = NovelLibraryUpdateState(updating: NovelUpdateProgress(done: 0, total: targets.length, current: targets.first.title));
    final fresh = <int>[];
    final failures = <UpdateFailure>[];
    var failed = 0;
    for (final (offset, novel) in targets.indexed) {
      if (token != _token) return;
      state = NovelLibraryUpdateState(updating: NovelUpdateProgress(done: offset, total: targets.length, current: novel.title));
      try {
        fresh.add(await refresh(ref, novel));
      } catch (error) {
        failed++;
        failures.add(
          UpdateFailure.fromError(
            kind: UpdateFailureKind.novel,
            titleId: novel.id ?? 0,
            title: novel.title,
            coverUrl: novel.coverUrl,
            sourceId: novel.sourceId,
            sourceName: ref.read(novelHubProvider).sourceName(novel.sourceId),
            error: error,
          ),
        );
      }
    }
    if (token != _token) return;
    if (categoryId == null) {
      errors.finished(const {UpdateFailureKind.novel}, failures);
    } else {
      errors.add(failures);
    }
    state = const NovelLibraryUpdateState();
    ref.invalidate(novelLibraryProvider);
    _show(NovelLibraryUpdate.summary(fresh, failed: failed));
  }

  void cancel() {
    _token++;
    state = NovelLibraryUpdateState(summary: state.summary);
  }

  void _show(String text) {
    state = NovelLibraryUpdateState(updating: state.updating, summary: text);
    _summaryTimer?.cancel();
    _summaryTimer = Timer(const Duration(seconds: 5), () {
      if (state.summary == text) state = NovelLibraryUpdateState(updating: state.updating);
    });
  }
}

final novelLibraryUpdaterProvider = NotifierProvider<NovelLibraryUpdater, NovelLibraryUpdateState>(NovelLibraryUpdater.new);
