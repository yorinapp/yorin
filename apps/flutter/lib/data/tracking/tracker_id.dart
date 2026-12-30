/// The trackers and their stored ids, ported from iOS `TrackerID` (J2K's `TrackManager` ids: they are stored in the
/// database and in backups, so they never change).
library;

import 'dart:ui' show Color;

import 'package:flutter/foundation.dart' show defaultTargetPlatform, TargetPlatform;

import '../../l10n/l10n.dart';

/// A status a tracker offers: the value stored in `manga_sync.status` and its title.
class TrackerStatus {
  const TrackerStatus(this.value, this.title);
  final int value;

  /// The tracker's own English name for the status; code matches on it, so it is never translated.
  final String title;

  /// [title] in the app's language, for display.
  String label(L10n l10n) => switch (title) {
        'Reading' => l10n.coreTrackStatusReading,
        'Completed' => l10n.coreTrackStatusCompleted,
        'On hold' => l10n.coreTrackStatusOnHold,
        'Dropped' => l10n.coreTrackStatusDropped,
        'Plan to read' => l10n.coreTrackStatusPlanToRead,
        'Rereading' => l10n.coreTrackStatusRereading,
        'Currently reading' => l10n.coreTrackStatusCurrentlyReading,
        'Want to read' => l10n.coreTrackStatusWantToRead,
        'Reading list' => l10n.coreTrackStatusReadingList,
        'Complete list' => l10n.coreTrackStatusCompleteList,
        'On hold list' => l10n.coreTrackStatusOnHoldList,
        'Unfinished list' => l10n.coreTrackStatusUnfinishedList,
        'Wish list' => l10n.coreTrackStatusWishList,
        'Unread' => l10n.coreTrackStatusUnread,
        'Paused' => l10n.coreTrackStatusPaused,
        'Considering' => l10n.coreTrackStatusConsidering,
        _ => title,
      };

  @override
  bool operator ==(Object other) => other is TrackerStatus && other.value == value && other.title == title;
  @override
  int get hashCode => Object.hash(value, title);
}

/// How a tracker is logged in to.
enum TrackerLoginKind {
  /// A browser sign-in that comes back to the app through a `mihon://<tracker>-auth` link.
  oauth,

  /// A username (or email) and a password, in the app.
  password,

  /// A pasted API token.
  token,

  /// A server address plus an account or key (Komga, Kavita, Suwayomi).
  server,

  /// The site's own login page in a web view (Novel Updates, NovelList): only its session is kept.
  web,
}

enum TrackerId {
  myAnimeList(1, 'MyAnimeList'),
  aniList(2, 'AniList'),
  kitsu(3, 'Kitsu'),
  shikimori(4, 'Shikimori'),
  bangumi(5, 'Bangumi'),
  komga(6, 'Komga'),
  mangaUpdates(7, 'MangaUpdates'),
  kavita(8, 'Kavita'),
  suwayomi(9, 'Suwayomi'),
  hikka(10, 'Hikka'),
  mangaBaka(11, 'MangaBaka'),
  // Android's Comick tracker (comick.dev).
  comick(12, 'Comick'),
  // Movies & TV (the Android build's ids, also in `media_track` and backups).
  simkl(101, 'Simkl'),
  trakt(7701, 'Trakt'),
  // Books (novels' `novel_track` only).
  hardcover(7702, 'Hardcover'),
  // Novel websites without an api, logged in on their own page (novels' `novel_track` only; Android's ids).
  novelUpdates(7710, 'Novel Updates'),
  novelList(7711, 'NovelList');

  const TrackerId(this.id, this.title);

  /// The stored id (`sync_id`, `tracker_id`).
  final int id;
  final String title;

  static TrackerId? fromId(int id) {
    for (final tracker in values) {
      if (tracker.id == id) return tracker;
    }
    return null;
  }

  /// The manga trackers: everything but Movies & TV and books.
  static final List<TrackerId> mangaTrackers = [
    for (final t in values)
      if (!tvTrackers.contains(t) && !bookTrackers.contains(t) && !novelSiteTrackers.contains(t)) t,
  ];
  static const bookTrackers = [hardcover];

  /// The novel websites: novels only, never manga or media.
  static const novelSiteTrackers = [novelUpdates, novelList];
  static const tvTrackers = [trakt, simkl];

  /// The trackers that can hold a novel: AniList and MyAnimeList list novels with manga, Hardcover holds books.
  static const novelTrackers = [aniList, myAnimeList, hardcover, novelUpdates, novelList];

  /// Trackers that work in this app (Simkl and Trakt belong to the Movies & TV package).
  bool get isAvailable => !tvTrackers.contains(this);

  /// The trackers the native iPhone app offers a login for (iOS `TrackerID.isAvailable`); Settings › Tracking lists
  /// the other manga trackers under "Coming soon".
  bool get offersLogin =>
      const [aniList, myAnimeList, kitsu, mangaUpdates].contains(this) ||
      (this == comick && defaultTargetPlatform == TargetPlatform.android);

  TrackerLoginKind get loginKind => switch (this) {
        kitsu || mangaUpdates => TrackerLoginKind.password,
        hardcover => TrackerLoginKind.token,
        novelUpdates || novelList => TrackerLoginKind.web,
        komga || kavita || suwayomi => TrackerLoginKind.server,
        _ => TrackerLoginKind.oauth,
      };

  bool get usesPasswordLogin => loginKind == TrackerLoginKind.password;

  /// The host of the OAuth redirect (`mihon://<host>`), for the browser trackers.
  String? get callbackHost => switch (this) {
        myAnimeList => 'myanimelist-auth',
        aniList => 'anilist-auth',
        shikimori => 'shikimori-auth',
        bangumi => 'bangumi-auth',
        hikka => 'hikka-auth',
        mangaBaka => 'mangabaka-auth',
        comick => 'comick-auth',
        trakt => 'trakt-auth',
        _ => null,
      };

  /// Servers whose own reading progress is the tracker ("enhanced" trackers): they link themselves to a title of
  /// their own source and have no search.
  bool get isEnhanced => this == komga || this == kavita || this == suwayomi;

  /// The tracker's statuses in J2K's order, with the values Android stores (so backups restore).
  List<TrackerStatus> get statuses => switch (this) {
        myAnimeList => const [
            TrackerStatus(1, 'Reading'),
            TrackerStatus(2, 'Completed'),
            TrackerStatus(3, 'On hold'),
            TrackerStatus(4, 'Dropped'),
            TrackerStatus(6, 'Plan to read'),
            TrackerStatus(7, 'Rereading'),
          ],
        kitsu => const [
            TrackerStatus(1, 'Currently reading'),
            TrackerStatus(5, 'Want to read'),
            TrackerStatus(2, 'Completed'),
            TrackerStatus(3, 'On hold'),
            TrackerStatus(4, 'Dropped'),
          ],
        mangaUpdates => const [
            TrackerStatus(0, 'Reading list'),
            TrackerStatus(2, 'Complete list'),
            TrackerStatus(4, 'On hold list'),
            TrackerStatus(3, 'Unfinished list'),
            TrackerStatus(1, 'Wish list'),
          ],
        bangumi => const [
            TrackerStatus(3, 'Reading'),
            TrackerStatus(2, 'Completed'),
            TrackerStatus(4, 'On hold'),
            TrackerStatus(5, 'Dropped'),
            TrackerStatus(1, 'Plan to read'),
          ],
        hikka => const [
            TrackerStatus(0, 'Reading'),
            TrackerStatus(1, 'Completed'),
            TrackerStatus(2, 'On hold'),
            TrackerStatus(3, 'Dropped'),
            TrackerStatus(4, 'Plan to read'),
            TrackerStatus(5, 'Rereading'),
          ],
        comick => const [
            TrackerStatus(1, 'Reading'),
            TrackerStatus(2, 'Completed'),
            TrackerStatus(3, 'On hold'),
            TrackerStatus(4, 'Dropped'),
            TrackerStatus(5, 'Plan to read'),
          ],
        komga || kavita || suwayomi => const [
            TrackerStatus(1, 'Unread'),
            TrackerStatus(2, 'Reading'),
            TrackerStatus(3, 'Completed'),
          ],
        hardcover => const [
            TrackerStatus(1, 'Reading'),
            TrackerStatus(5, 'Plan to read'),
            TrackerStatus(2, 'Completed'),
            TrackerStatus(3, 'On hold'),
            TrackerStatus(4, 'Dropped'),
          ],
        // The shared novel statuses, in the novel sheet's order (iOS `NovelTrackingSheet.order`); NovelList stores no
        // On hold (it would come back as Plan to read), so it offers none (iOS `NovelTrackingManager.statuses`).
        novelUpdates => const [
            TrackerStatus(1, 'Reading'),
            TrackerStatus(5, 'Plan to read'),
            TrackerStatus(2, 'Completed'),
            TrackerStatus(6, 'Rereading'),
            TrackerStatus(3, 'On hold'),
            TrackerStatus(4, 'Dropped'),
          ],
        novelList => const [
            TrackerStatus(1, 'Reading'),
            TrackerStatus(5, 'Plan to read'),
            TrackerStatus(2, 'Completed'),
            TrackerStatus(6, 'Rereading'),
            TrackerStatus(4, 'Dropped'),
          ],
        mangaBaka => const [
            TrackerStatus(1, 'Reading'),
            TrackerStatus(5, 'Plan to read'),
            TrackerStatus(2, 'Completed'),
            TrackerStatus(6, 'Rereading'),
            TrackerStatus(3, 'Paused'),
            TrackerStatus(4, 'Dropped'),
            TrackerStatus(7, 'Considering'),
          ],
        _ => const [
            TrackerStatus(1, 'Reading'),
            TrackerStatus(5, 'Plan to read'),
            TrackerStatus(2, 'Completed'),
            TrackerStatus(6, 'Rereading'),
            TrackerStatus(3, 'Paused'),
            TrackerStatus(4, 'Dropped'),
          ],
      };

  String statusTitle(int value) {
    for (final s in statuses) {
      if (s.value == value) return s.title;
    }
    return statuses.first.title;
  }

  /// [statusTitle] in the app's language, for display ([statusTitle] stays English: code matches on it).
  String statusLabel(int value, L10n l10n) {
    for (final s in statuses) {
      if (s.value == value) return s.label(l10n);
    }
    return statuses.first.label(l10n);
  }

  /// J2K's `readingStatus()`, `completedStatus()`, `planningStatus()` and the paused status (-1 when there is none).
  int get readingStatus => switch (this) {
        mangaUpdates => 0,
        hikka => 0,
        bangumi => 3,
        komga || kavita || suwayomi => 2,
        _ => 1,
      };
  int get completedStatus => switch (this) {
        hikka => 1,
        komga || kavita || suwayomi => 3,
        _ => 2,
      };
  int get planningStatus => switch (this) {
        myAnimeList => 6,
        mangaUpdates => 1,
        bangumi => 1,
        hikka => 4,
        komga || kavita || suwayomi => 1,
        _ => 5,
      };
  int get pausedStatus => switch (this) {
        mangaUpdates => 4,
        bangumi => 4,
        hikka => 2,
        komga || kavita || suwayomi => -1,
        _ => 3,
      };

  /// The logo bitmap (iOS `TrackerID.logoAsset`, copied to `assets/trackers/`); null draws [logoInitials].
  String? get logoAsset => switch (this) {
        myAnimeList => 'assets/trackers/TrackerMyAnimeList.png',
        aniList => 'assets/trackers/TrackerAniList.png',
        kitsu => 'assets/trackers/TrackerKitsu.png',
        shikimori => 'assets/trackers/TrackerShikimori.png',
        bangumi => 'assets/trackers/TrackerBangumi.png',
        komga => 'assets/trackers/TrackerKomga.png',
        mangaUpdates => 'assets/trackers/TrackerMangaUpdates.png',
        kavita => 'assets/trackers/TrackerKavita.png',
        suwayomi => 'assets/trackers/TrackerSuwayomi.png',
        mangaBaka => 'assets/trackers/TrackerMangaBaka.png',
        hikka || simkl || trakt || hardcover || novelUpdates || novelList || comick => null,
      };

  /// Whether the logo fills its tile edge to edge (iOS `logoColor == .clear`: Komga, MangaUpdates, Kavita,
  /// Suwayomi); the others sit on [logoColor] inset by 12 %.
  bool get logoFillsTile => this == komga || this == mangaUpdates || this == kavita || this == suwayomi;

  /// What the logo tile shows: the service's initials.
  String get logoInitials => switch (this) {
        trakt => 'TR',
        novelUpdates => 'NU',
        novelList => 'NL',
        _ => title.substring(0, 1),
      };

  /// The tile behind the logo, J2K's `getLogoColor()`.
  Color get logoColor => switch (this) {
        myAnimeList => const Color(0xFF2E52A2),
        aniList => const Color(0xFF121923),
        kitsu => const Color(0xFF332532),
        shikimori => const Color(0xFF282828),
        bangumi => const Color(0xFFF09199),
        hikka => const Color(0xFF226CBB),
        mangaBaka => const Color(0xFF7C4DFF),
        comick => const Color(0xFF1F2937),
        trakt => const Color(0xFFED1C24),
        simkl => const Color(0xFF1C1C1E),
        hardcover => const Color(0xFF2B344A),
        novelUpdates => const Color(0xFF1B6EA8),
        novelList => const Color(0xFF6D4AFF),
        komga => const Color(0xFF3F51B5),
        mangaUpdates => const Color(0xFFE67E22),
        kavita => const Color(0xFF4AC694),
        suwayomi => const Color(0xFF2F8BCC),
      };
}

/// AniList score formats and J2K's conversions between list position and the stored 0 to 100 score
/// (`Anilist.getScoreList`, `indexToScore`, `displayScore`).
enum AniListScoreFormat {
  point100('POINT_100'),
  point10('POINT_10'),
  point10Decimal('POINT_10_DECIMAL'),
  point5('POINT_5'),
  point3('POINT_3');

  const AniListScoreFormat(this.api);
  final String api;

  /// The format's name as AniList's settings show it, in the device's language.
  String get title => switch (this) {
        point100 => currentL10n().coreScoreFormatPoint100,
        point10 => currentL10n().coreScoreFormatPoint10,
        point10Decimal => currentL10n().coreScoreFormatPoint10Decimal,
        point5 => currentL10n().coreScoreFormatPoint5,
        point3 => currentL10n().coreScoreFormatPoint3,
      };

  static AniListScoreFormat fromApi(String? api) =>
      values.firstWhere((f) => f.api == api, orElse: () => point10);

  List<String> get choices => switch (this) {
        point10 => [for (var i = 0; i <= 10; i++) '$i'],
        point100 => [for (var i = 0; i <= 100; i++) '$i'],
        point5 => [for (var i = 0; i <= 5; i++) '$i ★'],
        point3 => const ['-', '😦', '😐', '😊'],
        point10Decimal => [for (var i = 0; i <= 100; i++) (i / 10).toString()],
      };

  double scoreForIndex(int index) => switch (this) {
        point10 => index * 10.0,
        point100 || point10Decimal => index.toDouble(),
        point5 => index == 0 ? 0 : index * 20.0 - 10,
        point3 => index == 0 ? 0 : index * 25.0 + 10,
      };

  int indexForScore(double score) {
    final count = choices.length;
    var best = 0;
    var bestDistance = double.infinity;
    for (var i = 0; i < count; i++) {
      final distance = (scoreForIndex(i) - score).abs();
      if (distance < bestDistance) {
        best = i;
        bestDistance = distance;
      }
    }
    return best;
  }

  String display(double score) => switch (this) {
        point5 => score == 0 ? '0 ★' : '${((score + 10) / 20).toInt()} ★',
        point3 => score == 0 ? '0' : (score <= 35 ? '😦' : (score <= 60 ? '😐' : '😊')),
        point10 => score == 0 ? '0' : '${score ~/ 10}',
        point10Decimal => '${score / 10}',
        point100 => '${score.toInt()}',
      };
}

/// Kitsu's score list: 0, then 1 to 10 in halves (`ratingTwenty` / 2).
abstract final class KitsuScores {
  static String _format(double score) => score == score.roundToDouble() ? '${score.toInt()}' : '$score';

  static final List<String> choices = ['0', for (var i = 2; i <= 20; i++) _format(i / 2)];

  static double scoreForIndex(int index) => index > 0 ? (index + 1) / 2 : 0;

  static int indexForScore(double score) {
    if (score <= 0) return 0;
    return ((score * 2).round() - 1).clamp(1, choices.length - 1);
  }
}

/// MangaUpdates' score list: "-", then 1.0 to 9.9 in tenths, then 10.0.
abstract final class MangaUpdatesScores {
  static final List<String> choices = [
    '-',
    for (var whole = 1; whole <= 9; whole++)
      for (var tenth = 0; tenth <= 9; tenth++) '$whole.$tenth',
    '10.0',
  ];

  static double scoreForIndex(int index) => index > 0 && index < choices.length ? double.tryParse(choices[index]) ?? 0 : 0;

  static int indexForScore(double score) {
    if (score <= 0) return 0;
    return (((score - 1) * 10).round() + 1).clamp(1, choices.length - 1);
  }
}
