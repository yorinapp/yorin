import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/browse/browse_listing.dart';
import 'package:yorin/sources/demo/demo_source.dart';
import 'package:yorin/sources/manga_source.dart';

import '../harness.dart';

void main() {
  late ProviderContainer container;
  final demo = DemoSource();

  ProviderContainer make(List<MangaSource> sources) {
    final c = ProviderContainer(overrides: sourceOverrides(sources));
    addTearDown(c.dispose);
    // Keep the auto-dispose listing alive for the test.
    c.listen(browseListingProvider(sources.first.id), (_, _) {});
    return c;
  }

  setUp(() => container = make([demo]));

  BrowseListingNotifier notifier() => container.read(browseListingProvider(DemoSource.sourceId).notifier);
  BrowseListingState state() => container.read(browseListingProvider(DemoSource.sourceId));

  test('pages load one after another until the end', () async {
    await notifier().show(const Listing.popular());
    expect(state().items, hasLength(12));
    await notifier().loadNextPage();
    await notifier().loadNextPage();
    expect(state().items, hasLength(demo.titleCount));
    expect(state().hasNextPage, isFalse);
    await notifier().loadNextPage();
    expect(state().items, hasLength(demo.titleCount));
  });

  test('switching listings starts over; an empty search is an empty result', () async {
    await notifier().show(const Listing.popular());
    await notifier().show(const Listing.latest());
    expect(state().listing, const Listing.latest());
    expect(state().items.first.title, demo.titleOf(demo.titleCount - 1));
    await notifier().show(const Listing.search('no such title'));
    expect(state().isEmptyResult, isTrue);
  });

  test('a stale page for an older listing is dropped', () async {
    final first = notifier().show(const Listing.popular());
    final second = notifier().show(const Listing.latest());
    await Future.wait([first, second]);
    expect(state().listing, const Listing.latest());
    expect(state().items, hasLength(12));
    expect(state().items.first.title, demo.titleOf(demo.titleCount - 1));
  });

  test('a failure stops paging until reload', () async {
    final flaky = FlakySource();
    container = make([flaky]);
    final n = container.read(browseListingProvider(flaky.id).notifier);
    await n.show(const Listing.popular());
    expect(container.read(browseListingProvider(flaky.id)).error, isNotNull);
    await n.loadNextPage();
    expect(flaky.popularCalls, 1);
    flaky.failing = false;
    await n.reload();
    expect(container.read(browseListingProvider(flaky.id)).items.single.title, 'Flaky 1');
  });

  test('a missing source is an error, not a spinner', () async {
    final n = container.read(browseListingProvider(999).notifier);
    container.listen(browseListingProvider(999), (_, _) {});
    await n.show(const Listing.popular());
    expect(container.read(browseListingProvider(999)).error, isA<StateError>());
  });

  test('route query parameters pick the listing', () {
    expect(Listing.fromQuery({}), const Listing.popular());
    expect(Listing.fromQuery({'listing': 'latest'}), const Listing.latest());
    expect(Listing.fromQuery({'q': 'moon'}), const Listing.search('moon'));
    expect(const Listing.search('moon').title, 'moon');
  });
}
