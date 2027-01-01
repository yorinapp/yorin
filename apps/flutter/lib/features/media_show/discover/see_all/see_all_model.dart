/// A See all grid's paging: loaded pages stay when the next one fails.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../domain/discover/see_all.dart';
import 'see_all_feed.dart';

class SeeAllState {
  const SeeAllState({this.entries = const [], this.page = 0, this.more = true, this.loading = false, this.failed = false});
  final List<SeeAllEntry> entries;

  /// Pages loaded.
  final int page;
  final bool more;
  final bool loading;
  final bool failed;

  bool get isEmpty => entries.isEmpty && page > 0 && !loading && !failed && !more;
  bool get ended => entries.isNotEmpty && !more && !failed;
}

final seeAllProvider =
    NotifierProvider.autoDispose.family<SeeAllNotifier, SeeAllState, SeeAllFeed>(SeeAllNotifier.new);

class SeeAllNotifier extends Notifier<SeeAllState> {
  SeeAllNotifier(this.feed);
  final SeeAllFeed feed;

  @override
  SeeAllState build() {
    Future.microtask(loadMore);
    return const SeeAllState(loading: true);
  }

  bool _running = false;

  Future<void> loadMore() async {
    if (!ref.mounted || _running || !state.more || state.failed) return;
    _running = true;
    final before = state;
    state = SeeAllState(entries: before.entries, page: before.page, loading: true);
    try {
      final result = await feed.load(ref, page: before.page + 1, loaded: before.entries.length);
      if (!ref.mounted) return;
      final fresh = seeAllFresh<SeeAllEntry>(before.entries, result.entries, (e) => e.key);
      state = SeeAllState(
        entries: [...before.entries, ...fresh],
        page: before.page + 1,
        more: result.more && fresh.isNotEmpty,
      );
    } on Object {
      if (ref.mounted) state = SeeAllState(entries: before.entries, page: before.page, failed: true);
    } finally {
      _running = false;
    }
  }

  Future<void> retry() async {
    if (!state.failed) return;
    state = SeeAllState(entries: state.entries, page: state.page);
    await loadMore();
  }
}
