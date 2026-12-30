/// Bookmarks with a place and highlights with an optional note (iOS `NovelAnnotationRecord` and the `novelAnnotations`,
/// `saveNovelAnnotation`, `deleteNovelAnnotation` queries; table `novel_annotation`). One row per (novel, chapter
/// url, locator, kind). The repository of the data layer has no annotation queries, so the reader keeps them here.
library;

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqlite3/sqlite3.dart';

import '../../../data/db/providers.dart';
import '../../../data/db/records.dart';
import '../../../data/db/yorin_database.dart';

enum NovelAnnotationKind {
  bookmark(0),
  highlight(1);

  const NovelAnnotationKind(this.code);
  final int code;

  static NovelAnnotationKind fromCode(int code) => code == 1 ? highlight : bookmark;
}

class NovelAnnotation {
  const NovelAnnotation({
    this.id,
    required this.novelId,
    required this.chapterUrl,
    required this.locator,
    this.kind = NovelAnnotationKind.bookmark,
    this.color = 0,
    this.text = '',
    this.note = '',
    this.createdAt = 0,
    this.updatedAt = 0,
  });

  static const maxColor = 3;
  static const maxTextLength = 1000;

  factory NovelAnnotation.fromRow(Row r) => NovelAnnotation(
        id: r['_id'] as int?,
        novelId: r['novel_id'] as int,
        chapterUrl: r['chapter_url'] as String,
        locator: r['locator'] as String,
        kind: NovelAnnotationKind.fromCode((r['kind'] as int?) ?? 0),
        color: (r['color'] as int?) ?? 0,
        text: (r['text'] as String?) ?? '',
        note: (r['note'] as String?) ?? '',
        createdAt: (r['created_at'] as int?) ?? 0,
        updatedAt: (r['updated_at'] as int?) ?? 0,
      );

  final int? id;
  final int novelId;
  final String chapterUrl;

  /// The reader's locator JSON.
  final String locator;
  final NovelAnnotationKind kind;

  /// 0 to 3 (yellow, green, blue, pink).
  final int color;
  final String text;
  final String note;
  final Millis createdAt;
  final Millis updatedAt;

  /// The locator as an object, null when it is not JSON.
  Map<String, dynamic>? get locatorObject {
    try {
      final v = jsonDecode(locator);
      return v is Map<String, dynamic> ? v : null;
    } catch (_) {
      return null;
    }
  }

  NovelAnnotation copyWith({int? color, String? note}) => NovelAnnotation(
        id: id,
        novelId: novelId,
        chapterUrl: chapterUrl,
        locator: locator,
        kind: kind,
        color: color ?? this.color,
        text: text,
        note: note ?? this.note,
        createdAt: createdAt,
        updatedAt: updatedAt,
      );

  /// The quoted text cut to [maxTextLength] code points (the same count on every platform).
  static String clampedText(String text) {
    final runes = text.runes;
    return runes.length > maxTextLength ? String.fromCharCodes(runes.take(maxTextLength)) : text;
  }

  /// A locator as JSON with sorted keys, so the same place gives the same row.
  static String encodeLocator(Map<String, dynamic> locator) {
    Object? sorted(Object? v) => v is Map ? {for (final k in (v.keys.toList()..sort())) k: sorted(v[k])} : v;
    return jsonEncode(sorted(locator));
  }
}

class NovelAnnotationStore {
  NovelAnnotationStore(this.db);
  final YorinDatabase db;

  /// A novel's annotations, oldest first.
  List<NovelAnnotation> of(int novelId) => db.read((raw) => [
        for (final r in raw.select(
          'SELECT * FROM novel_annotation WHERE novel_id = ? ORDER BY created_at, _id',
          [novelId],
        ))
          NovelAnnotation.fromRow(r),
      ]);

  /// Adds or updates an annotation. A row with an id is updated in place; without one it upserts on (novel, chapter,
  /// locator, kind). Stamps `updated_at` (and `created_at` when new), clamps the colour and cuts the text.
  void save(NovelAnnotation annotation, {Millis? now}) => db.write({'novel_annotation'}, (raw) {
        final time = now ?? nowMillis();
        final color = annotation.color.clamp(0, NovelAnnotation.maxColor);
        final text = NovelAnnotation.clampedText(annotation.text);
        var id = annotation.id;
        var created = annotation.createdAt;
        if (id == null) {
          final found = raw.select(
            'SELECT _id, created_at FROM novel_annotation WHERE novel_id = ? AND chapter_url = ? AND locator = ? AND kind = ?',
            [annotation.novelId, annotation.chapterUrl, annotation.locator, annotation.kind.code],
          );
          if (found.isNotEmpty) {
            id = found.first['_id'] as int;
            created = found.first['created_at'] as int;
          }
        }
        if (created == 0) created = time;
        if (id == null) {
          raw.execute(
            'INSERT INTO novel_annotation (novel_id, chapter_url, locator, kind, color, text, note, created_at, updated_at) '
            'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)',
            [annotation.novelId, annotation.chapterUrl, annotation.locator, annotation.kind.code, color, text, annotation.note, created, time],
          );
        } else {
          raw.execute(
            'UPDATE novel_annotation SET color = ?, text = ?, note = ?, locator = ?, updated_at = ? WHERE _id = ?',
            [color, text, annotation.note, annotation.locator, time, id],
          );
        }
      });

  void delete(int id) => db.write({'novel_annotation'}, (raw) => raw.execute('DELETE FROM novel_annotation WHERE _id = ?', [id]));
}

final novelAnnotationStoreProvider = Provider<NovelAnnotationStore>((ref) => NovelAnnotationStore(ref.watch(databaseProvider)));
