import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/novels/books/book_file_download.dart';
import 'package:yorin/features/novels/reader/novel_pdf_model.dart';
import 'package:yorin/domain/novels/pdf_reading.dart';
import 'package:yorin/sources/novel/novel_models.dart';
import 'package:yorin/sources/runtime/cookie_store.dart';

final _check = Uri.parse('https://files.example/dl/new');

/// iOS `NovelDownloadFlowTests`: a check keeps the row (hidden check, then the visible window, then the same
/// download again), at most one of each per press.
void main() {
  group('NovelDownloadFlow', () {
    Future<(NovelDownloadOutcome<String>, List<String>, List<NovelDownloadStep>)> runFlow(
      List<Object> runs, {
      List<bool> hidden = const [],
      List<bool> visible = const [],
    }) async {
      final log = <String>[];
      final steps = <NovelDownloadStep>[];
      final queue = [...runs];
      final h = [...hidden];
      final v = [...visible];
      final flow = NovelDownloadFlow<String>(
        run: () async {
          log.add('run');
          final next = queue.isEmpty ? 'book' : queue.removeAt(0);
          if (next is String) return next;
          throw next;
        },
        hiddenCheck: (url) async {
          log.add('hidden $url');
          return h.isEmpty ? false : h.removeAt(0);
        },
        visibleCheck: (url) async {
          log.add('visible $url');
          return v.isEmpty ? false : v.removeAt(0);
        },
        describe: (error) => error is BookFileDownloadError && error.kind == BookFileFailure.challenge
            ? NovelDownloadReading(text: error.reason, challenge: _check)
            : NovelDownloadReading(text: '$error', cancelled: error is BookFileDownloadError && error.kind == BookFileFailure.cancelled),
        onStep: steps.add,
      );
      return (await flow.start(), log, steps);
    }

    BookFileDownloadError check(String text) => BookFileDownloadError(BookFileFailure.challenge, reason: text);

    test('a plain download runs once', () async {
      final (outcome, log, _) = await runFlow(['book']);
      expect((outcome as NovelDownloadDone<String>).value, 'book');
      expect(log, ['run']);
    });

    test('a hidden check that passes restarts the download', () async {
      final (outcome, log, steps) = await runFlow([check('check'), 'book'], hidden: [true]);
      expect(outcome, isA<NovelDownloadDone<String>>());
      expect(log, ['run', 'hidden $_check', 'run']);
      expect(steps, [NovelDownloadStep.running, NovelDownloadStep.checking, NovelDownloadStep.restarting]);
    });

    test('then the visible window, then the same download again', () async {
      final (outcome, log, steps) = await runFlow([check('check'), 'book'], visible: [true]);
      expect(outcome, isA<NovelDownloadDone<String>>());
      expect(log, ['run', 'hidden $_check', 'visible $_check', 'run']);
      expect(steps.map((s) => s.text), [null, 'Checking the site…', 'Confirm the check in the browser window', 'Retrying the download…']);
    });

    test('a second check fails with its address; one window per press', () async {
      final (outcome, log, _) = await runFlow([check('c1'), check('c2'), 'never'], visible: [true]);
      final failed = outcome as NovelDownloadFailed<String>;
      expect(failed.text, 'c2');
      expect(failed.challenge, _check);
      expect(log.where((l) => l.startsWith('visible')), hasLength(1));
    });

    test('a closed window without passing fails with the check', () async {
      final (outcome, log, _) = await runFlow([check('check')]);
      expect((outcome as NovelDownloadFailed<String>).challenge, _check);
      expect(log, ['run', 'hidden $_check', 'visible $_check']);
    });

    test('a cancel ends it', () async {
      final (outcome, _, _) = await runFlow([const BookFileDownloadError(BookFileFailure.cancelled)]);
      expect(outcome, isA<NovelDownloadCancelled<String>>());
    });
  });

  group('BookFileDownloader', () {
    test('a Referer of the site, the cookies for the host and the browser User-Agent', () {
      final cookies = CookieStore.memory();
      cookies.saveFromResponse(Uri.parse('https://novels.example/'), ['session=abc; Path=/']);
      final downloader = BookFileDownloader(cookies: cookies);
      const file = NovelBookFile(url: 'https://novels.example/f.epub', headers: {'x-token': '1', 'authorization': 'Bearer t'});
      final start = Uri.parse(file.url);
      final headers = downloader.headersFor(file, start, start: start, site: 'https://novels.example');
      expect(headers['Referer'], 'https://novels.example/');
      expect(headers['Cookie'], 'session=abc');
      expect(headers['x-token'], '1');
      expect(headers['authorization'], 'Bearer t');
      expect(headers['User-Agent'], isNotEmpty);
      // Another origin: no authorization, and no cookies of the site.
      final other = downloader.headersFor(file, Uri.parse('https://cdn.example/f.epub'), start: start, site: 'https://novels.example');
      expect(other.containsKey('authorization'), isFalse);
      expect(other.containsKey('Cookie'), isFalse);
    });

    test('a check page or a 403/503 web page is a browser check; other statuses are plain', () {
      expect(
        BookFileDownloader.failure(status: 403, headers: const {'cf-mitigated': 'challenge'}, head: const []).kind,
        BookFileFailure.challenge,
      );
      expect(
        BookFileDownloader.failure(status: 503, headers: const {'content-type': 'text/html; charset=utf-8'}, head: const []).kind,
        BookFileFailure.challenge,
      );
      final plain = BookFileDownloader.failure(status: 404, headers: const {}, head: const []);
      expect(plain.kind, BookFileFailure.http);
      expect(plain.message, 'The source answered 404 for the file.');
    });
  });

  group('PdfViewGeometry', () {
    test('a pinch becomes the Zoom, within 25 % and 500 %', () {
      expect(PdfViewGeometry.zoomAfterPinch(1, 2), 2);
      expect(PdfViewGeometry.zoomAfterPinch(2, 4), PdfReading.maxZoom);
      expect(PdfViewGeometry.zoomAfterPinch(0.5, 0.1), PdfReading.minZoom);
    });

    test('Scroll pages keep their own sizes', () {
      const sizes = [PdfPageSize(600, 800), PdfPageSize(800, 600), PdfPageSize(600, 800)];
      final offsets = PdfViewGeometry.offsets(sizes, 0.5);
      expect(offsets, [0, 408, 716, 1124]);
      expect(PdfViewGeometry.pageAt(0, offsets), 0);
      expect(PdfViewGeometry.pageAt(300, offsets), 0);
      expect(PdfViewGeometry.pageAt(310, offsets), 1);
      expect(PdfViewGeometry.pageAt(500, offsets), 1);
      expect(PdfViewGeometry.pageAt(650, offsets), 2);
    });
  });
}
