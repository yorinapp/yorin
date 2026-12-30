/// J2K's local source as the iPhone app has it (iOS `LocalSource`, `LocalCoverPath`): manga stored on the device in
/// `Documents/local` (On My iPhone › Yorin › local in the Files app). Each manga is a folder; each chapter is a
/// folder of images or a .cbz/.zip archive. An optional `cover.<ext>` and `details.json` (title, author, artist,
/// description, genre, status) fill in the details.
library;

import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/manga.dart';
import '../manga_source.dart';
import 'local_paths.dart';
import '../../l10n/l10n.dart';

export 'local_paths.dart';

/// The local source (`LocalSource.sourceID` 0), on every platform.
final localSourcesProvider = Provider<List<MangaSource>>((ref) {
  // Resolve the folder early, so stored `local://` covers load in the library before Browse is opened.
  LocalPaths.resolveRoot().ignore();
  return [LocalMangaSource()];
});

class LocalMangaSource implements MangaSource {
  LocalMangaSource({Future<Directory> Function()? root}) : _root = root ?? LocalPaths.resolveRoot;

  /// J2K's `LocalSource.ID`.
  static const sourceId = 0;

  static const imageExtensions = {'jpg', 'jpeg', 'png', 'webp', 'gif', 'avif', 'heic'};
  static const archiveExtensions = {'cbz', 'zip'};

  final Future<Directory> Function() _root;

  @override
  int get id => sourceId;

  @override
  String get name => currentL10n().coreLocalSource;

  @override
  String get lang => 'other';

  @override
  SourceKind get kind => SourceKind.builtIn;

  @override
  bool get supportsLatest => true;

  @override
  Map<String, String> get headers => const {};

  /// The local folder, created when missing.
  Future<Directory> folder() async {
    final root = await _root();
    if (!root.existsSync()) root.createSync(recursive: true);
    return root;
  }

  static String _name(FileSystemEntity entity) => entity.uri.pathSegments.lastWhere((s) => s.isNotEmpty, orElse: () => '');

  static String extensionOf(String name) {
    final dot = name.lastIndexOf('.');
    return dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
  }

  static String withoutExtension(String name) {
    final dot = name.lastIndexOf('.');
    return dot <= 0 ? name : name.substring(0, dot);
  }

  static List<FileSystemEntity> visible(Directory folder) {
    try {
      return [
        for (final e in folder.listSync(followLinks: false))
          if (!_name(e).startsWith('.') && !_name(e).startsWith('__MACOSX')) e,
      ];
    } on FileSystemException {
      return const [];
    }
  }

  static DateTime _modified(FileSystemEntity e) {
    try {
      return e.statSync().modified;
    } on FileSystemException {
      return DateTime.fromMillisecondsSinceEpoch(0);
    }
  }

  /// Finder's order (`localizedStandardCompare`): case-insensitive, numbers by value.
  static int naturalCompare(String a, String b) {
    final pattern = RegExp(r'(\d+)|(\D+)');
    final left = pattern.allMatches(a.toLowerCase()).toList();
    final right = pattern.allMatches(b.toLowerCase()).toList();
    for (var i = 0; i < left.length && i < right.length; i++) {
      final x = left[i].group(0)!;
      final y = right[i].group(0)!;
      final nx = int.tryParse(x);
      final ny = int.tryParse(y);
      final c = nx != null && ny != null ? nx.compareTo(ny) : x.compareTo(y);
      if (c != 0) return c;
    }
    return left.length.compareTo(right.length);
  }

  Future<List<Directory>> _allManga() async => [for (final e in visible(await folder())) if (e is Directory) e];

  SourceManga _manga(Directory folder, String rootPath) {
    final cover = visible(folder).whereType<File>().where((f) {
      final name = _name(f);
      return withoutExtension(name).toLowerCase() == 'cover' && imageExtensions.contains(extensionOf(name));
    }).firstOrNull;
    return SourceManga(
      url: _name(folder),
      title: _name(folder),
      thumbnailUrl: cover == null ? null : (LocalPaths.reference(cover.path, rootPath) ?? cover.uri.toString()),
    );
  }

  @override
  Future<MangasPage> popular(int page) async {
    final root = await folder();
    final list = await _allManga()
      ..sort((a, b) => naturalCompare(_name(a), _name(b)));
    return MangasPage([for (final f in list) _manga(f, root.path)], hasNextPage: false);
  }

  @override
  Future<MangasPage> latest(int page) async {
    final root = await folder();
    final list = await _allManga()
      ..sort((a, b) => _modified(b).compareTo(_modified(a)));
    return MangasPage([for (final f in list) _manga(f, root.path)], hasNextPage: false);
  }

  @override
  Future<MangasPage> search(String query, int page) async {
    final root = await folder();
    final needle = query.toLowerCase();
    return MangasPage(
      [
        for (final f in await _allManga())
          if (query.isEmpty || _name(f).toLowerCase().contains(needle)) _manga(f, root.path),
      ],
      hasNextPage: false,
    );
  }

  @override
  Future<SourceManga> details(SourceManga manga) async {
    final root = await folder();
    final dir = Directory('${root.path}/${manga.url}');
    final base = _manga(dir, root.path);
    final file = File('${dir.path}/details.json');
    if (!file.existsSync()) return SourceManga(url: base.url, title: base.title, thumbnailUrl: base.thumbnailUrl, initialized: true);
    try {
      final json = (jsonDecode(await file.readAsString()) as Map).cast<String, Object?>();
      // J2K's details.json status: 0 unknown, 1 ongoing, 2 completed, 3 licensed.
      final code = int.tryParse('${json['status'] ?? ''}');
      return SourceManga(
        url: base.url,
        title: (json['title'] as String?) ?? base.title,
        thumbnailUrl: base.thumbnailUrl,
        author: json['author'] as String?,
        artist: json['artist'] as String?,
        description: json['description'] as String?,
        genres: [for (final g in (json['genre'] as List? ?? const [])) if (g is String) g],
        status: MangaStatus.values.where((s) => s.code == code).firstOrNull ?? MangaStatus.unknown,
        initialized: true,
      );
    } on Object {
      return SourceManga(url: base.url, title: base.title, thumbnailUrl: base.thumbnailUrl, initialized: true);
    }
  }

  @override
  Future<List<SourceChapter>> chapters(SourceManga manga) async {
    final root = await folder();
    final dir = Directory('${root.path}/${manga.url}');
    final found = [
      for (final e in visible(dir))
        if (e is Directory || archiveExtensions.contains(extensionOf(_name(e)))) e,
    ]..sort((a, b) => naturalCompare(_name(b), _name(a)));
    return [
      for (final e in found)
        SourceChapter(
          url: '${manga.url}/${_name(e)}',
          name: e is Directory ? _name(e) : withoutExtension(_name(e)),
          dateUpload: _modified(e).millisecondsSinceEpoch,
        ),
    ];
  }

  static bool _isImageEntry(String name) => imageExtensions.contains(extensionOf(name)) && !name.startsWith('__MACOSX');

  @override
  Future<List<ReaderPage>> pages(SourceChapter chapter) async {
    final root = await folder();
    final location = '${root.path}/${chapter.url}';
    if (Directory(location).existsSync()) {
      final images = [
        for (final e in visible(Directory(location)))
          if (e is File && imageExtensions.contains(extensionOf(_name(e)))) e,
      ]..sort((a, b) => naturalCompare(_name(a), _name(b)));
      return [for (var i = 0; i < images.length; i++) ReaderPage(index: i, imageUrl: images[i].uri.toString())];
    }
    final archive = ZipDecoder().decodeBytes(await File(location).readAsBytes());
    final names = [for (final f in archive.files) if (f.isFile && _isImageEntry(f.name)) f.name]..sort(naturalCompare);
    return [for (var i = 0; i < names.length; i++) ReaderPage(index: i, url: '${chapter.url}#${names[i]}')];
  }

  /// A page in a folder is its file; one in an archive (`<manga>/<archive>#<entry>`) is read out of it.
  @override
  Future<String> imageUrl(ReaderPage page) async {
    final direct = page.imageUrl;
    if (direct != null) return direct;
    final split = page.url.indexOf('#');
    if (split < 0) throw StateError('No image for page ${page.index + 1}');
    final root = await folder();
    final archive = ZipDecoder().decodeBytes(await File('${root.path}/${page.url.substring(0, split)}').readAsBytes());
    final entry = archive.findFile(page.url.substring(split + 1));
    final bytes = entry?.readBytes();
    if (bytes == null) throw StateError('No image for page ${page.index + 1}');
    final ext = extensionOf(entry!.name);
    final mime = ext == 'jpg' ? 'image/jpeg' : 'image/$ext';
    return Uri.dataFromBytes(bytes, mimeType: mime).toString();
  }
}
