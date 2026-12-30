import 'dart:convert';
import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../data/db/records.dart' show MangaRecord;
import '../../l10n/l10n.dart';
import '../../data/db/providers.dart' show libraryProvider;

/// Which columns the export has (Android `LibraryExporter.ExportOptions`).
class CsvExportOptions {
  const CsvExportOptions({this.title = true, this.author = true, this.artist = true});
  final bool title;
  final bool author;
  final bool artist;

  CsvExportOptions copyWith({bool? title, bool? author, bool? artist}) =>
      CsvExportOptions(title: title ?? this.title, author: author ?? this.author, artist: artist ?? this.artist);
}

/// The library as CSV, one row per title, exactly as Android's `LibraryExporter.generateCsvData`: CRLF between rows,
/// a value with a comma, quote or line break quoted with quotes doubled, a blank value empty.
String libraryCsv(Iterable<MangaRecord> favorites, CsvExportOptions options) {
  String cell(String? value) {
    if (value == null || value.trim().isEmpty) return '';
    if (value.contains('\r') || value.contains('\n') || value.contains('"') || value.contains(',')) {
      return '"${value.replaceAll('"', '""')}"';
    }
    return value;
  }

  return [
    for (final manga in favorites)
      [
        if (options.title) cell(manga.title),
        if (options.author) cell(manga.author),
        if (options.artist) cell(manga.artist),
      ].join(','),
  ].join('\r\n');
}

/// Asks which columns to include, writes `library.csv` and hands it to the share sheet.
Future<void> exportLibraryCsv(BuildContext context, WidgetRef ref) async {
  final l10n = context.l10n;
  var options = const CsvExportOptions();
  final chosen = await showCupertinoDialog<bool>(
    context: context,
    builder: (dialog) => StatefulBuilder(
      builder: (context, setState) => CupertinoAlertDialog(
        title: Text(l10n.backupExportCsvTitle),
        content: Column(
          children: [
            const SizedBox(height: 8),
            for (final (label, value, apply) in [
              (l10n.backupExportCsvTitleColumn, options.title, (bool v) => options = options.copyWith(title: v)),
              (l10n.backupExportCsvAuthor, options.author, (bool v) => options = options.copyWith(author: v)),
              (l10n.backupExportCsvArtist, options.artist, (bool v) => options = options.copyWith(artist: v)),
            ])
              Row(
                children: [
                  Expanded(child: Text(label)),
                  CupertinoSwitch(value: value, onChanged: (v) => setState(() => apply(v))),
                ],
              ),
          ],
        ),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.of(dialog).pop(false), child: Text(l10n.commonCancel)),
          CupertinoDialogAction(isDefaultAction: true, onPressed: () => Navigator.of(dialog).pop(true), child: Text(l10n.backupExportCsvAction)),
        ],
      ),
    ),
  );
  if (chosen != true) return;
  final library = ref.read(libraryProvider).value ?? const [];
  final csv = libraryCsv([for (final item in library) item.manga], options);
  final folder = await getTemporaryDirectory();
  final file = File('${folder.path}/library.csv');
  await file.writeAsBytes(utf8.encode(csv));
  await SharePlus.instance.share(ShareParams(files: [XFile(file.path, mimeType: 'text/csv')]));
}
