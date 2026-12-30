/// Settings › Sync › Continuity (iOS `Sync/SpotlightIndexer.swift` and `Sync/Continuity.swift`):
/// - Spotlight: the library in system search (title, author, artist, genres and source as keywords, a small cover),
///   kept up to date from the library itself; tapping a result opens the manga.
/// - Handoff: the details page advertises "viewing manga X" and the reader "reading chapter Y of X at page Z"; the
///   other device opens the manga or resumes the chapter at that page, finding its own copy by source and URL (or
///   making one from what was sent).
/// The Runner's `ContinuityChannel` (`ios/Runner/SceneDelegate.swift`, channel `app.yorin/continuity`) talks to
/// CoreSpotlight and NSUserActivity; elsewhere both do nothing, as on platforms without them.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/services/deep_links.dart';
import '../../../data/db/providers.dart';
import '../../../data/db/records.dart';
import '../../../data/db/repositories/manga_repository.dart';
import '../../../data/settings/setting_keys.dart';
import '../../../data/settings/setting_value.dart';
import '../../../data/settings/settings_providers.dart';
import '../../../domain/manga.dart';
import '../../../l10n/l10n.dart';
import '../../../sources/manga_source.dart';
import '../account_state.dart';
import '../continue_on/continue_on_widgets.dart';

// Handoff.

/// The activity types and user-info keys (iOS `Handoff`). Both builds use the same types, and so does the native
/// app, so they hand off to each other.
abstract final class Handoff {
  static const mangaType = 'app.yorin.reader.manga';
  static const chapterType = 'app.yorin.reader.chapter';

  static const source = 'source';
  static const url = 'url';
  static const title = 'title';
  static const thumbnail = 'thumbnail';
  static const chapterUrl = 'chapterURL';
  static const chapterName = 'chapterName';
  static const page = 'page';

  /// iOS `Handoff.describe(_:manga:webURL:)`.
  static HandoffActivity manga({
    required int sourceId,
    required String url,
    required String title,
    String? thumbnail,
    Uri? webUrl,
  }) => HandoffActivity(
    type: mangaType,
    title: title,
    webpageUrl: webUrl,
    targetContentIdentifier: '$sourceId\n$url',
    userInfo: {
      source: '$sourceId',
      Handoff.url: url,
      Handoff.title: title,
      Handoff.thumbnail: ?thumbnail,
    },
    requiredKeys: const [source, Handoff.url],
  );

  /// iOS `Handoff.describe(_:manga:chapter:page:webURL:)`: the manga's activity with the chapter and page added.
  static HandoffActivity chapter({
    required int sourceId,
    required String url,
    required String title,
    String? thumbnail,
    required String chapterUrl,
    required String chapterName,
    required int page,
    Uri? webUrl,
  }) {
    final base = manga(sourceId: sourceId, url: url, title: title, thumbnail: thumbnail, webUrl: webUrl);
    return HandoffActivity(
      type: chapterType,
      title: '$title – $chapterName',
      webpageUrl: webUrl,
      targetContentIdentifier: base.targetContentIdentifier,
      userInfo: {...base.userInfo, Handoff.chapterUrl: chapterUrl, Handoff.chapterName: chapterName, Handoff.page: page},
      requiredKeys: const [source, Handoff.url, Handoff.chapterUrl],
    );
  }

  /// What an incoming activity points at (iOS `Handoff.target(from:)`); null without a URL or source.
  static HandoffTarget? target(Map<Object?, Object?>? info) {
    if (info == null) return null;
    final url = info[Handoff.url];
    if (url is! String) return null;
    final rawSource = info[source];
    final sourceId = switch (rawSource) {
      final String text => int.tryParse(text),
      final num n => n.toInt(),
      _ => null,
    };
    if (sourceId == null) return null;
    final rawPage = info[page];
    return HandoffTarget(
      source: sourceId,
      url: url,
      title: info[title] is String ? info[title]! as String : url,
      thumbnail: info[thumbnail] is String ? info[thumbnail] as String? : null,
      chapterUrl: info[chapterUrl] is String ? info[chapterUrl] as String? : null,
      page: rawPage is num ? rawPage.toInt() : null,
    );
  }

  /// iOS `ReaderModel.webURL(chapterURL:baseURL:)`: an absolute URL as it is, a relative one joined to the site.
  static Uri? webUrl(String url, MangaSource? source) {
    if (url.startsWith('http://') || url.startsWith('https://')) return Uri.tryParse(url);
    final base = switch (source) {
      final WebsiteSource site => site.baseUrl?.trim() ?? '',
      _ => '',
    };
    if (base.isEmpty) return null;
    final root = base.endsWith('/') ? base.substring(0, base.length - 1) : base;
    return Uri.tryParse(root + (url.startsWith('/') ? url : '/$url'));
  }
}

/// One NSUserActivity's contents.
@immutable
class HandoffActivity {
  const HandoffActivity({
    required this.type,
    required this.title,
    required this.userInfo,
    required this.requiredKeys,
    this.webpageUrl,
    this.targetContentIdentifier,
  });

  final String type;
  final String title;
  final Map<String, Object> userInfo;
  final List<String> requiredKeys;
  final Uri? webpageUrl;
  final String? targetContentIdentifier;

  Map<String, Object?> toMap() => {
    'type': type,
    'title': title,
    'userInfo': userInfo,
    'requiredKeys': requiredKeys,
    'webpageURL': webpageUrl?.toString(),
    'targetContentIdentifier': targetContentIdentifier,
  };

  @override
  bool operator ==(Object other) =>
      other is HandoffActivity &&
      other.type == type &&
      other.title == title &&
      mapEquals(other.userInfo, userInfo) &&
      listEquals(other.requiredKeys, requiredKeys) &&
      other.webpageUrl == webpageUrl &&
      other.targetContentIdentifier == targetContentIdentifier;

  @override
  int get hashCode => Object.hash(type, title, Object.hashAll(userInfo.entries.map((e) => '${e.key}=${e.value}')), webpageUrl);
}

// The platform.

/// One library entry for Spotlight.
@immutable
class SpotlightItem {
  const SpotlightItem({
    required this.id,
    required this.title,
    required this.description,
    this.creator,
    this.artist,
    this.alternateNames = const [],
    this.keywords = const [],
    this.thumbnailUrl,
    this.thumbnailHeaders = const {},
  });

  final String id;
  final String title;
  final String description;
  final String? creator;
  final String? artist;
  final List<String> alternateNames;
  final List<String> keywords;

  /// The cover, which the Runner fetches (with the source's headers) and makes a small JPEG of.
  final String? thumbnailUrl;
  final Map<String, String> thumbnailHeaders;

  Map<String, Object?> toMap() => {
    'id': id,
    'domain': SpotlightIndexer.domain,
    'title': title,
    'description': description,
    'creator': creator,
    'artist': artist,
    'alternateNames': alternateNames,
    'keywords': keywords,
    'thumbnailURL': thumbnailUrl,
    'thumbnailHeaders': thumbnailHeaders,
  };
}

/// CoreSpotlight and NSUserActivity, behind an interface for tests and other platforms.
abstract interface class ContinuityPlatform {
  bool get supported;
  Future<void> setActivity(HandoffActivity? activity);
  Future<bool> index(List<SpotlightItem> items);
  Future<void> delete(List<String> ids);
  Future<void> deleteDomain(String domain);

  /// Starts delivering incoming activities to [onContinue], first those that arrived before (the one that launched
  /// the app).
  Future<void> listen(void Function(Map<Object?, Object?> payload) onContinue);
}

class NoContinuityPlatform implements ContinuityPlatform {
  const NoContinuityPlatform();
  @override
  bool get supported => false;
  @override
  Future<void> setActivity(HandoffActivity? activity) async {}
  @override
  Future<bool> index(List<SpotlightItem> items) async => false;
  @override
  Future<void> delete(List<String> ids) async {}
  @override
  Future<void> deleteDomain(String domain) async {}
  @override
  Future<void> listen(void Function(Map<Object?, Object?> payload) onContinue) async {}
}

class ChannelContinuityPlatform implements ContinuityPlatform {
  ChannelContinuityPlatform([MethodChannel? channel]) : _channel = channel ?? const MethodChannel('app.yorin/continuity');
  final MethodChannel _channel;

  @override
  bool get supported => true;

  Future<T?> _call<T>(String method, [Object? arguments]) async {
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  @override
  Future<void> setActivity(HandoffActivity? activity) => _call<void>('setActivity', activity?.toMap());

  @override
  Future<bool> index(List<SpotlightItem> items) async =>
      await _call<bool>('index', {'items': [for (final i in items) i.toMap()]}) ?? false;

  @override
  Future<void> delete(List<String> ids) => _call<void>('delete', {'ids': ids});

  @override
  Future<void> deleteDomain(String domain) => _call<void>('deleteDomain', {'domain': domain});

  @override
  Future<void> listen(void Function(Map<Object?, Object?> payload) onContinue) async {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'continue' && call.arguments is Map) onContinue(call.arguments as Map<Object?, Object?>);
    });
    final waiting = await _call<List<Object?>>('ready') ?? const [];
    for (final payload in waiting) {
      if (payload is Map) onContinue(payload);
    }
  }
}

final continuityPlatformProvider = Provider<ContinuityPlatform>(
  (ref) => !kIsWeb && Platform.isIOS ? ChannelContinuityPlatform() : const NoContinuityPlatform(),
);

// Advertising.

/// The Handoff activity this device advertises (iOS `.userActivity(_:isActive:)` on the details page and the
/// reader). Each screen that advertises holds an entry; the newest one is current, and closing it brings back the
/// one under it (the details page under the reader). Nothing is advertised while Settings › Sync › Handoff is off.
final handoffPublisherProvider = NotifierProvider<HandoffPublisher, HandoffActivity?>(HandoffPublisher.new);

class HandoffPublisher extends Notifier<HandoffActivity?> {
  final _entries = <({Object owner, HandoffActivity activity})>[];

  @override
  HandoffActivity? build() {
    ref.listen(boolSettingProvider(AccountKeys.handoff), (_, _) => _publish());
    return null;
  }

  bool get _enabled => ref.read(boolSettingProvider(AccountKeys.handoff));

  /// Advertises [activity] for [owner], replacing what it advertised before.
  void advertise(Object owner, HandoffActivity activity) {
    final index = _entries.indexWhere((e) => identical(e.owner, owner));
    if (index >= 0) {
      if (_entries[index].activity == activity) return;
      _entries[index] = (owner: owner, activity: activity);
    } else {
      _entries.add((owner: owner, activity: activity));
    }
    _publish();
  }

  /// [owner] stops advertising (its screen closed). Called from a widget's `dispose` or a provider's `onDispose`, so
  /// the state changes in a microtask, outside the tree's or the provider's teardown.
  void withdraw(Object owner) {
    final before = _entries.length;
    _entries.removeWhere((e) => identical(e.owner, owner));
    if (_entries.length != before) scheduleMicrotask(_publish);
  }

  void _publish() {
    // A withdraw's microtask can run after the container is gone (the reader closing with the app's container).
    if (!ref.mounted) return;
    final next = _enabled && _entries.isNotEmpty ? _entries.last.activity : null;
    if (next == state) return;
    state = next;
    unawaited(ref.read(continuityPlatformProvider).setActivity(next));
  }
}

// Spotlight.

/// iOS `SpotlightIndexer`: follows the library while Settings › Sync › Spotlight is on, indexing what is new or
/// changed (by a signature of the fields shown) and removing what left; turning it off empties the index.
class SpotlightIndexer {
  SpotlightIndexer(this.ref);

  final Ref ref;

  static const domain = 'library';

  /// The signatures last indexed, by identifier (iOS `spotlight_signatures`).
  static const signaturesKey = StringKey('spotlight_signatures', SettingKind.string, '', synced: false);

  static String identifier(int mangaId) => 'manga/$mangaId';

  static int? mangaId(String identifier) =>
      identifier.startsWith('manga/') ? int.tryParse(identifier.substring('manga/'.length)) : null;

  static String signature(MangaRecord manga) =>
      [manga.title, manga.author ?? '', manga.artist ?? '', manga.genre ?? '', manga.thumbnailUrl ?? ''].join('\u001F');

  /// What changed between the last indexing and [library]: the signatures now, the manga to (re)index and the
  /// identifiers to remove.
  static ({Map<String, String> current, List<MangaRecord> changed, List<String> removed}) plan(
    Map<String, String> previous,
    List<MangaRecord> library,
  ) {
    final current = <String, String>{};
    final changed = <MangaRecord>[];
    for (final manga in library) {
      final id = manga.id;
      if (id == null) continue;
      final key = identifier(id);
      final sig = signature(manga);
      current[key] = sig;
      if (previous[key] != sig) changed.add(manga);
    }
    final removed = [for (final key in previous.keys) if (!current.containsKey(key)) key];
    return (current: current, changed: changed, removed: removed);
  }

  /// The Spotlight entry for [manga] (iOS `item(for:)`).
  static SpotlightItem item(MangaRecord manga, {required String sourceName, Map<String, String> headers = const {}}) {
    final cover = manga.thumbnailUrl;
    final people = [manga.author, manga.artist].whereType<String>().where((p) => p.isNotEmpty).toList();
    return SpotlightItem(
      id: identifier(manga.id ?? 0),
      title: manga.title,
      description: [people.join(', '), sourceName].where((p) => p.isNotEmpty).join(' · '),
      creator: manga.author,
      artist: manga.artist,
      alternateNames: people,
      keywords: [...manga.sourceManga.genres, ...people, sourceName],
      thumbnailUrl: cover != null && (cover.startsWith('http://') || cover.startsWith('https://')) ? cover : null,
      thumbnailHeaders: headers,
    );
  }

  ProviderSubscription<AsyncValue<List<LibraryManga>>>? _library;
  Timer? _settle;
  bool _running = false;
  List<MangaRecord>? _queued;

  ContinuityPlatform get _platform => ref.read(continuityPlatformProvider);

  /// Follows the library while [enabled]; off empties the index.
  void update({required bool enabled}) {
    _library?.close();
    _library = null;
    _settle?.cancel();
    if (!_platform.supported) return;
    if (!enabled) {
      unawaited(_clear());
      return;
    }
    _library = ref.listen(libraryProvider, (_, next) {
      final entries = next.value;
      if (entries == null) return;
      // Library emissions come in bursts (reading changes counts); index once they settle.
      _settle?.cancel();
      _settle = Timer(const Duration(seconds: 2), () => unawaited(_index([for (final e in entries) e.manga])));
    }, fireImmediately: true);
  }

  void dispose() {
    _library?.close();
    _settle?.cancel();
  }

  Future<void> _clear() async {
    final store = await ref.read(settingsStoreProvider.future);
    await store.set(signaturesKey, '');
    await _platform.deleteDomain(domain);
  }

  Future<void> _index(List<MangaRecord> library) async {
    if (_running) {
      _queued = library;
      return;
    }
    _running = true;
    try {
      final store = await ref.read(settingsStoreProvider.future);
      final previous = _decode(store.get(signaturesKey));
      final work = plan(previous, library);
      if (work.removed.isNotEmpty) await _platform.delete(work.removed);
      for (var start = 0; start < work.changed.length; start += 25) {
        final batch = work.changed.sublist(start, (start + 25).clamp(0, work.changed.length));
        final items = <SpotlightItem>[];
        for (final manga in batch) {
          final source = ref.read(sourceByIdProvider(manga.source));
          items.add(item(manga, sourceName: source?.name ?? '', headers: source?.headers ?? const {}));
        }
        if (!await _platform.index(items)) return;
      }
      await store.set(signaturesKey, jsonEncode(work.current));
    } catch (_) {
      // Best effort, as iOS logs and stops.
    } finally {
      _running = false;
      final queued = _queued;
      _queued = null;
      if (queued != null) unawaited(_index(queued));
    }
  }

  static Map<String, String> _decode(String text) {
    if (text.isEmpty) return {};
    try {
      return (jsonDecode(text) as Map).map((k, v) => MapEntry(k as String, v as String));
    } catch (_) {
      return {};
    }
  }
}

final spotlightIndexerProvider = Provider<SpotlightIndexer>((ref) {
  final indexer = SpotlightIndexer(ref);
  ref.onDispose(indexer.dispose);
  ref.listen(boolSettingProvider(AccountKeys.spotlight), (_, on) => indexer.update(enabled: on), fireImmediately: true);
  return indexer;
});

// Continuing.

/// What a continued activity opens, and the page a handed-off chapter resumes at (iOS `ContinuityCenter`).
final continuityCenterProvider = NotifierProvider<ContinuityCenter, String?>(ContinuityCenter.new);

/// The state is the "Couldn't continue" message, if any.
class ContinuityCenter extends Notifier<String?> {
  final _resumePages = <int, int>{};

  @override
  String? build() => null;

  void dismissMessage() => state = null;

  /// The page a handed-off chapter opens at, once.
  int? takeResumePage(int chapterId) => _resumePages.remove(chapterId);

  /// Starts listening to the Runner: called once the shell can navigate.
  Future<void> start() async {
    ref.read(spotlightIndexerProvider);
    await ref.read(continuityPlatformProvider).listen((payload) => unawaited(handle(payload)));
  }

  /// A Spotlight result (`manga/<id>`) or a handed-off manga or chapter.
  Future<void> handle(Map<Object?, Object?> payload) async {
    final type = payload['type'];
    if (type == 'spotlight') {
      final id = SpotlightIndexer.mangaId(payload['identifier'] as String? ?? '');
      if (id != null) ref.read(deepLinkCenterProvider.notifier).open(MangaLink(id));
      return;
    }
    if (type != Handoff.mangaType && type != Handoff.chapterType) return;
    final target = Handoff.target(payload['userInfo'] as Map<Object?, Object?>?);
    if (target == null) return;
    try {
      final found = await resolve(target);
      final chapterId = found.chapterId;
      if (chapterId != null) {
        if (target.page case final page?) _resumePages[chapterId] = page;
        ref.read(deepLinkCenterProvider.notifier).open(ReaderLink(mangaId: found.mangaId, chapterId: chapterId));
      } else {
        ref.read(deepLinkCenterProvider.notifier).open(MangaLink(found.mangaId));
      }
    } catch (error) {
      state = currentL10n().accountCouldntOpen(target.title, '$error');
    }
  }

  /// This device's manga for [target] (made from it when missing) and its chapter, fetching the chapter list from the
  /// source when the chapter is not here yet (iOS `ContinuityCenter.resolve`).
  Future<({int mangaId, int? chapterId})> resolve(HandoffTarget target) async {
    final mangas = ref.read(mangaRepositoryProvider);
    final chapters = ref.read(chapterRepositoryProvider);
    var manga = mangas.byUrl(target.url, target.source) ??
        mangas.networkToLocal(SourceManga(url: target.url, title: target.title, thumbnailUrl: target.thumbnail), target.source);
    final mangaId = manga.id!;
    final wanted = target.chapterUrl;
    if (wanted == null) return (mangaId: mangaId, chapterId: null);
    int? find() {
      for (final c in chapters.chaptersOf(mangaId)) {
        if (c.url == wanted) return c.id;
      }
      return null;
    }

    var chapterId = find();
    if (chapterId == null) {
      final source = ref.read(sourceByIdProvider(target.source));
      if (source == null) return (mangaId: mangaId, chapterId: null);
      final fetched = await source.chapters(manga.sourceManga);
      if (fetched.isEmpty) return (mangaId: mangaId, chapterId: null);
      manga = mangas.byId(mangaId) ?? manga;
      chapters.syncChapters(fetched, manga);
      chapterId = find();
    }
    return (mangaId: mangaId, chapterId: chapterId);
  }
}
