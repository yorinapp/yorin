import '../../domain/media/media_models.dart';
import 'media_json.dart';

/// Turns the prelude's normalised `getVideoSources` results (docs/MEDIA-HOST.md) into the domain's [MediaStream]s for
/// the player. A port of MangaKit's `MediaStreamMapping`.
abstract final class MediaStreamMapping {
  static List<MediaStream> streams(Object? json) =>
      json is List ? [for (final item in json) ?stream(item)] : const [];

  static MediaStream? stream(Object? json) {
    final object = jsonObject(json);
    final url = jsonNonEmpty(object?['url']);
    if (object == null || url == null) return null;
    final headers = <String, String>{
      for (final MapEntry(:key, :value) in (jsonObject(object['headers']) ?? const {}).entries)
        key: ?jsonString(value),
    };
    return MediaStream(
      url: url,
      quality: jsonNonEmpty(object['quality']),
      label: jsonNonEmpty(object['label']),
      container: StreamContainer.fromRaw(jsonString(object['container'])) ?? StreamContainer.sniff(url),
      headers: headers,
      kind: StreamKind.parse(jsonString(object['kind'])),
      audioLang: jsonNonEmpty(object['audioLang']),
      subtitles: [for (final item in _list(object['subtitles'])) ?subtitle(item)],
      skips: [for (final item in _list(object['skips'])) ?skip(item)],
    );
  }

  /// A list field, or none when the script put something else there (iOS `json[...]?.array ?? []`).
  static List<Object?> _list(Object? value) => value is List ? value : const [];

  static SubtitleRef? subtitle(Object? json) {
    final object = jsonObject(json);
    final url = jsonNonEmpty(object?['url']);
    if (object == null || url == null) return null;
    final lang = jsonNonEmpty(object['lang']);
    return SubtitleRef(
      url: url,
      label: jsonNonEmpty(object['label']) ?? lang ?? 'Subtitles',
      lang: lang,
      format: jsonNonEmpty(object['format']),
      isDefault: jsonBool(object['default']),
    );
  }

  /// `{type: intro|outro|recap, start, end}` in seconds → milliseconds. Zangetsu-style names (`op`, `ed`, `opening`,
  /// `ending`, `credits`) are accepted too.
  static SkipSegment? skip(Object? json) {
    final object = jsonObject(json);
    final start = jsonDouble(object?['start']);
    final end = jsonDouble(object?['end']);
    if (object == null || start == null || end == null || end <= start) return null;
    final type = switch ((jsonString(object['type']) ?? '').toLowerCase()) {
      'intro' || 'op' || 'opening' => SkipType.op,
      'outro' || 'ed' || 'ending' || 'credits' || 'outro-credits' => SkipType.ed,
      'recap' => SkipType.recap,
      'mixed-op' => SkipType.mixedOp,
      'mixed-ed' => SkipType.mixedEd,
      _ => null,
    };
    if (type == null) return null;
    return SkipSegment(type: type, startMs: (start * 1000).truncate(), endMs: (end * 1000).truncate());
  }
}
