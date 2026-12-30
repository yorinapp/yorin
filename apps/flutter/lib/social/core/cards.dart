/// Yorin Cards: grades, themes, the card row, pulls and the album's rules (iOS `Cards/CardModels.swift`,
/// `CardAlbum.swift`, `CardSpec.swift`, `CardArtFill.swift`). Text comes from [L10n], passed in.
library;

import 'dart:math' as math;

import '../../l10n/app_localizations.dart';
import 'friends_json.dart';
import 'league_zone.dart';

/// A card's rarity, lowest first; [code] is stored, [rank] is shown.
enum CardGrade {
  common('C', 'E', '#AAB0B8'),
  uncommon('U', 'D', '#55B99D'),
  rare('R', 'C', '#538DCB'),
  epic('E', 'B', '#A968D8'),
  legendary('L', 'A', '#D6B774'),
  mythic('M', 'S', '#CDDCE7'),
  secret('S', 'SR', '#F0E8DE');

  const CardGrade(this.code, this.rank, this.rankHex);
  final String code;
  final String rank;
  final String rankHex;

  static CardGrade parse(String? code) => values.where((g) => g.code == code).firstOrNull ?? common;

  static CardGrade? fromRank(String rank) => values.where((g) => g.rank == rank.toUpperCase()).firstOrNull;

  int get tier => index;

  /// "Rank A" (the rank letters are fixed).
  String label(L10n l10n) => l10n.socialCardRank(rank);

  /// Pulls of this grade or better show in the Arena feed.
  bool get isFeedWorthy => index >= rare.index;

  /// Confetti on the reveal.
  bool get celebrates => index >= legendary.index;
}

enum CardTheme {
  action('action'),
  romance('romance'),
  fantasy('fantasy'),
  horror('horror'),
  comedy('comedy'),
  scifi('scifi'),
  sports('sports'),
  sliceOfLife('slice_of_life'),
  drama('drama'),
  mystery('mystery'),
  martialArts('martial_arts'),
  isekai('isekai'),
  neutral('neutral');

  const CardTheme(this.code);
  final String code;

  String label(L10n l10n) => switch (this) {
        action => l10n.socialCardThemeAction,
        romance => l10n.socialCardThemeRomance,
        fantasy => l10n.socialCardThemeFantasy,
        horror => l10n.socialCardThemeHorror,
        comedy => l10n.socialCardThemeComedy,
        scifi => l10n.socialCardThemeScifi,
        sports => l10n.socialCardThemeSports,
        sliceOfLife => l10n.socialCardThemeSliceOfLife,
        drama => l10n.socialCardThemeDrama,
        mystery => l10n.socialCardThemeMystery,
        martialArts => l10n.socialCardThemeMartialArts,
        isekai => l10n.socialCardThemeIsekai,
        neutral => l10n.socialCardThemeNeutral,
      };

  static CardTheme parse(String? code) => values.where((t) => t.code == code).firstOrNull ?? neutral;
}

/// POWER · AURA · DRAMA, 0–99 each.
class CardStats {
  const CardStats({this.power = 0, this.aura = 0, this.drama = 0});
  final int power;
  final int aura;
  final int drama;
  int get total => power + aura + drama;

  static CardStats fromJson(Object? value) {
    final json = J.object(value) ?? const {};
    return CardStats(
      power: J.integer(json['power']) ?? 0,
      aura: J.integer(json['aura']) ?? 0,
      drama: J.integer(json['drama']) ?? 0,
    );
  }
}

/// The grey bars in the uploaded art (a crop zoomed out past aspect-fill), as fractions of each side.
class CardArtFill {
  const CardArtFill({this.left = 0, this.top = 0, this.right = 0, this.bottom = 0});

  final double left;
  final double top;
  final double right;
  final double bottom;

  static const none = CardArtFill();

  bool get isEmpty => left <= 0 && top <= 0 && right <= 0 && bottom <= 0;

  /// A side's fraction as sent: 0…0.5, below 0.005 → 0, else rounded to 3 decimals.
  static double normalized(double value) {
    if (!value.isFinite || value < 0.005) return 0;
    return (math.min(value, 0.5) * 1000).round() / 1000;
  }

  /// The bars around an image drawn at ([x], [y], [w], [h]) in an output [outW] × [outH].
  static CardArtFill of({required double x, required double y, required double w, required double h, required double outW, required double outH}) {
    if (outW <= 0 || outH <= 0) return none;
    return CardArtFill(
      left: normalized(x / outW),
      top: normalized(y / outH),
      right: normalized((outW - x - w) / outW),
      bottom: normalized((outH - y - h) / outH),
    );
  }

  /// The panel inside an art image of [width] × [height] pixels: left, top, right, bottom in pixels.
  ({int left, int top, int right, int bottom}) innerRect(int width, int height) {
    final whole = (left: 0, top: 0, right: width, bottom: height);
    if (isEmpty || left + right >= 1 || top + bottom >= 1) return whole;
    int inset(double f) => f > 0 ? 1 : 0;
    final minX = (left * width).ceil() + inset(left);
    final minY = (top * height).ceil() + inset(top);
    final maxX = (width - right * width).floor() - inset(right);
    final maxY = (height - bottom * height).floor() - inset(bottom);
    if (maxX <= minX || maxY <= minY) return whole;
    return (left: minX, top: minY, right: maxX, bottom: maxY);
  }

  static CardArtFill fromJson(Object? value) {
    final json = J.object(value);
    if (json == null) return none;
    return CardArtFill(
      left: J.number(json['left']) ?? 0,
      top: J.number(json['top']) ?? 0,
      right: J.number(json['right']) ?? 0,
      bottom: J.number(json['bottom']) ?? 0,
    );
  }

  Json toJson() => {'left': left, 'top': top, 'right': right, 'bottom': bottom};
}

/// The judge's scores plus rank progress; every field optional so older cards still open.
class CardScores {
  const CardScores({
    this.composition,
    this.emotion,
    this.action,
    this.iconic,
    this.story,
    this.artQuality,
    this.quality,
    this.rankScore,
    this.nextRankScore,
    this.pointsToNextRank,
    this.rankProgress,
    this.nextGrade,
    this.rankHeldBy,
    this.luck,
    this.artFill = CardArtFill.none,
  });

  final double? composition;
  final double? emotion;
  final double? action;
  final double? iconic;
  final double? story;
  final double? artQuality;
  final double? quality;
  final double? rankScore;
  final double? nextRankScore;
  final double? pointsToNextRank;
  final double? rankProgress;
  final String? nextGrade;
  final String? rankHeldBy;
  final String? luck;
  final CardArtFill artFill;

  static CardScores? fromJson(Object? value) {
    final json = J.object(value);
    if (json == null) return null;
    return CardScores(
      composition: J.number(json['composition']),
      emotion: J.number(json['emotion']),
      action: J.number(json['action']),
      iconic: J.number(json['iconic']),
      story: J.number(json['story']),
      artQuality: J.number(json['art_quality']),
      quality: J.number(json['quality']),
      rankScore: J.number(json['rank_score']),
      nextRankScore: J.number(json['next_rank_score']),
      pointsToNextRank: J.number(json['points_to_next_rank']),
      rankProgress: J.number(json['rank_progress']),
      nextGrade: J.string(json['next_grade']),
      rankHeldBy: J.string(json['rank_held_by']),
      luck: J.string(json['luck']),
      artFill: CardArtFill.fromJson(json['art_fill']),
    );
  }

  /// The judge's five criteria with names, for the detail view.
  List<(String, double)> criteria(L10n l10n) => [
        if (composition != null) (l10n.socialCardCriterionComposition, composition!),
        if (emotion != null) (l10n.socialCardCriterionEmotion, emotion!),
        if (action != null) (l10n.socialCardCriterionAction, action!),
        if (iconic != null) (l10n.socialCardCriterionIconic, iconic!),
        if (story != null) (l10n.socialCardCriterionStory, story!),
        if (artQuality != null) (l10n.socialCardCriterionArtQuality, artQuality!),
      ];
}

enum CardFrameStatus {
  none,
  pending,
  ready,
  failed;

  static CardFrameStatus parse(String? raw) => values.where((s) => s.name == raw).firstOrNull ?? none;

  bool get isWaiting => this == pending;
}

enum CardFrameStyle {
  border,
  edit;

  static CardFrameStyle parse(String? raw) => values.where((s) => s.name == raw).firstOrNull ?? border;
}

abstract final class CardBucket {
  static const art = 'card-art';
  static const frames = 'card-frames';
  static const renders = 'card-renders';
}

/// One row of `cards`.
class YorinCard {
  const YorinCard({
    required this.id,
    required this.owner,
    required this.serial,
    required this.grade,
    required this.theme,
    this.effects = const [],
    required this.cardName,
    this.flavor = '',
    this.stats = const CardStats(),
    this.accentHex,
    this.scores,
    this.seriesKey,
    required this.seriesTitle,
    this.sourceName,
    this.chapterName,
    this.chapterNumber,
    this.genres = const [],
    required this.artPath,
    required this.createdAt,
    this.season = 1,
    this.favorite = false,
    this.frameStatus = CardFrameStatus.none,
    this.framePath,
    this.frameStyle = CardFrameStyle.border,
    this.frameAnimPath,
    this.renderPath,
  });

  final String id;
  final String owner;
  final int serial;
  final CardGrade grade;
  final CardTheme theme;
  final List<String> effects;
  final String cardName;
  final String flavor;
  final CardStats stats;
  final String? accentHex;
  final CardScores? scores;
  final String? seriesKey;
  final String seriesTitle;
  final String? sourceName;
  final String? chapterName;
  final double? chapterNumber;
  final List<String> genres;
  final String artPath;
  final DateTime createdAt;
  final int season;
  final bool favorite;
  final CardFrameStatus frameStatus;
  final String? framePath;
  final CardFrameStyle frameStyle;
  final String? frameAnimPath;
  final String? renderPath;

  static YorinCard? fromJson(Json json) {
    final id = J.string(json['id']);
    final owner = J.string(json['owner']);
    final created = J.date(json['created_at']);
    final art = J.string(json['art_path']);
    if (id == null || owner == null || created == null || art == null) return null;
    return YorinCard(
      id: id,
      owner: owner,
      serial: J.integer(json['serial']) ?? 0,
      grade: CardGrade.parse(J.string(json['grade'])),
      theme: CardTheme.parse(J.string(json['theme'])),
      effects: J.strings(json['effects']),
      cardName: J.string(json['card_name']) ?? '',
      flavor: J.string(json['flavor']) ?? '',
      stats: CardStats.fromJson(json['stats']),
      accentHex: J.string(json['accent_hex']),
      scores: CardScores.fromJson(json['scores']),
      seriesKey: J.string(json['series_key']),
      seriesTitle: J.string(json['series_title']) ?? '',
      sourceName: J.string(json['source_name']),
      chapterName: J.string(json['chapter_name']),
      chapterNumber: J.number(json['chapter_number']),
      genres: J.strings(json['genres']),
      artPath: art,
      createdAt: created,
      season: J.integer(json['season']) ?? 1,
      favorite: J.boolean(json['favorite']) ?? false,
      frameStatus: CardFrameStatus.parse(J.string(json['frame_status'])),
      framePath: J.string(json['frame_path']),
      frameStyle: CardFrameStyle.parse(J.string(json['frame_style'])),
      frameAnimPath: J.string(json['frame_anim']),
      renderPath: J.string(json['render_path']),
    );
  }

  YorinCard withFavorite(bool value) => YorinCard(
        id: id,
        owner: owner,
        serial: serial,
        grade: grade,
        theme: theme,
        effects: effects,
        cardName: cardName,
        flavor: flavor,
        stats: stats,
        accentHex: accentHex,
        scores: scores,
        seriesKey: seriesKey,
        seriesTitle: seriesTitle,
        sourceName: sourceName,
        chapterName: chapterName,
        chapterNumber: chapterNumber,
        genres: genres,
        artPath: artPath,
        createdAt: createdAt,
        season: season,
        favorite: value,
        frameStatus: frameStatus,
        framePath: framePath,
        frameStyle: frameStyle,
        frameAnimPath: frameAnimPath,
        renderPath: renderPath,
      );

  /// The custom frame to draw instead of the pack's.
  String? get customFramePath => frameStatus == CardFrameStatus.ready ? framePath : null;

  /// The animated card edit's GIF in `card-frames`, when the card is a ready edit.
  String? get frameAnimationPath {
    if (frameStyle != CardFrameStyle.edit || frameStatus != CardFrameStatus.ready) return null;
    final gif = (framePath?.toLowerCase().endsWith('.gif') ?? false) ? framePath : null;
    final path = (frameAnimPath?.isNotEmpty ?? false) ? frameAnimPath : gif;
    if (path == null) return null;
    const prefix = '${CardBucket.frames}/';
    return path.startsWith(prefix) ? path.substring(prefix.length) : path;
  }

  /// What still renders draw as the frame.
  String? get frameImagePath => customFramePath ?? frameAnimationPath;

  /// The ready frame image is the whole card (an AI card edit).
  bool get isCardEdit => frameStyle == CardFrameStyle.edit && frameImagePath != null;

  /// "No. 0042".
  String serialText(L10n l10n) => CardSpec.cardNumber(l10n, serial);

  /// "S1·2026".
  String seasonText(L10n l10n, LeagueZone zone) => l10n.socialCardSeason(season, '${zone.date(createdAt).year}');

  /// "Ch. 41", else the chapter's name.
  String chapterText(L10n l10n) {
    final number = chapterNumber;
    if (number != null && number >= 0) return l10n.socialChapterShort(formatNumber(number));
    return chapterName ?? '';
  }

  /// "Series title · Ch. 41".
  String seriesLine(L10n l10n) {
    final chapter = chapterText(l10n);
    return chapter.isEmpty ? seriesTitle : '$seriesTitle · $chapter';
  }
}

abstract final class CardSpec {
  /// "No. 0003": padded to at least four digits, never cut.
  static String cardNumber(L10n l10n, int serial) => l10n.socialCardNumber(paddedSerial(serial));

  static String paddedSerial(int serial) {
    final digits = serial.abs().toString().padLeft(4, '0');
    return serial < 0 ? '-$digits' : digits;
  }
}

/// What the reader knows about the series when a card is made.
class CardSeriesContext {
  const CardSeriesContext({
    required this.seriesTitle,
    required this.sourceName,
    required this.chapterName,
    this.chapterNumber,
    this.genres = const [],
    required this.seriesKey,
  });

  final String seriesTitle;
  final String sourceName;
  final String chapterName;
  final double? chapterNumber;
  final List<String> genres;
  final String seriesKey;

  /// The body of `POST /functions/v1/pull-card`.
  Json pullBody({required String artPath, String? cardName, CardArtFill? artFill}) {
    final name = CardRules.normalizedName(cardName);
    return {
      'art_path': artPath,
      'series_title': seriesTitle,
      'source_name': sourceName,
      'chapter_name': chapterName,
      'chapter_number': chapterNumber,
      'genres': genres,
      'series_key': seriesKey,
      'card_name': ?name,
      if (artFill != null && !artFill.isEmpty) 'art_fill': artFill.toJson(),
    };
  }
}

sealed class CardPullResult {
  const CardPullResult();
}

class CardPulled extends CardPullResult {
  const CardPulled(this.card, {required this.pullsToday, required this.startFrame});
  final YorinCard card;
  final int pullsToday;

  /// The app has to call frame-card once.
  final bool startFrame;
}

class CardInvalid extends CardPullResult {
  const CardInvalid(this.reason, {required this.pullsToday});
  final String reason;
  final int pullsToday;
}

class CardPullError implements Exception {
  const CardPullError(this.message);
  final String message;

  static CardPullError dailyLimit(L10n l10n, int used, int limit) => CardPullError(l10n.socialCardDailyLimit(used, limit));

  @override
  String toString() => message;
}

abstract final class CardRules {
  static const dailyLimit = 10;

  /// The upload's largest size: the art window's.
  static const artWidth = 1428;
  static const artHeight = 2028;
  static const jpegQuality = 85;
  static const nameLimit = 28;
  static const flavorLimit = 110;

  /// A typed card name: trimmed and cut to [nameLimit]; null when nothing is left.
  static String? normalizedName(String? name) {
    final trimmed = (name ?? '').trim();
    if (trimmed.isEmpty) return null;
    return String.fromCharCodes(trimmed.runes.take(nameLimit)).trim();
  }

  /// What the name field keeps while typing: one line, at most [nameLimit] characters.
  static String limitedNameInput(String text) =>
      String.fromCharCodes(text.replaceAll('\n', ' ').runes.take(nameLimit));
}

/// The album's filters; empty sets mean "all".
class CardAlbumFilter {
  const CardAlbumFilter({this.grades = const {}, this.themes = const {}, this.series, this.owner});

  final Set<CardGrade> grades;
  final Set<CardTheme> themes;
  final String? series;
  final String? owner;

  bool get isActive => grades.isNotEmpty || themes.isNotEmpty || series != null || owner != null;

  bool matches(YorinCard card) =>
      (grades.isEmpty || grades.contains(card.grade)) &&
      (themes.isEmpty || themes.contains(card.theme)) &&
      (series == null || CardAlbum.seriesId(card) == series) &&
      (owner == null || card.owner == owner);
}

enum CardAlbumSort {
  newest,
  oldest,
  grade,
  series,
  owner;

  String title(L10n l10n) => switch (this) {
        newest => l10n.socialCardSortNewest,
        oldest => l10n.socialCardSortOldest,
        grade => l10n.socialCardSortRank,
        series => l10n.socialCardSortSeries,
        owner => l10n.socialCardSortOwner,
      };
}

enum CardCollectionScope {
  mine,
  everyone;

  String title(L10n l10n) => switch (this) {
        mine => l10n.socialCardScopeMine,
        everyone => l10n.socialCardScopeEveryone,
      };

  String heading(L10n l10n) => switch (this) {
        mine => l10n.socialCardScopeMineHeading,
        everyone => l10n.socialCardScopeEveryoneHeading,
      };

  List<YorinCard> cards(List<YorinCard> album, String? me) =>
      this == mine ? album.where((c) => c.owner == me).toList() : album;
}

class CardAlbumSection {
  const CardAlbumSection({required this.season, required this.year, required this.cards});
  final int season;

  /// The year of the section's newest pull, in the Arena's time zone.
  final int year;
  final List<YorinCard> cards;

  /// "Season 1 · 2026".
  String title(L10n l10n) => l10n.socialCardSection(season, '$year');
}

abstract final class CardAlbum {
  static List<YorinCard> apply(List<YorinCard> cards, CardAlbumFilter filter, CardAlbumSort sort,
      {String Function(String owner)? ownerName}) {
    final list = cards.where(filter.matches).toList()
      ..sort((lhs, rhs) {
        switch (sort) {
          case CardAlbumSort.oldest:
            return lhs.serial.compareTo(rhs.serial);
          case CardAlbumSort.grade:
            if (lhs.grade != rhs.grade) return rhs.grade.index.compareTo(lhs.grade.index);
          case CardAlbumSort.series:
            final order = compareNames(lhs.seriesTitle, rhs.seriesTitle);
            if (order != 0) return order;
          case CardAlbumSort.owner:
            final order = compareNames(ownerName?.call(lhs.owner) ?? lhs.owner, ownerName?.call(rhs.owner) ?? rhs.owner);
            if (order != 0) return order;
          case CardAlbumSort.newest:
            break;
        }
        return rhs.serial.compareTo(lhs.serial);
      });
    return list;
  }

  /// Season sections, newest season first (oldest first for the Oldest sort).
  static List<CardAlbumSection> sections(List<YorinCard> sorted, LeagueZone zone, {bool oldestFirst = false}) {
    final seasons = <int, List<YorinCard>>{};
    for (final c in sorted) {
      (seasons[c.season] ??= []).add(c);
    }
    final keys = seasons.keys.toList()..sort((a, b) => oldestFirst ? a.compareTo(b) : b.compareTo(a));
    return [
      for (final season in keys)
        () {
          final cards = seasons[season]!;
          final newest = cards.map((c) => c.createdAt).reduce((a, b) => a.isAfter(b) ? a : b);
          return CardAlbumSection(season: season, year: zone.date(newest).year, cards: cards);
        }(),
    ];
  }

  static List<CardAlbumSection> collection(List<YorinCard> cards, CardAlbumFilter filter, CardAlbumSort sort, LeagueZone zone,
          {String Function(String)? ownerName}) =>
      sections(apply(cards, filter, sort, ownerName: ownerName), zone, oldestFirst: sort == CardAlbumSort.oldest);

  static String seriesId(YorinCard card) => card.seriesKey ?? card.seriesTitle;

  static List<(String id, String title)> series(List<YorinCard> cards) {
    final seen = <String, String>{};
    for (final c in cards) {
      seen.putIfAbsent(seriesId(c), () => c.seriesTitle);
    }
    return [for (final e in seen.entries) (e.key, e.value)]..sort((a, b) => compareNames(a.$2, b.$2));
  }

  static List<(CardGrade, int)> counts(List<YorinCard> cards) =>
      [for (final g in CardGrade.values) (g, cards.where((c) => c.grade == g).length)];

  /// The showcase: the rarest grade, a favourite before others, then the oldest pull.
  static YorinCard? rarest(List<YorinCard> cards) {
    if (cards.isEmpty) return null;
    final list = [...cards]..sort((a, b) {
        if (a.grade != b.grade) return b.grade.index.compareTo(a.grade.index);
        if (a.favorite != b.favorite) return a.favorite ? -1 : 1;
        return a.serial.compareTo(b.serial);
      });
    return list.first;
  }

  /// The Arena day of [date], as `card_pulls.day` stores it.
  static String day(DateTime date, LeagueZone zone) => zone.date(date).key;

  static String feedText(L10n l10n, String name, YorinCard card) => l10n.socialCardFeed(name, card.grade.label(l10n), card.cardName);
}
