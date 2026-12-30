import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/media_sources/media_extensions_model.dart';

void main() {
  group('MediaRepoInput', () {
    test('adds https and rejects what is not an address', () {
      expect(MediaRepoInput.normalize('example.com/media.json').toString(), 'https://example.com/media.json');
      expect(MediaRepoInput.normalize('ftp://example.com'), isNull);
      expect(MediaRepoInput.normalize('has space.com'), isNull);
      expect(MediaRepoInput.normalize('localhost'), isNull);
    });

    test('validate reports empty, invalid and duplicate', () {
      expect((MediaRepoInput.validate('  ', existing: const []) as RepoInputFailed).problem, RepoInputProblem.empty);
      expect((MediaRepoInput.validate('nope', existing: const []) as RepoInputFailed).problem, RepoInputProblem.invalid);
      expect(
        (MediaRepoInput.validate('http://Example.com/a/', existing: const ['https://example.com/a']) as RepoInputFailed).problem,
        RepoInputProblem.duplicate,
      );
      expect(MediaRepoInput.validate('example.com/a', existing: const []), isA<RepoInputOk>());
    });

    test('format labels', () {
      expect(MediaRepoInput.formatLabel('zangetsu'), 'Zangetsu format · unverified');
      expect(MediaRepoInput.formatLabel('shiori'), 'Shiori · verified');
    });
  });

  test('addedLine pluralises', () {
    expect(MediaExtensions.addedLine('Repo', 1), 'Added Repo: 1 source.');
    expect(MediaExtensions.addedLine('Repo', 3), 'Added Repo: 3 sources.');
  });
}
