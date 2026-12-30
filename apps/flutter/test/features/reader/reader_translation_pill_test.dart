import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/translation/translation_engines.dart';
import 'package:yorin/features/reader/reader_translation.dart';

void main() {
  test('while translating, the pill names the page (counted from 1), also before the engine is ready', () {
    final pill = ReaderTranslationPill.from(status: ReaderTranslationStatus.running, workingPage: 4);
    expect(pill, isA<ReaderTranslationWorkingPill>().having((p) => p.page, 'page', 4));
  });

  test('a failure on page 5 says translated up to page 4, with the reason', () {
    const error = TranslationException(TranslationErrorKind.other, 'The page could not be read');
    final pill = ReaderTranslationPill.from(status: ReaderTranslationStatus.partial, stoppedAt: 5, error: error);
    expect(pill, isA<ReaderTranslationFailedPill>().having((p) => p.upToPage, 'upToPage', 4).having((p) => p.error, 'error', error));
  });

  test('a failure on the first page, or before any page, is "Not translated"', () {
    expect(
      ReaderTranslationPill.from(status: ReaderTranslationStatus.partial, stoppedAt: 1),
      isA<ReaderTranslationFailedPill>().having((p) => p.upToPage, 'upToPage', isNull),
    );
    expect(
      ReaderTranslationPill.from(status: ReaderTranslationStatus.partial),
      isA<ReaderTranslationFailedPill>().having((p) => p.upToPage, 'upToPage', isNull),
    );
  });

  test('idle shows nothing, or the no-text notice once', () {
    expect(ReaderTranslationPill.from(status: ReaderTranslationStatus.idle), isNull);
    expect(ReaderTranslationPill.from(status: ReaderTranslationStatus.idle, notice: 'noText'), isA<ReaderTranslationNoTextPill>());
  });
}
