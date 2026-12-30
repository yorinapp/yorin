import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/media_records.dart';
import 'package:yorin/data/db/providers.dart';
import 'package:yorin/data/db/repositories/media_repository.dart';
import 'package:yorin/design/tv/tv.dart';
import 'package:yorin/features/servers/library_servers.dart';
import 'package:yorin/features/servers/server_status.dart';
import 'package:yorin/data/settings/settings_providers.dart';
import 'package:yorin/features/tv/tv_library.dart';
import 'package:yorin/features/tv/tv_widgets.dart';

class _Status extends LibraryServerStatusStore {
  @override
  LibraryServerStatus status(LibraryServer server) => const LibrarySignedIn(movies: 1200);

  @override
  Future<void> refresh() async {}
}

LibraryMedia entry(int id, String title) => LibraryMedia(
      media: MediaRecord(id: id, kind: MediaKind.anime, sourceId: 5, url: 'u$id', title: title, favorite: true),
      unseen: 1,
      seen: 0,
      totalEpisodes: 12,
      lastSeen: 0,
      latestFetch: 0,
      categoryIds: const [],
      newEpisodes: 0,
    );

Future<void> pump(WidgetTester tester, {List<LibraryServer> servers = const []}) async {
  tester.view.physicalSize = const Size(1920, 1080);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsStoreProvider.overrideWith((ref) => Completer<Never>().future),
        mediaLibraryProvider.overrideWith((ref) => Stream.value([entry(1, 'Frieren'), entry(2, 'Mushishi')])),
        mediaCategoriesProvider.overrideWith((ref) => Stream.value(const [])),
        recentMediaHistoryProvider.overrideWith((ref) => Stream.value(const [])),
        libraryProvider.overrideWith((ref) => Stream.value(const [])),
        libraryServersProvider.overrideWithValue(servers),
        libraryServerStatusProvider.overrideWith(_Status.new),
      ],
      child: CupertinoApp(
        home: TvShortcuts(
          child: TvAccent(color: const Color(0xFFFF375F), child: TvPageFrame(child: const TvLibraryPage())),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

String? focusedLabel() =>
    FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<TvFocusable>()?.semanticLabel;

String? focusedText(WidgetTester tester) {
  final context = FocusManager.instance.primaryFocus?.context;
  if (context == null) return null;
  String? found;
  void visit(Element e) {
    if (found != null) return;
    if (e.widget is Text) {
      found = (e.widget as Text).data;
      return;
    }
    e.visitChildren(visit);
  }

  (context as Element).visitChildren(visit);
  return found;
}

Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

void main() {
  final servers = [
    const LibraryServer(sourceId: 11, kind: LibraryServerKind.jellyfin, name: 'Den'),
    const LibraryServer(sourceId: 12, kind: LibraryServerKind.webdav, name: 'Nas'),
  ];

  testWidgets('without servers there is no servers row; the library shows as posters', (tester) async {
    await pump(tester);
    expect(find.text('Library'), findsWidgets);
    expect(find.text('Your servers'), findsNothing);
    expect(find.text('Frieren'), findsWidgets);
    expect(find.text('Mushishi'), findsWidgets);
  });

  testWidgets('the servers row sits under the mode tabs: one card per server, then Add server, with its source chips', (tester) async {
    await pump(tester, servers: servers);
    expect(find.text('Your servers'), findsOneWidget);
    expect(find.text('Den'), findsWidgets);
    expect(find.text('Signed in · 1,200 movies'), findsNWidgets(2));
    expect(find.text('Add server'), findsWidgets);
    expect(find.text('Sources & add-ons'), findsOneWidget);

    // Focus enters on the first mode tab; Down reaches the first server, Right walks to Add server and Left comes back.
    FocusScope.of(tester.element(find.text('Anime'))).nextFocus();
    await tester.pumpAndSettle();
    expect(focusedText(tester), 'Anime');
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(focusedLabel(), 'Den, Jellyfin, Signed in · 1,200 movies');
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(focusedLabel(), 'Nas, WebDAV, Signed in · 1,200 movies');
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(focusedLabel(), 'Add server');
    await press(tester, LogicalKeyboardKey.arrowLeft);
    expect(focusedLabel(), 'Nas, WebDAV, Signed in · 1,200 movies');

    // Down goes on to the source chips, and Up returns to the servers: the card the user left.
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(focusedText(tester), isIn(['All', 'Sources & add-ons', 'Den', 'Nas']));
    await press(tester, LogicalKeyboardKey.arrowUp);
    expect(focusedLabel(), startsWith('Nas'));
  });
}
