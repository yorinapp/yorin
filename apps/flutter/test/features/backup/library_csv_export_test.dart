import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/records.dart';
import 'package:yorin/features/backup/library_csv_export.dart';

void main() {
  test('CSV rows follow Android LibraryExporter: CRLF, quoted commas and quotes, blanks empty', () {
    const a = MangaRecord(source: 1, url: 'a', title: 'One, Two', author: 'He said "hi"', artist: null);
    const b = MangaRecord(source: 1, url: 'b', title: 'Plain', author: '  ', artist: 'Art');
    expect(libraryCsv([a, b], const CsvExportOptions()), '"One, Two","He said ""hi""",\r\nPlain,,Art');
    expect(libraryCsv([a], const CsvExportOptions(author: false, artist: false)), '"One, Two"');
  });
}
