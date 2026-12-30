/// What library update notifications say and who posts them, ported from iOS `UpdateNotifications.swift`. The text is
/// pure Dart; posting is behind [UpdateNotifier], which the platform layer (local notifications) implements.
library;

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/db/records.dart';
import '../../../data/settings/setting_keys.dart';
import '../../../data/settings/setting_value.dart';
import '../../../data/settings/settings_providers.dart';
import '../../../l10n/l10n.dart';
import 'update_rules.dart';

/// A series that got new chapters in a library update.
class UpdatedSeries {
  const UpdatedSeries({
    required this.mangaId,
    required this.title,
    required this.chapters,
    this.coverUrl,
    this.referer,
  });

  /// From a chapter sync's new chapters.
  factory UpdatedSeries.from(MangaRecord manga, List<ChapterRecord> added, {String? referer}) => UpdatedSeries(
        mangaId: manga.id ?? 0,
        title: manga.title,
        coverUrl: manga.thumbnailUrl,
        referer: referer,
        chapters: [
          for (final c in ([...added]..sort((a, b) => a.sourceOrder.compareTo(b.sourceOrder))))
            if (c.id != null) UpdatedChapter(id: c.id!, name: c.name, number: c.chapterNumber),
        ],
      );

  factory UpdatedSeries.fromJson(Map<String, Object?> json) => UpdatedSeries(
        mangaId: (json['mangaID'] as num).toInt(),
        title: json['title'] as String,
        coverUrl: json['coverURL'] as String?,
        referer: json['referer'] as String?,
        chapters: [
          for (final c in (json['chapters'] as List).cast<Map<String, Object?>>())
            UpdatedChapter(id: (c['id'] as num).toInt(), name: c['name'] as String, number: (c['number'] as num).toDouble()),
        ],
      );

  final int mangaId;
  final String title;
  final String? coverUrl;

  /// The source's site, sent as `Referer` for the cover.
  final String? referer;

  /// Newest first.
  final List<UpdatedChapter> chapters;

  Map<String, Object?> toJson() => {
        'mangaID': mangaId,
        'title': title,
        'coverURL': coverUrl,
        'referer': referer,
        'chapters': [for (final c in chapters) {'id': c.id, 'name': c.name, 'number': c.number}],
      };

  UpdatedSeries withChapters(List<UpdatedChapter> chapters) => UpdatedSeries(
        mangaId: mangaId,
        title: title,
        coverUrl: coverUrl,
        referer: referer,
        chapters: chapters,
      );
}

class UpdatedChapter {
  const UpdatedChapter({required this.id, required this.name, required this.number});
  final int id;
  final String name;

  /// Below 0 when the name has no recognisable number.
  final double number;
}

/// Where a notification opens: the reader on a chapter, a manga's page, or the Updates list. The payload string is
/// what the platform layer carries through the notification (iOS `AppLink`).
sealed class UpdateLink {
  const UpdateLink();

  String get payload;

  static UpdateLink? parse(String? payload) {
    if (payload == null) return null;
    final parts = payload.split(':');
    return switch (parts) {
      ['updates'] => const UpdatesLink(),
      ['manga', final m] when int.tryParse(m) != null => MangaLink(int.parse(m)),
      ['reader', final m, final c] when int.tryParse(m) != null && int.tryParse(c) != null =>
        ReaderLink(int.parse(m), int.parse(c)),
      _ => null,
    };
  }
}

class UpdatesLink extends UpdateLink {
  const UpdatesLink();
  @override
  String get payload => 'updates';
}

class MangaLink extends UpdateLink {
  const MangaLink(this.mangaId);
  final int mangaId;
  @override
  String get payload => 'manga:$mangaId';
}

class ReaderLink extends UpdateLink {
  const ReaderLink(this.mangaId, this.chapterId);
  final int mangaId;
  final int chapterId;
  @override
  String get payload => 'reader:$mangaId:$chapterId';
}

/// What library update notifications say, kept apart from posting them so it can be tested.
abstract final class UpdateNotificationText {
  /// Up to this many updated series get a notification each, besides the summary.
  static const perSeriesLimit = 5;

  /// "Chapter 201", or the chapter's name when it has no number.
  static String chapterLabel(UpdatedChapter chapter, {L10n? l10n}) {
    if (chapter.number < 0) return chapter.name;
    final n = chapter.number;
    return (l10n ?? currentL10n()).recentsChapterNumber(n == n.roundToDouble() ? n.round().toString() : n.toString());
  }

  /// "Chapter 201", or "Chapter 201 · and 2 more" for the newest of several.
  static String body(UpdatedSeries series, {L10n? l10n}) {
    final s = l10n ?? currentL10n();
    if (series.chapters.isEmpty) return '';
    final more = series.chapters.length - 1;
    final newest = chapterLabel(series.chapters.first, l10n: s);
    return more > 0 ? '$newest · ${s.recentsAndMore(more)}' : newest;
  }

  /// One chapter opens in the reader; several open the manga.
  static UpdateLink link(UpdatedSeries series) => series.chapters.length == 1
      ? ReaderLink(series.mangaId, series.chapters.first.id)
      : MangaLink(series.mangaId);

  /// The summary, and a notification per series when there are few enough to read them all.
  static ({({String title, String body})? summary, List<UpdatedSeries> series}) plan(List<UpdatedSeries> updated) {
    final withChapters = [for (final s in updated) if (s.chapters.isNotEmpty) s];
    final summary = LibraryUpdateLogic.summary([
      for (final s in withChapters) (title: s.title, newChapters: s.chapters.length),
    ]);
    return (summary: summary, series: withChapters.length <= perSeriesLimit ? withChapters : const []);
  }

  /// What the voice assistant says for "What's new in my library": the last update's chapters still unread.
  static String whatsNew(List<UpdatedSeries> unread, {L10n? l10n}) {
    final l = l10n ?? currentL10n();
    final series = [for (final s in unread) if (s.chapters.isNotEmpty) s];
    if (series.isEmpty) return l.recentsWhatsNewNone;
    final total = series.fold(0, (sum, s) => sum + s.chapters.length);
    final chapters = l.recentsNewChapterCount(total);
    final titles = [for (final s in series) s.title];
    final named = switch (titles.length) {
      1 => titles[0],
      2 || 3 => l.recentsNamesAnd(titles.take(titles.length - 1).join(', '), titles.last),
      _ => l.recentsListAndMore(titles.take(3).join(', '), titles.length - 3),
    };
    return series.length == 1 ? l.recentsWhatsNewOne(chapters, named) : l.recentsWhatsNewMany(chapters, series.length, named);
  }
}

/// Posts library update notifications. The platform layer (local notifications on iOS and Android) implements it and
/// overrides [updateNotifierProvider]; the default posts nothing. It should show [UpdateNotificationText.plan]'s
/// summary and per-series notifications, grouped per manga, and carry [UpdateNotificationText.link]'s payload.
abstract interface class UpdateNotifier {
  Future<void> post(List<UpdatedSeries> updated);

  /// Asks for permission to notify (iOS `requestNotificationPermission`); true when granted.
  Future<bool> requestPermission();
}

class NoopUpdateNotifier implements UpdateNotifier {
  const NoopUpdateNotifier();
  @override
  Future<void> post(List<UpdatedSeries> updated) async {}
  @override
  Future<bool> requestPermission() async => false;
}

final updateNotifierProvider = Provider<UpdateNotifier>((ref) => const NoopUpdateNotifier());

/// The last update's new chapters, kept so "what's new" and the Updates link can show them (iOS
/// `UpdateNotifier.remember` / `lastUpdate`).
const lastUpdateKey = StringKey('library_update_last_new', SettingKind.string, '', synced: false);

abstract interface class LastUpdateStore {
  void remember(List<UpdatedSeries> updated);
  List<UpdatedSeries> lastUpdate();
}

class MemoryLastUpdateStore implements LastUpdateStore {
  List<UpdatedSeries> _last = const [];

  @override
  void remember(List<UpdatedSeries> updated) => _last = [for (final s in updated) if (s.chapters.isNotEmpty) s];

  @override
  List<UpdatedSeries> lastUpdate() => _last;
}

/// Stored in the settings as JSON; falls back to memory before the store is open.
class SettingsLastUpdateStore implements LastUpdateStore {
  SettingsLastUpdateStore(this._ref);
  final Ref _ref;
  final _memory = MemoryLastUpdateStore();

  @override
  void remember(List<UpdatedSeries> updated) {
    _memory.remember(updated);
    final store = _ref.read(settingsStoreProvider).value;
    store?.set(lastUpdateKey, jsonEncode([for (final s in _memory.lastUpdate()) s.toJson()]));
  }

  @override
  List<UpdatedSeries> lastUpdate() {
    final store = _ref.read(settingsStoreProvider).value;
    final raw = store?.get(lastUpdateKey) ?? '';
    if (raw.isEmpty) return _memory.lastUpdate();
    try {
      return [for (final j in (jsonDecode(raw) as List).cast<Map<String, Object?>>()) UpdatedSeries.fromJson(j)];
    } catch (_) {
      return const [];
    }
  }
}

final lastUpdateStoreProvider = Provider<LastUpdateStore>((ref) => SettingsLastUpdateStore(ref));
