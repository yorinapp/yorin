import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/servers/jellyfin_models.dart';
import 'package:yorin/features/servers/library_servers.dart';
import 'package:yorin/features/servers/server_records.dart';
import 'package:yorin/features/servers/share_models.dart';

JellyfinCard card(String id) => JellyfinCard(url: id, title: id, kind: JellyfinKind.movie);

void main() {
  test('status text', () {
    expect(LibraryServerStatus.resolve(signedIn: false, lastRequestFailed: false).isProblem, isTrue);
    expect(LibraryServerStatus.resolve(signedIn: true, lastRequestFailed: true), isA<LibraryUnreachable>());
    final ok = LibraryServerStatus.resolve(signedIn: true, lastRequestFailed: false, counts: const JellyfinCounts(movies: 1240, shows: 1));
    expect(ok.text, 'Signed in · 1,240 movies · 1 show');
  });

  test('pager moves through libraries', () {
    final pager = ServerLibraryPager(['a', 'b']);
    expect(pager.next, (parent: 'a', start: 0));
    pager.receive([card('1'), card('2')], 3);
    expect(pager.next, (parent: 'a', start: 2));
    pager.receive([card('3')], 3);
    expect(pager.next, (parent: 'b', start: 0));
    pager.receive([], 0);
    expect(pager.isComplete, isTrue);
    expect(pager.cards.length, 3);
  });

  test('share record JSON round trip', () {
    final record = ShareRecord(
      sourceId: 7,
      kind: ShareKind.webdav,
      name: 'NAS',
      url: 'https://nas.example.invalid/dav',
      userName: 'sample-user',
      addedAt: 1,
    );
    final back = ShareRecord.fromJson(record.toJson());
    expect(back?.sourceId, 7);
    expect(back?.subtitle, 'WebDAV · nas.example.invalid/dav · sample-user');
  });
}
