import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/app/services/plugins/novel_browser_hosts_gateway.dart';
import 'package:yorin/features/novels/books/book_file_download.dart';
import 'package:yorin/sources/js/network_guard.dart';
import 'package:yorin/sources/novel/novel_browser_mode.dart';
import 'package:yorin/sources/novel/novel_models.dart';
import 'package:yorin/sources/novel/novel_transport.dart';
import 'package:yorin/sources/runtime/challenge.dart';
import 'package:yorin/sources/runtime/cookie_store.dart';

class _Direct implements NovelHttpTransport {
  final sent = <String>[];

  @override
  Future<NovelHttpResponse> send(NovelHttpRequest request) async {
    sent.add(request.url);
    return NovelHttpResponse(status: 200, url: request.url, body: utf8.encode('direct'));
  }
}

class _Browser implements BrowserTransport {
  _Browser({this.error, this.body = const [], this.status = 200, this.type = 'text/plain'});

  final String type;

  final BrowserTransportException? error;
  final List<int> body;
  final int status;
  final requests = <BrowserRequest>[];

  @override
  Future<BrowserResponse> send(BrowserRequest request) async {
    requests.add(request);
    final failure = error;
    if (failure != null) throw failure;
    return BrowserResponse(status: status, url: request.url, headers: {'content-type': type}, body: body);
  }
}

void main() {
  group('NovelBrowserHosts', () {
    test('a switch is per host, lower-cased, and persists in the store', () {
      final hosts = NovelBrowserHosts.memory();
      expect(hosts.isOn('books.example'), isFalse);
      hosts.setOn('Books.Example', on: true);
      expect(hosts.isOn('books.example'), isTrue);
      hosts.setOn('books.example', on: false);
      expect(hosts.isOn('books.example'), isFalse);
    });

    test('a plugin lists its site first, then the hosts it asked, most recent first, at most eight', () {
      final hosts = NovelBrowserHosts.memory();
      for (var i = 0; i < 10; i++) {
        hosts.noteUsed('plugin', 'h$i.example');
      }
      hosts.noteUsed('plugin', 'h5.example');
      final list = hosts.hostsFor(pluginId: 'plugin', site: 'https://main.example/');
      expect(list.first, 'main.example');
      expect(list[1], 'h5.example');
      expect(list.length, 1 + NovelBrowserHosts.usedLimit);
      expect(hosts.hostsFor(pluginId: 'other', site: ''), isEmpty);
    });
  });

  test('the settings gateway reads and writes the same switches', () {
    final hosts = NovelBrowserHosts.memory()..noteUsed('p', 'cdn.example');
    final gateway = StoreNovelBrowserHostsGateway(hosts);
    expect(gateway.hostsFor(pluginId: 'p', site: 'https://main.example'), ['main.example', 'cdn.example']);
    gateway.setOn('cdn.example', on: true);
    expect(hosts.isOn('cdn.example'), isTrue);
    expect(gateway.isOn('cdn.example'), isTrue);
  });

  group('BrowserModeNovelTransport', () {
    NovelHttpRequest request(String url) => NovelHttpRequest(url: url);

    test('a host that is off is fetched directly; the host is remembered for the plugin', () async {
      final direct = _Direct(), browser = _Browser();
      final hosts = NovelBrowserHosts.memory();
      final transport = BrowserModeNovelTransport(inner: direct, hosts: hosts, pluginId: 'p', browser: browser);
      final response = await transport.send(request('https://books.example/a'));
      expect(utf8.decode(response.body), 'direct');
      expect(browser.requests, isEmpty);
      expect(hosts.hostsFor(pluginId: 'p', site: ''), ['books.example']);
    });

    test('a host that is on goes through its hidden page', () async {
      final direct = _Direct(), browser = _Browser(body: utf8.encode('browser'));
      final hosts = NovelBrowserHosts.memory()..setOn('books.example', on: true);
      final transport = BrowserModeNovelTransport(inner: direct, hosts: hosts, pluginId: 'p', browser: browser);
      final response = await transport.send(request('https://books.example/a'));
      expect(utf8.decode(response.body), 'browser');
      expect(direct.sent, isEmpty);
      expect(browser.requests.single.origins, [Uri.parse('https://books.example/')]);
    });

    test('a page that is still a check answers like a challenged request', () async {
      final browser = _Browser(error: const BrowserTransportException(BrowserFailure.challenge));
      final hosts = NovelBrowserHosts.memory()..setOn('books.example', on: true);
      final transport = BrowserModeNovelTransport(inner: _Direct(), hosts: hosts, pluginId: 'p', browser: browser);
      final response = await transport.send(request('https://books.example/a'));
      expect(response.status, 403);
      expect(utf8.decode(response.body), contains('Just a moment'));
    });

    test('any other browser failure falls back to a direct request; an excluded host never uses the browser', () async {
      final direct = _Direct();
      final hosts = NovelBrowserHosts.memory()..setOn('books.example', on: true);
      final failing = BrowserModeNovelTransport(
        inner: direct,
        hosts: hosts,
        pluginId: 'p',
        browser: _Browser(error: const BrowserTransportException(BrowserFailure.failed, 'x')),
      );
      expect(utf8.decode((await failing.send(request('https://books.example/a'))).body), 'direct');
      final browser = _Browser();
      final excluded = BrowserModeNovelTransport(
        inner: direct,
        hosts: hosts,
        pluginId: 'p',
        browser: browser,
        excluded: (host) => host == 'books.example',
      );
      await excluded.send(request('https://books.example/b'));
      expect(browser.requests, isEmpty);
    });
  });

  group('BookFileDownloader through the browser', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('book_browser'));
    tearDown(() => dir.deleteSync(recursive: true));

    BookFileDownloader downloader(BrowserTransport browser, {bool routed = true}) => BookFileDownloader(
          cookies: CookieStore.memory(),
          guard: NetworkGuard.none,
          browser: browser,
          browserRoutes: (host) => routed && host == 'files.example',
        );

    test('a routed host is fetched from its page and the file is written', () async {
      final browser = _Browser(body: utf8.encode('%PDF-1.4\n') + List.filled(300, 32) + utf8.encode('\n%%EOF'));
      final target = File('${dir.path}/out.part');
      final result = await downloader(browser).download(
        const NovelBookFile(url: 'https://files.example/book.pdf'),
        destination: target,
        site: 'https://files.example/',
      );
      expect(result.file.existsSync(), isTrue);
      expect(browser.requests.single.url.toString(), 'https://files.example/book.pdf');
      expect(browser.requests.single.referrer, 'https://files.example/');
    });

    test('a page that is still a check is a challenge error with the file address', () async {
      final browser = _Browser(error: const BrowserTransportException(BrowserFailure.challenge));
      await expectLater(
        downloader(browser).download(
          const NovelBookFile(url: 'https://files.example/book.epub'),
          destination: File('${dir.path}/out.part'),
          site: '',
        ),
        throwsA(isA<BookFileDownloadError>()
            .having((e) => e.kind, 'kind', BookFileFailure.challenge)
            .having((e) => e.url.toString(), 'url', 'https://files.example/book.epub')),
      );
    });

    test('a waiting page answered with 403 HTML is a challenge so the flow runs its check', () async {
      final browser = _Browser(status: 403, type: 'text/html', body: utf8.encode('<html>please wait</html>'));
      await expectLater(
        downloader(browser).download(
          const NovelBookFile(url: 'https://files.example/book.epub'),
          destination: File('${dir.path}/out.part'),
          site: '',
        ),
        throwsA(isA<BookFileDownloadError>().having((e) => e.kind, 'kind', BookFileFailure.challenge)),
      );
    });
  });
}
