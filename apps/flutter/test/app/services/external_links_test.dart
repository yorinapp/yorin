import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/app/services/deep_links.dart';
import 'package:yorin/app/services/external_link_center.dart';
import 'package:yorin/app/services/external_links.dart';

void main() {
  final code = 'a' * 24;

  group('deviceLoginCode', () {
    test('accepts yorin://login?code= with 20 to 64 characters', () {
      expect(deviceLoginCode('yorin://login?code=$code'), code);
      expect(deviceLoginCode('yorin://login?code=${'b' * 20}'), 'b' * 20);
      expect(deviceLoginCode('yorin://login?code=${'b' * 64}'), 'b' * 64);
    });

    test('rejects short, long, missing and foreign links', () {
      expect(deviceLoginCode('yorin://login?code=${'b' * 19}'), isNull);
      expect(deviceLoginCode('yorin://login?code=${'b' * 65}'), isNull);
      expect(deviceLoginCode('yorin://login'), isNull);
      expect(deviceLoginCode('yorin://logout?code=$code'), isNull);
      expect(deviceLoginCode('https://login?code=$code'), isNull);
      expect(deviceLoginCode('not a url'), isNull);
    });

    test('trims, and compares scheme and host case-insensitively', () {
      expect(deviceLoginCode('  YORIN://Login?code=$code \n'), code);
    });

    test('the nightly scheme only matches itself', () {
      expect(deviceLoginCode('yorin-nightly://login?code=$code', scheme: 'yorin-nightly'), code);
      expect(deviceLoginCode('yorin://login?code=$code', scheme: 'yorin-nightly'), isNull);
    });
  });

  group('parseExternalLink', () {
    test('device login and auth callback', () {
      expect(parseExternalLink(Uri.parse('yorin://login?code=$code')), DeviceLoginLink(code));
      final callback = Uri.parse('yorin://auth-callback?code=x&state=y');
      expect(parseExternalLink(callback), AuthCallbackLink(callback));
      expect(parseExternalLink(Uri.parse('yorin://elsewhere')), isNull);
    });

    test('tachiyomi://add-repo and mihon://extension-store carry the url', () {
      final repo = Uri.encodeQueryComponent('https://example.org/index.min.json');
      expect(
        parseExternalLink(Uri.parse('tachiyomi://add-repo?url=$repo')),
        const AddRepoLink('https://example.org/index.min.json'),
      );
      expect(
        parseExternalLink(Uri.parse('mihon://extension-store?url=$repo')),
        const AddRepoLink('https://example.org/index.min.json'),
      );
    });

    test('add-repo without url, and the wrong scheme and host pairing, do nothing', () {
      expect(parseExternalLink(Uri.parse('tachiyomi://add-repo')), isNull);
      expect(parseExternalLink(Uri.parse('mihon://add-repo?url=x')), isNull);
      expect(parseExternalLink(Uri.parse('tachiyomi://extension-store?url=x')), isNull);
    });

    test('tracker callbacks', () {
      final mal = Uri.parse('tachiyomi://myanimelist-auth?code=1');
      expect(parseExternalLink(mal), TrackerCallbackLink('myanimelist-auth', mal));
      final anilist = Uri.parse('mihon://anilist-auth#access_token=t');
      expect(parseExternalLink(anilist), TrackerCallbackLink('anilist-auth', anilist));
      final comick = Uri.parse('app.mihon://comick-auth?code=1');
      expect(parseExternalLink(comick), TrackerCallbackLink('comick-auth', comick));
      expect(parseExternalLink(Uri.parse('mihon://unknown-auth')), isNull);
    });

    test('files: archives and books by extension', () {
      expect(parseExternalLink(Uri.file('/tmp/Inbox/One Piece.CBZ')), const ImportArchiveLink('/tmp/Inbox/One Piece.CBZ'));
      expect(parseExternalLink(Uri.file('/tmp/a.zip')), const ImportArchiveLink('/tmp/a.zip'));
      expect(parseExternalLink(Uri.file('/tmp/a.epub')), const ImportBookLink('/tmp/a.epub'));
      expect(parseExternalLink(Uri.file('/tmp/a.pdf')), const ImportBookLink('/tmp/a.pdf'));
      expect(parseExternalLink(Uri.file('/tmp/a.txt')), isNull);
      // Android copies an opened content:// backup into the cache and hands over its file URI.
      expect(parseExternalLink(Uri.file('/data/cache/opened/Yorin_2026-12-19.TACHIBK')),
          const RestoreBackupLink('/data/cache/opened/Yorin_2026-12-19.TACHIBK'));
    });

    test('anything else is not ours', () {
      expect(parseExternalLink(Uri.parse('https://yorin.app/')), isNull);
    });
  });

  test('ExternalLinkCenter holds a handled link until consumed', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final center = container.read(externalLinkCenterProvider.notifier);
    expect(center.open(Uri.parse('https://example.org')), isFalse);
    expect(container.read(externalLinkCenterProvider), isNull);
    expect(center.open(Uri.parse('tachiyomi://add-repo?url=u')), isTrue);
    expect(container.read(externalLinkCenterProvider), const AddRepoLink('u'));
    center.consume();
    expect(container.read(externalLinkCenterProvider), isNull);
  });

  test('ExternalLinkCenter uses the build scheme', () {
    final container = ProviderContainer(overrides: [urlSchemeProvider.overrideWithValue('yorin-nightly')]);
    addTearDown(container.dispose);
    final center = container.read(externalLinkCenterProvider.notifier);
    expect(center.open(Uri.parse('yorin://login?code=$code')), isFalse);
    expect(center.open(Uri.parse('yorin-nightly://login?code=$code')), isTrue);
  });

  test('openNotificationPayload opens a parsed link and ignores junk', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    late Ref captured;
    final probe = Provider<int>((ref) {
      captured = ref;
      return 0;
    });
    container.read(probe);
    openNotificationPayload(captured, 'junk');
    openNotificationPayload(captured, null);
    expect(container.read(deepLinkCenterProvider), isNull);
    openNotificationPayload(captured, 'manga/4');
    expect(container.read(deepLinkCenterProvider)?.link, AppLink.manga(4));
  });

  group('search and settings links from DeepLinkActivity', () {
    test('a search link carries its text, an empty one nothing', () {
      expect(parseExternalLink(Uri.parse('yorin://search?q=one%20piece')), const SearchLink('one piece'));
      expect(parseExternalLink(Uri.parse('yorin://search?q=')), isNull);
      expect(parseExternalLink(Uri.parse('yorin://search')), isNull);
      expect(parseExternalLink(Uri.parse('yorinnightly://search?q=x'), scheme: 'yorinnightly'), const SearchLink('x'));
    });

    test('the settings link opens Settings, and only on this build\'s scheme', () {
      expect(parseExternalLink(Uri.parse('yorin://settings')), const AppSettingsLink());
      expect(parseExternalLink(Uri.parse('other://settings')), isNull);
    });
  });

  test('the widget link opens an in-app page', () {
    expect(parseExternalLink(Uri.parse('yorin://open?link=manga%2F12')), const OpenAppLink('manga/12'));
    expect(parseExternalLink(Uri.parse('yorin://open')), isNull);
  });
}
