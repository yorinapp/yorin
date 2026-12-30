/// The OpenSubtitles v3 Stremio add-on: subtitles by IMDb id, plus season and episode for series (port of
/// `MediaCore/OpenSubtitlesAddon.swift`).
library;

import 'dart:convert';

import 'media_http.dart';
import 'media_language.dart';
import 'media_models.dart';
import 'subtitle_file_hints.dart';

class OpenSubtitlesAddon {
  const OpenSubtitlesAddon(this.http);

  static const baseUrl = 'https://opensubtitles-v3.strem.io';

  final MediaHttp http;

  /// Series when both season and episode are given, otherwise movie; [hints] (file name, size, OpenSubtitles hash) go
  /// in the extras segment so the add-on can match the release.
  static String url({required String imdbId, int? season, int? episode, SubtitleFileHints? hints}) {
    final extras = hints?.extraSegment ?? '';
    final tail = extras.isEmpty ? '' : '/$extras';
    if (season != null && episode != null) return '$baseUrl/subtitles/series/$imdbId:$season:$episode$tail.json';
    return '$baseUrl/subtitles/movie/$imdbId$tail.json';
  }

  /// Entries without a URL and repeated URLs are dropped. Labels are language names; repeats get " 2", " 3" ….
  static List<SubtitleRef> parse(String body) {
    Object? root;
    try {
      root = jsonDecode(body);
    } on FormatException {
      return const [];
    }
    if (root is! Map) return const [];
    final items = root['subtitles'];
    if (items is! List) return const [];
    final seenUrls = <String>{};
    final labelCounts = <String, int>{};
    final result = <SubtitleRef>[];
    for (final item in items) {
      if (item is! Map) continue;
      final url = item['url'];
      if (url is! String || url.isEmpty || !seenUrls.add(url)) continue;
      final rawLang = item['lang'];
      final lang = rawLang is String && rawLang.isNotEmpty ? rawLang : null;
      final name = MediaLanguage.displayName(lang);
      final count = (labelCounts[name] ?? 0) + 1;
      labelCounts[name] = count;
      result.add(SubtitleRef(url: url, label: count == 1 ? name : '$name $count', lang: lang));
    }
    return result;
  }

  /// Empty on any failure.
  Future<List<SubtitleRef>> subtitles({required String imdbId, int? season, int? episode, SubtitleFileHints? hints}) async {
    try {
      final response = await http.get(
        url(imdbId: imdbId, season: season, episode: episode, hints: hints),
        headers: const {'Accept': 'application/json'},
      );
      if (response.status != 200) return const [];
      return parse(response.text);
    } catch (_) {
      return const [];
    }
  }
}
