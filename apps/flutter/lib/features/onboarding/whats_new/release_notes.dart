/// One release's highlights for the "What's new" sheet (iOS `ReleaseNotes`). A new entry at the top of [all] shows
/// the sheet once, told apart by its [id], which is never reused or changed once shipped (it is what "seen" is
/// stored against). Every release needs its own entry with its `version` on top.
library;

import 'package:cupertino_ui/cupertino_ui.dart';

import '../../../l10n/l10n.dart';
import '../../../design/date_names.dart';

part 'release_notes_recent.dart';

class ReleaseHighlight {
  const ReleaseHighlight({
    required this.icon,
    required this.color,
    required this.title,
    required this.detail,
    this.symbol,
    this.iphoneOnly = false,
  });

  final IconData icon;

  /// The SF Symbol name when CupertinoIcons lacks it and the sheet draws it instead of [icon] (`server.rack`).
  final String? symbol;
  final Color color;
  final String title;
  final String detail;

  /// Left out on Android.
  final bool iphoneOnly;
}

/// A setting a release offers to turn on or off from the sheet; bound to the same storage as its Settings row.
enum FeatureSwitchKind {
  seriesScoreAndNotes(CupertinoIcons.star_fill, CupertinoColors.systemYellow),
  moreLikeThis(CupertinoIcons.square_stack_3d_up_fill, CupertinoColors.systemPurple),
  dailyGoal(CupertinoIcons.scope, CupertinoColors.systemGreen),
  readerNote(CupertinoIcons.chat_bubble_text_fill, CupertinoColors.systemBlue),
  englishTitles(CupertinoIcons.textformat, CupertinoColors.systemIndigo),
  media(CupertinoIcons.play_rectangle_fill, CupertinoColors.systemPink),
  novels(CupertinoIcons.book_circle_fill, Color(0xFFFFC27A));

  const FeatureSwitchKind(this.icon, this.color);

  /// The switch's label, as its Settings row names it.
  String title(L10n l10n) => switch (this) {
        seriesScoreAndNotes => l10n.coreSwitchSeriesScoreAndNotes,
        moreLikeThis => l10n.coreSwitchMoreLikeThis,
        dailyGoal => l10n.coreSwitchDailyGoal,
        readerNote => l10n.coreSwitchReaderNote,
        englishTitles => l10n.coreSwitchEnglishTitles,
        media => l10n.coreSwitchMedia,
        novels => l10n.coreSwitchNovels,
      };
  final IconData icon;
  final Color color;
}

/// A multi-page animated sheet instead of the list, for a big feature.
enum ReleaseShowcase { media, brand, accounts }

class ReleaseNotes {
  const ReleaseNotes({
    required this.id,
    this.version,
    required this.title,
    required this.year,
    required this.month,
    required this.highlights,
    this.switches = const [],
    this.showcase,
    this.androidTitle,
  });

  final String id;

  /// The version this entry ships with.
  final String? version;
  final String title;
  final int year;
  final int month;
  final List<ReleaseHighlight> highlights;
  final List<FeatureSwitchKind> switches;
  final ReleaseShowcase? showcase;

  /// The title on Android when [title] is about an iPhone-only highlight.
  final String? androidTitle;

  /// These notes as Android shows them: without what only the iPhone has.
  ReleaseNotes get forAndroid => ReleaseNotes(
    id: id,
    version: version,
    title: androidTitle ?? title,
    year: year,
    month: month,
    highlights: [for (final h in highlights) if (!h.iphoneOnly) h],
    switches: switches,
    showcase: showcase,
  );

  /// "December 2026", in the device's language.
  String get dateText => monthYear(currentL10n(), DateTime(year, month));

  /// Newest first.
  static const List<ReleaseNotes> all = [
    _newYorinNightly,
    _fixes0233,
    _ipad0232,
    _fixes0231,
    _translation2026,
    _lazyExtensions2026,
    _fasterInstalls2026,
    _engineStable2026,
    _cloudStreamInstalls2026,
    _sourceKinds2026,
    _discordNovels2026,
    _iphoneExtensions,
    _yorinServer,
    _removeServers,
    _browseSources,
    _chapterSelection,
    _titlePages,
    _readerChapters,
    _sourceSheet,
    _booksRename,
    _novels2026,
    _manageSources2026,
    _libraryLayouts2026,
    _torrents2026,
    _beta2026,
    _finalIDs2026,
    _accounts2026,
    _browseModern2026,
    _subDub2026,
    _mpv2026,
    _offline2026,
    _moviesTV2026,
    _discover2026,
    _yorin2026,
    _tracking2026,
    _media2026,
    _englishTitles2026,
    _lateNovember2026,
    _november2026,
  ];

  static ReleaseNotes get latest => all.first;

  /// 0.22.24: extensions and CloudStream on this iPhone, the redesigned book reader, page order in downloads.
  static const _iphoneExtensions = ReleaseNotes(
    id: '2026-12-iphone-extensions',
    version: '0.22.24',
    title: 'Extensions on this iPhone',
    androidTitle: 'A redesigned book reader',
    year: 2026,
    month: 12,
    highlights: [
      ReleaseHighlight(
        icon: CupertinoIcons.device_phone_portrait,
        symbol: 'iphone',
        color: CupertinoColors.systemIndigo,
        iphoneOnly: true,
        title: 'Extensions on this iPhone (beta)',
        detail:
            'Mihon manga extensions now run on the iPhone itself, without a server. Turn on Run extensions on this '
            'iPhone in Settings › Sources › Manga, then add a Mihon repository there. Some extensions may not work yet.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.checkmark_shield_fill,
        symbol: 'checkmark.shield.fill',
        color: CupertinoColors.systemGreen,
        iphoneOnly: true,
        title: 'Checked before it runs',
        detail:
            "The app downloads the extension runtime once, about 42 MB, and checks it against Yorin's signature before "
            'using it.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.play_rectangle_fill,
        symbol: 'play.rectangle.on.rectangle.fill',
        color: CupertinoColors.systemOrange,
        iphoneOnly: true,
        title: 'CloudStream on this iPhone (beta)',
        detail:
            'Add a CloudStream repository in Browse and install its extensions right there. They run on this iPhone, '
            'no computer needed.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.book_fill,
        symbol: 'book.fill',
        color: CupertinoColors.systemPink,
        title: 'A redesigned book reader',
        detail:
            'The book reader now works like the manga reader, with Continuous mode, auto-scroll, text selection with '
            'Highlight, and a read-aloud panel with a sleep timer.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.arrow_down_circle_fill,
        symbol: 'arrow.down.circle.fill',
        color: CupertinoColors.systemBlue,
        title: 'Downloads keep the page order',
        detail:
            'With some sources, downloaded chapters had their pages mixed up. Download those chapters again to fix '
            'them.',
      ),
    ],
  );

  /// 0.22.23: Yorin Server, Stremio import, Contributors.
  static const _yorinServer = ReleaseNotes(
    id: '2026-12-yorin-server',
    version: '0.22.23',
    title: 'Yorin Server and Stremio',
    year: 2026,
    month: 12,
    highlights: [
      ReleaseHighlight(
        icon: CupertinoIcons.square_stack_3d_up_fill,
        symbol: 'server.rack',
        color: CupertinoColors.systemBlue,
        title: 'Connect to a Yorin Server',
        detail:
            'Use Mihon, Aniyomi and CloudStream extensions through a server someone runs. Repository links you paste '
            'are offered to it.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.square_arrow_down,
        symbol: 'square.and.arrow.down',
        color: CupertinoColors.systemPurple,
        title: 'Import from Stremio',
        detail: 'Bring your library, progress and add-ons over with a link code. You see what will be added first.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.square_grid_2x2_fill,
        symbol: 'square.grid.2x2.fill',
        color: CupertinoColors.systemOrange,
        title: 'Your library, your way',
        detail:
            'Anime and Movies & TV get the Display options Manga has: grids, list, items per row and badges. Start in '
            'full screen in Settings › Watching opens episodes sideways.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.person_2_fill,
        symbol: 'person.2.fill',
        color: CupertinoColors.systemPink,
        title: 'Contributors',
        detail:
            'Settings › About thanks the people who wrote code for Yorin or gave it an idea, including Least Magician '
            'for the Discord idea.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.wrench_fill,
        symbol: 'wrench.and.screwdriver.fill',
        color: CupertinoColors.systemGreen,
        title: 'Fixes',
        detail:
            'View all on lists such as Discover opens titles the way Search does, and the long-press menu on a reader '
            'page is readable in every theme.',
      ),
    ],
  );

  static const _removeServers = ReleaseNotes(
    id: '2026-12-remove-servers',
    version: '0.22.20',
    title: 'Remove a server',
    year: 2026,
    month: 12,
    highlights: [
      ReleaseHighlight(
        icon: CupertinoIcons.square_stack_3d_up_fill,
        symbol: 'server.rack',
        color: CupertinoColors.systemBlue,
        title: 'Remove a server',
        detail:
            'Long-press a server in Settings › Sources, or use Remove server on its page. It asks first, and your '
            'library titles stay.',
      ),
    ],
  );

  static const _browseSources = ReleaseNotes(
    id: '2026-12-browse-sources',
    version: '0.22.19',
    title: 'Your sources, in one place',
    year: 2026,
    month: 12,
    highlights: [
      ReleaseHighlight(
        icon: CupertinoIcons.square_stack_3d_up,
        color: CupertinoColors.systemBlue,
        title: 'Browse is your source list',
        detail:
            'Each mode shows its own sources, with Get more from each repository and a floating Add button. '
            'Settings › Sources keeps everything in one place, with a page per repository.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.square_arrow_down,
        color: CupertinoColors.systemOrange,
        title: 'Restore a Paperback backup',
        detail:
            'Open a .pas4 backup in Settings › Backup to bring over your library, categories, chapters and '
            'progress, then move titles to your sources.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.slider_horizontal_3,
        color: CupertinoColors.systemPurple,
        title: 'One switch per mode',
        detail: 'Settings › Modes turns Manga, Anime, Movies & TV and Books on or off.',
      ),
    ],
  );

  static const _chapterSelection = ReleaseNotes(
    id: '2026-12-chapter-selection',
    version: '0.22.18',
    title: 'Clearer chapter selection',
    year: 2026,
    month: 12,
    highlights: [
      ReleaseHighlight(
        icon: CupertinoIcons.checkmark_square,
        color: CupertinoColors.systemBlue,
        title: 'Clearer chapter selection',
        detail:
            'Read, Unread, Bookmark and Download on selected chapters now respond with a tap and close the '
            'selection, so you see the change on the list right away.',
      ),
    ],
  );

  static const _titlePages = ReleaseNotes(
    id: '2026-12-title-pages',
    version: '0.22.17',
    title: 'Your title pages',
    year: 2026,
    month: 12,
    highlights: [
      ReleaseHighlight(
        icon: CupertinoIcons.slider_horizontal_3,
        color: CupertinoColors.systemPurple,
        title: 'Your title pages',
        detail:
            "Pick the button bar's style (Connected, Tiles or Compact), its buttons and their order, "
            'theme-coloured or white icons, Share next to ⋯, and what the ⋯ menu shows. Open ⋯ › '
            'Customize page, or Settings › Appearance › Title pages.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.textformat_abc,
        color: CupertinoColors.systemBlue,
        title: 'Show other title',
        detail: 'The original or English title shows under the name, when there is one.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.text_alignleft,
        color: CupertinoColors.systemOrange,
        title: 'Three lines of description',
        detail: "A manga's description shows three full lines before More.",
      ),
    ],
  );

  static const _readerChapters = ReleaseNotes(
    id: '2026-12-reader-chapters',
    version: '0.22.16',
    title: 'Faster chapter switching',
    year: 2026,
    month: 12,
    highlights: [
      ReleaseHighlight(
        icon: CupertinoIcons.forward_end_fill,
        color: CupertinoColors.systemBlue,
        title: 'Faster chapter switching',
        detail:
            'Next and Previous chapter respond at once, in the regular and the minimal reader. A chapter loaded '
            'ahead opens instantly, and tapping twice moves two chapters.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.book_fill,
        color: CupertinoColors.systemOrange,
        title: "Today's reading",
        detail:
            'A card at the top of Recents shows the chapters and time you read today, with your goal and streak. '
            "Turn it off in Recents' display options.",
      ),
    ],
  );

  static const _sourceSheet = ReleaseNotes(
    id: '2026-12-source-sheet',
    version: '0.22.15',
    title: 'A tidier source sheet',
    year: 2026,
    month: 12,
    highlights: [
      ReleaseHighlight(
        icon: CupertinoIcons.slider_horizontal_3,
        color: CupertinoColors.systemBlue,
        title: 'A tidier source sheet',
        detail:
            "A source's settings show as clean rows you can change right there, All settings appears only when "
            'there is more to see, and the status card no longer leaves an empty line.',
      ),
    ],
  );

  static const _booksRename = ReleaseNotes(
    id: '2026-12-books-rename',
    version: '0.22.14',
    title: 'Novels is now Books',
    year: 2026,
    month: 12,
    highlights: [
      ReleaseHighlight(
        icon: CupertinoIcons.collections_solid,
        color: CupertinoColors.systemOrange,
        title: 'Novels is now Books',
        detail:
            'The section for web novels, light novels and books is called Books, with Book sources and Search '
            'books. Your library, settings and backups stay as they are.',
      ),
    ],
  );

  // The older releases (ports of the same entries in iOS `ReleaseNotes.swift`).

  static const _mpv2026 = ReleaseNotes(
    id: '2026-12-mpv',
    title: 'MKV and styled subtitles',
    year: 2026,
    month: 12,
    highlights: [
      ReleaseHighlight(
        icon: CupertinoIcons.film_fill,
        symbol: 'film.stack.fill',
        color: CupertinoColors.systemPurple,
        title: 'MKV and WebM play in Yorin',
        detail: 'Streams AVPlayer can\'t open now play with mpv, in the same player with the same gestures, skips and progress.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.captions_bubble_fill,
        symbol: 'captions.bubble.fill',
        color: CupertinoColors.systemPink,
        title: 'Subtitles as the fansubs made them',
        detail: 'ASS and SSA subtitles keep their fonts, colours and positions, and every embedded audio and subtitle track can be picked.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.gear_alt_fill,
        symbol: 'gearshape.2.fill',
        color: CupertinoColors.systemGrey,
        title: 'Pick the engine',
        detail: 'Settings › Watching › Player engine: Automatic, Always AVPlayer or Always mpv.',
      ),
    ],
  );

  static const _offline2026 = ReleaseNotes(
    id: '2026-11-offline',
    title: 'Watch offline',
    year: 2026,
    month: 11,
    highlights: [
      ReleaseHighlight(
        icon: CupertinoIcons.arrow_down_circle_fill,
        symbol: 'arrow.down.circle.fill',
        color: CupertinoColors.systemBlue,
        title: 'Downloads',
        detail: 'Download episodes and movies with their subtitles, then play them with no connection. Downloads wait for Wi-Fi by default.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.arrow_2_circlepath,
        symbol: 'arrow.triangle.2.circlepath',
        color: CupertinoColors.systemOrange,
        title: 'Fewer dead streams',
        detail: 'When a stream fails or stalls, Yorin quietly moves to the next one and keeps your place.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.archivebox_fill,
        symbol: 'internaldrive.fill',
        color: CupertinoColors.systemGreen,
        title: 'Storage under control',
        detail: 'Delete after watching, see what each title uses, and cap the caches in Settings.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.cloud_fill,
        symbol: 'icloud.fill',
        color: CupertinoColors.systemIndigo,
        title: 'Watching syncs too',
        detail: 'Anime, TV and movies now sync through your sync folder, so you can continue on another device where you left off.',
      ),
    ],
  );

  static const _moviesTV2026 = ReleaseNotes(
    id: '2026-11-movies-tv',
    title: 'Movies & TV',
    year: 2026,
    month: 11,
    highlights: [
      ReleaseHighlight(
        icon: CupertinoIcons.film_fill,
        symbol: 'film.stack.fill',
        color: CupertinoColors.systemPurple,
        title: 'Movies & TV',
        detail: 'A third mode next to Manga and Anime: popular, top rated and new titles, Trakt picks for you, seasons and episodes, all in your library.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.cube_box_fill,
        symbol: 'puzzlepiece.extension.fill',
        color: CupertinoColors.systemIndigo,
        title: 'Stremio add-ons',
        detail: 'Add any add-on by link, then reorder or configure it. Play asks every add-on: pick the add-on, then the quality. OpenSubtitles comes built in.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.rectangle_stack_fill,
        symbol: 'rectangle.stack.fill',
        color: CupertinoColors.systemPink,
        title: 'Show pages, redone',
        detail: 'Anime, TV and movie pages share the manga header, each with its own colour. Movies get More like this, and play without an episode list.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.checkmark_seal_fill,
        symbol: 'checkmark.seal.fill',
        color: CupertinoColors.systemGreen,
        title: 'The right trackers',
        detail: 'Anime tracks with AniList, MyAnimeList and Kitsu; movies and TV with Trakt and Simkl, in a sheet as simple as the manga one.',
      ),
    ],
  );

  static const _discover2026 = ReleaseNotes(
    id: '2026-11-discover',
    title: 'Discover and a new show page',
    year: 2026,
    month: 11,
    highlights: [
      ReleaseHighlight(
        icon: CupertinoIcons.compass_fill,
        symbol: 'safari.fill',
        color: CupertinoColors.systemIndigo,
        title: 'Discover',
        detail: 'Browse › Discover: trending, this season, airing today, genres and more. Tap any title and Yorin finds it on your sources.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.play_rectangle_fill,
        symbol: 'play.rectangle.fill',
        color: CupertinoColors.systemPink,
        title: 'A new show page',
        detail: 'Episodes, Cast, Relations and Details tabs, a backdrop tinted by the show, episode search and display options, and category tools for your library.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.calendar,
        symbol: 'calendar',
        color: CupertinoColors.systemGreen,
        title: 'Airing schedule',
        detail: 'A week of airing times with countdowns and reminders, plus search scopes for Manga, Anime and everything at once.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.arrow_down_circle_fill,
        symbol: 'arrow.down.circle.fill',
        color: CupertinoColors.systemOrange,
        title: 'Updates that install',
        detail: 'Yorin tells you when an update is out and installs it through SideStore. Settings › About can also add Yorin to SideStore.',
      ),
    ],
  );

  static const _yorin2026 = ReleaseNotes(
    id: '2026-11-yorin',
    title: 'Shiori is now Yorin',
    year: 2026,
    month: 11,
    highlights: [
      ReleaseHighlight(
        icon: CupertinoIcons.moon_stars_fill,
        symbol: 'moon.stars.fill',
        color: CupertinoColors.systemIndigo,
        title: 'A new name and icon',
        detail: '夜輪 · YOH-rin, night and ring. Your nights, in one ring.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.checkmark_seal_fill,
        symbol: 'checkmark.seal.fill',
        color: CupertinoColors.systemGreen,
        title: 'Same app, nothing to do',
        detail: 'Your library, history, settings, downloads, backups, trackers and sign-ins stay where they were, and updates keep arriving in the app.',
      ),
    ],
    showcase: ReleaseShowcase.brand,
  );

  static const _tracking2026 = ReleaseNotes(
    id: '2026-11-anime-tracking',
    title: 'Anime tracking and a better player',
    year: 2026,
    month: 11,
    highlights: [
      ReleaseHighlight(
        icon: CupertinoIcons.heart_fill,
        symbol: 'heart.text.square.fill',
        color: CupertinoColors.systemGreen,
        title: 'Anime tracking',
        detail: 'AniList, MyAnimeList and Kitsu update when you finish an episode, with Undo. Status shows on posters and show pages, and Track your library imports your anime lists.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.captions_bubble_fill,
        symbol: 'captions.bubble.fill',
        color: CupertinoColors.systemPink,
        title: 'Subtitles your way',
        detail: 'Styles with a live preview, two-tap sync, OpenSubtitles, and your choice remembered per show. Settings › Watching holds the player defaults.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.calendar_badge_plus,
        symbol: 'calendar.badge.clock',
        color: CupertinoColors.systemIndigo,
        title: 'New episodes and search',
        detail: 'New episodes show in Recents › Updates with countdowns to the next ones, and search works on every source and across all of them.',
      ),
    ],
  );

  static const _media2026 = ReleaseNotes(
    id: '2026-11-media',
    title: 'Anime, Movies & TV',
    year: 2026,
    month: 11,
    highlights: [
      ReleaseHighlight(
        icon: CupertinoIcons.rectangle_stack_fill,
        symbol: 'rectangle.stack.badge.play.fill',
        color: CupertinoColors.systemPink,
        title: 'Three modes, one app',
        detail: 'Manga, Anime and Movies & TV each get their own library, recents, browse and search. Switch from the chip at the top.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.play_rectangle_fill,
        symbol: 'play.rectangle.fill',
        color: CupertinoColors.systemPurple,
        title: 'A player built for anime',
        detail: 'Double-tap to seek, swipe for brightness and volume, hold for 2×, pinch to fill, and subtitles from the source.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.forward_end_fill,
        symbol: 'forward.end.fill',
        color: CupertinoColors.systemOrange,
        title: 'Skip intro, resume anywhere',
        detail: 'Skip openings in one tap, pick up where you stopped and keep going with the next episode.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.square_stack_3d_up_fill,
        symbol: 'server.rack',
        color: CupertinoColors.systemTeal,
        title: 'Sources you choose',
        detail: 'Install anime sources from repos, switch servers and sub or dub, and let failover find a stream that plays.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.sparkles,
        symbol: 'sparkles',
        color: CupertinoColors.systemIndigo,
        title: 'Coming next',
        detail: 'Tracking on AniList, MAL and Kitsu, Discover with what\'s airing, and Stremio add-ons for shows and movies.',
      ),
    ],
    switches: [FeatureSwitchKind.media],
    showcase: ReleaseShowcase.media,
  );

  static const _englishTitles2026 = ReleaseNotes(
    id: '2026-11-english-titles',
    title: 'Titles you can read',
    year: 2026,
    month: 11,
    highlights: [
      ReleaseHighlight(
        icon: CupertinoIcons.textformat,
        symbol: 'character.bubble.fill',
        color: CupertinoColors.systemIndigo,
        title: 'English titles in More like this',
        detail: 'Show recommendations by their English title instead of the romaji one, when AniList has one. Off unless you turn it on.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.square_stack_3d_up_fill,
        symbol: 'square.stack.3d.up.fill',
        color: CupertinoColors.systemPurple,
        title: 'More like this moved up',
        detail: 'It now sits under the series description. Tap its header to fold it away; it stays folded on every series until you open it again.',
      ),
    ],
    switches: [FeatureSwitchKind.englishTitles],
  );

  static const _lateNovember2026 = ReleaseNotes(
    id: '2026-11-series-and-habits',
    title: 'Your reading, your way',
    year: 2026,
    month: 11,
    highlights: [
      ReleaseHighlight(
        icon: CupertinoIcons.rectangle_stack_fill,
        symbol: 'rectangle.stack.fill',
        color: CupertinoColors.systemBlue,
        title: 'Calmer series pages',
        detail: 'Score and notes are off unless you want them, and More like this now sits under the chapters.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.scope,
        symbol: 'target',
        color: CupertinoColors.systemGreen,
        title: 'Chapters today',
        detail: 'A daily count, an optional goal and a note in the reader.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.calendar,
        symbol: 'calendar',
        color: CupertinoColors.systemOrange,
        title: 'Recaps and calendar',
        detail: 'Weekly and monthly recaps, a reading calendar and your year in review.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.book_fill,
        symbol: 'book.pages.fill',
        color: CupertinoColors.systemIndigo,
        title: 'Reader extras',
        detail: 'Enhance filter, time left in the chapter, auto-scroll speed per series, page bookmarks and a sleep timer.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.square_grid_2x2_fill,
        symbol: 'square.grid.2x2.fill',
        color: CupertinoColors.systemPurple,
        title: 'Smarter library',
        detail: 'Smart shelves, Surprise me, fuzzy search and a preview of what gets updated.',
      ),
    ],
    switches: [FeatureSwitchKind.seriesScoreAndNotes, FeatureSwitchKind.moreLikeThis, FeatureSwitchKind.dailyGoal, FeatureSwitchKind.readerNote],
  );

  static const _november2026 = ReleaseNotes(
    id: '2026-11-reading-and-sync',
    title: 'Smoother reading, two-way tracking',
    year: 2026,
    month: 11,
    highlights: [
      ReleaseHighlight(
        icon: CupertinoIcons.doc_text_fill,
        symbol: 'scroll.fill',
        color: CupertinoColors.systemBlue,
        title: 'A steadier long strip',
        detail: 'The webtoon reader was rebuilt, so fast flings no longer jump around.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.slider_horizontal_below_rectangle,
        symbol: 'slider.horizontal.below.rectangle',
        color: CupertinoColors.systemIndigo,
        title: 'Reader controls',
        detail: 'Lock the rotation, let pages scroll on their own, and tint or dim them with colour filters.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.arrow_2_circlepath,
        symbol: 'arrow.triangle.2.circlepath',
        color: CupertinoColors.systemPurple,
        title: 'Two-way tracking',
        detail: 'Changes made on AniList, MyAnimeList, Kitsu and MangaUpdates now come back to Yorin, and it offers to catch up when a tracker is ahead.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.graph_square,
        symbol: 'chart.xyaxis.line',
        color: CupertinoColors.systemOrange,
        title: 'Reading insights',
        detail: 'See your favourite genres, busiest hours, longest binge and weekly pace on the Statistics page.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.cloud_upload_fill,
        symbol: 'icloud.and.arrow.up.fill',
        color: CupertinoColors.systemTeal,
        title: 'More in sync',
        detail: 'Settings, custom covers and reading history follow you between devices, and automatic backups keep a copy safe.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.arrow_down_circle_fill,
        symbol: 'arrow.down.circle.fill',
        color: CupertinoColors.systemGreen,
        title: 'Smarter downloads',
        detail: 'Download the next chapters while you read, and pick which categories get new chapters automatically.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.doc_on_doc_fill,
        symbol: 'doc.on.doc.fill',
        color: CupertinoColors.systemPink,
        title: 'Tidier library',
        detail: 'A warning before adding a series you already have, and CBZ files can be imported straight into your local library.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.search,
        symbol: 'magnifyingglass',
        color: CupertinoColors.systemRed,
        title: 'Grouped global search',
        detail: 'Search results are grouped by source, so it\'s easier to see where a series is available.',
      ),
    ],
  );

  static const _novels2026 = ReleaseNotes(
    id: '2026-12-novels',
    version: '0.22.13',
    title: 'Novels',
    year: 2026,
    month: 12,
    highlights: [
      ReleaseHighlight(
        icon: CupertinoIcons.book_fill,
        symbol: 'books.vertical.fill',
        color: CupertinoColors.systemOrange,
        title: 'Read web novels, light novels and books',
        detail: 'Turn on Novels to get a library, sources, search and a reader with your own fonts, themes and progress. Import an EPUB, or open one from Files, Books or Mail.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.chart_bar_alt_fill,
        symbol: 'chart.bar.doc.horizontal.fill',
        color: CupertinoColors.systemBlue,
        title: 'Track and sync novels',
        detail: 'Link a novel to AniList or MyAnimeList from its page, import your novel lists, and keep progress in backups, folder sync and your Yorin account.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.arrow_2_circlepath,
        symbol: 'arrow.triangle.2.circlepath',
        color: CupertinoColors.systemGreen,
        title: 'New chapters in Updates',
        detail: 'Library updates refresh your web and light novels. Downloaded chapters show in Downloads.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.rectangle_stack_fill,
        symbol: 'rectangle.stack.badge.play.fill',
        color: CupertinoColors.systemPurple,
        title: 'Continue on',
        detail: 'Your signed-in devices show what you were watching or reading, so you can pick it up where you left off. A new switch, Show what my other devices are playing, hides the cards on a device.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.person_crop_circle_badge_checkmark,
        symbol: 'person.crop.circle.badge.checkmark',
        color: CupertinoColors.systemTeal,
        title: 'Set up from your account',
        detail: 'Sign in on a new device and Yorin brings your repositories, sources, add-ons, servers and plugins along. Skip any row on one device with Don\'t set up here.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.square_stack_3d_up_fill,
        symbol: 'square.stack.3d.up.fill',
        color: CupertinoColors.systemIndigo,
        title: 'Sources on one page',
        detail: 'Manga, anime, movies and TV, novels and books in one place. Paste any link and Yorin works out what it is.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.flame_fill,
        symbol: 'flame.fill',
        color: CupertinoColors.systemRed,
        title: 'Reading habits',
        detail: 'A daily goal from your Binge queue, streaks, a nudge at the end of a chapter and an optional reading lock with a PIN, under Settings › Reading habits.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.slider_horizontal_below_rectangle,
        symbol: 'slider.horizontal.below.rectangle',
        color: CupertinoColors.systemPink,
        title: 'Minimal reader, your way',
        detail: 'Put the page slider on the left, right or bottom, set its height and pick up to three buttons. Search follows the mode you are in, and Settings › Library › Category header lets the bar stick or scroll away.',
      ),
    ],
    switches: [FeatureSwitchKind.novels],
  );

  static const _manageSources2026 = ReleaseNotes(
    id: '2026-12-manage-sources',
    version: '0.22.12',
    title: 'Tidy sources, faster moves',
    year: 2026,
    month: 12,
    highlights: [
      ReleaseHighlight(
        icon: CupertinoIcons.arrow_2_circlepath,
        symbol: 'arrow.triangle.2.circlepath',
        color: CupertinoColors.systemBlue,
        title: 'Migrate many at once',
        detail: 'In Browse › Migration, open a source, tap Select or Select all and migrate them together. Yorin finds the best match for each, lets you change or skip any, then migrates them all with progress and a summary.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.slider_horizontal_3,
        symbol: 'slider.horizontal.3',
        color: CupertinoColors.systemOrange,
        title: 'Manage sources',
        detail: 'One place for every repository, source, add-on and server, by Manga, Anime and Movies & TV, with search. Swipe or tap Edit to remove one or many; removing a repository can remove its sources, and servers like Suwayomi can be removed too.',
      ),
    ],
  );

  static const _libraryLayouts2026 = ReleaseNotes(
    id: '2026-12-library-layouts',
    version: '0.22.11',
    title: 'Library your way',
    year: 2026,
    month: 12,
    highlights: [
      ReleaseHighlight(
        icon: CupertinoIcons.rectangle_split_3x1_fill,
        symbol: 'rectangle.split.3x1.fill',
        color: CupertinoColors.systemBlue,
        title: 'Category layouts',
        detail: 'Pick how your library shows its categories under Category layout: Sections, one under the other; Tabs, with a swipe between categories; or Title only, a quick list of names.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.eye_slash_fill,
        symbol: 'eye.slash.fill',
        color: CupertinoColors.systemPurple,
        title: 'Show in library',
        detail: 'Every category, Default included, has a Show in library switch in Settings › Library › Categories. Turn one off to keep it out of the library without deleting it.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.link,
        symbol: 'link.badge.plus',
        color: CupertinoColors.systemOrange,
        title: 'Clearer repository links',
        detail: 'Add repository now says what you can add there, and a link Yorin can\'t use gets a plain message saying why and where it works instead, like Mihon repositories through a Suwayomi server. Plugin errors are no longer silent.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.square_arrow_down_on_square,
        symbol: 'square.and.arrow.down.on.square',
        color: CupertinoColors.systemGreen,
        title: 'Import from trackers',
        detail: 'Settings › Library › Import from trackers brings your AniList, MyAnimeList, Trakt and Simkl lists into the library, sorted into Reading, Plan to read, Watching and the rest. Pick the lists in a preview; titles nobody has get a Search manually shortcut.',
      ),
    ],
  );

  static const _torrents2026 = ReleaseNotes(
    id: '2026-12-torrents',
    version: '0.22.10',
    title: 'Torrent streaming',
    year: 2026,
    month: 12,
    highlights: [
      ReleaseHighlight(
        icon: CupertinoIcons.arrow_down_circle,
        symbol: 'arrow.down.circle.dotted',
        color: CupertinoColors.systemPurple,
        title: 'Play torrent streams',
        detail: 'Torrent and magnet streams from your add-ons now play right in Yorin. They show after the normal streams, play while they download and are deleted when you stop. Nothing is ever uploaded. The next episode starts on the same add-on and kind of stream, a torrent gets time to find peers, and one without peers is tried again, then the add-on\'s next torrent.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.lock_shield_fill,
        symbol: 'lock.shield.fill',
        color: CupertinoColors.systemGreen,
        title: 'VPN rule, if you want it',
        detail: 'The first torrent explains what P2P means before it starts. Turn on Only with a VPN in Settings › Watching › Torrent streaming to play torrents only with a VPN.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.bolt_horizontal_circle_fill,
        symbol: 'bolt.horizontal.circle.fill',
        color: CupertinoColors.systemTeal,
        title: 'TorBox',
        detail: 'Paste your TorBox API key in Settings › Watching › TorBox, and torrents TorBox has cached play from its servers as fast "TB ⚡" streams, no peer to peer.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.square_stack_3d_up_fill,
        symbol: 'server.rack',
        color: CupertinoColors.systemIndigo,
        title: 'Your own servers and folders',
        detail: 'Add your Jellyfin or Emby server, or a WebDAV or SMB shared folder, in Sources › Your servers & folders and watch your own movies and shows. Jellyfin and Emby keep your progress in sync. They also sit at the top of the Movies & TV and Anime libraries and with the sources in Browse: tap one to browse it. A server\'s chip in the library shows that server\'s own movies or shows, with what you saved marked. Add a Suwayomi server (Connect a Suwayomi server in Manga › Browse › Sources) and its sources are listed under the server\'s name with your other sources and searched with them, with your library, updates and the reader (setup guide at yorin.app/guides/suwayomi).',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.cube_box_fill,
        symbol: 'puzzlepiece.extension.fill',
        color: CupertinoColors.systemOrange,
        title: 'Plugins',
        detail: 'Add Nuvio or SkyStream plugin repositories in Sources › Plugins for more streams for movies, shows and anime. A bundle link or a GitHub repository page works too. Plugins are code you choose to install; they run sandboxed.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.square_grid_2x2_fill,
        symbol: 'square.grid.2x2.fill',
        color: CupertinoColors.systemBlue,
        title: 'Clearer Sources and categories',
        detail: 'Sources, Stremio add-ons, plugins, your servers and streaming setup are now big cards that say what each is for and how it\'s doing, each with its own Add button. Settings › Library › Categories now holds your categories and smart categories in one place: add, rename, reorder, switch smart ones on or off, and hide Default while smart categories already show everything in it.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.bolt_fill,
        symbol: 'bolt.fill',
        color: CupertinoColors.systemPink,
        title: 'Streams as they arrive',
        detail: 'Where to watch opens at once and shows each add-on\'s and plugin\'s streams the moment it answers, with Retry for one that times out. Play now continues with the source you last watched a title on (Continue watching too), and opens Where to watch when there is none or when that source doesn\'t have the episode or can\'t play it. Settings › Watching › When I press Play also has Always ask (Continue with … and Play best match on top) and Play the best stream; plugins\' streams come after your add-ons\'. Anime now gets your add-ons and plugins too, and anime that Stremio lists as a TV show or movie says Anime, goes into the Anime library and offers your anime sources too (Move to Anime for ones already saved; adding one to your library puts it straight under Anime). Download asks where to download from the same way, lists only streams it can save and remembers your choice per title. The download button on a show\'s Episodes downloads the next 5 or 10, every unwatched or all episodes, or the ones you select.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.captions_bubble_fill,
        symbol: 'captions.bubble.fill',
        color: CupertinoColors.systemPink,
        title: 'Search and subtitles',
        detail: 'Search › All splits results into your library, movies, TV shows, anime and manga, with recent searches, and every row has Show all. Before you type it shows popular movies, TV shows and anime. Searching from Movies & TV or Anime finds only movies and shows or only anime, your library too. A show\'s seasons are now cards with each season\'s poster and episode count, Specials last; the small button next to Seasons switches to plain tabs. In the player, load your own subtitle file or search SubtitleCat, and pick your subtitle languages in Settings › Watching to list only those (Show all languages reveals the rest); Continue watching cards have an ✕. The player\'s episode list is grouped by season and opens on the one you\'re watching, and Up next is the next episode of the same season. Full screen turns to landscape even with the rotation lock on, and the buttons under the video all fit on screen.',
      ),
    ],
  );

  static const _beta2026 = ReleaseNotes(
    id: '2026-12-beta',
    version: '0.22.9',
    title: 'Find sources, join the beta',
    year: 2026,
    month: 12,
    highlights: [
      ReleaseHighlight(
        icon: CupertinoIcons.search_circle_fill,
        symbol: 'magnifyingglass.circle.fill',
        color: CupertinoColors.systemBlue,
        title: 'Find repositories',
        detail: 'No sources yet? Tap Find repositories under Add a repository: it opens a community list of repository URLs. Copy one, paste it in, done.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.tickets_fill,
        symbol: 'ticket.fill',
        color: CupertinoColors.systemOrange,
        title: 'Yorin account: closed beta',
        detail: 'New accounts join a short waitlist before sync turns on. Got an invite code? Enter it in Settings › Yorin account. Existing accounts keep syncing as before.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.bolt_horizontal_fill,
        symbol: 'bolt.horizontal.fill',
        color: CupertinoColors.systemGreen,
        title: 'Lighter sync',
        detail: 'Your synced library and progress take far less space on the server, so sync stays fast as more people join.',
      ),
    ],
  );

  static const _finalIDs2026 = ReleaseNotes(
    id: '2026-12-final-ids',
    version: '0.22.8',
    title: 'Yorin has its final name',
    year: 2026,
    month: 12,
    highlights: [
      ReleaseHighlight(
        icon: CupertinoIcons.checkmark_seal_fill,
        symbol: 'checkmark.seal.fill',
        color: CupertinoColors.systemIndigo,
        title: 'A new app, once',
        detail: 'Yorin now has its final app ID, so this version installs next to the old app instead of replacing it. From here on, updates install in place again.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.book_fill,
        symbol: 'books.vertical.fill',
        color: CupertinoColors.systemGreen,
        title: 'Bring your library',
        detail: 'Sign in to your Yorin account, or restore a backup from the old app in Settings › Backup and restore. Once everything is here, delete the old app.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.cube_box_fill,
        symbol: 'puzzlepiece.extension.fill',
        color: CupertinoColors.systemOrange,
        title: 'Add your sources',
        detail: 'Yorin comes with no built-in sources. Go to Browse › Sources › Add a repository and paste a repository\'s URL. Extensions you already have keep updating.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.chat_bubble_2_fill,
        symbol: 'bubble.left.and.bubble.right.fill',
        color: CupertinoColors.systemPurple,
        title: 'Join the community',
        detail: 'Settings › About now links to our Discord and GitHub. Yorin is open source, under the Apache 2.0 licence.',
      ),
    ],
  );

  static const _accounts2026 = ReleaseNotes(
    id: '2026-12-accounts',
    version: '0.22.7',
    title: 'Your library, everywhere',
    year: 2026,
    month: 12,
    highlights: [
      ReleaseHighlight(
        icon: CupertinoIcons.person_crop_circle_fill,
        symbol: 'person.crop.circle.fill',
        color: CupertinoColors.systemIndigo,
        title: 'Yorin account (beta)',
        detail: 'Sign in with Google or Discord to back up your library and keep chapters and episodes in sync on your phone, iPad, computer and TV. Optional, and off until you turn it on.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.qrcode_viewfinder,
        symbol: 'qrcode.viewfinder',
        color: CupertinoColors.systemGreen,
        title: 'Sign in with your phone',
        detail: 'Scan the QR code another device shows and approve it here, or sign this device in by approving it from one that already is.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.person_2_fill,
        symbol: 'person.2.fill',
        color: CupertinoColors.systemPink,
        title: 'Friends',
        detail: 'Add friends by code and recommend titles from any page. What they send shows at the top of your library, and Settings counts new ones.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.tv,
        symbol: 'tv',
        color: CupertinoColors.systemBlue,
        title: 'Send to TV',
        detail: 'Settings › Send to TV: scan the code on Yorin for Android TV and send your library, logins, add-ons and sources in one go.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.search,
        symbol: 'magnifyingglass',
        color: CupertinoColors.systemOrange,
        title: 'AniList in anime search',
        detail: 'AniList\'s results come first, with pages that find streams on every matching source and add-on. Match with AniList links the rest.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.arrow_swap,
        symbol: 'arrow.triangle.swap',
        color: CupertinoColors.systemPurple,
        title: 'Watching from',
        detail: 'Move a show to another source or the add-ons from above Play or the player\'s Sources panel, and keep your progress.',
      ),
    ],
    showcase: ReleaseShowcase.accounts,
  );

  static const _browseModern2026 = ReleaseNotes(
    id: '2026-12-browse-modern',
    title: 'A new way to Browse',
    year: 2026,
    month: 12,
    highlights: [
      ReleaseHighlight(
        icon: CupertinoIcons.rectangle_stack_fill,
        symbol: 'rectangle.stack.fill',
        color: CupertinoColors.systemBlue,
        title: 'Modern Browse',
        detail: 'A featured carousel, Jump back in, shelves from your sources and the airing schedule. Turn it on from the … menu in Browse; Traditional stays as it was.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.slider_horizontal_3,
        symbol: 'slider.horizontal.3',
        color: CupertinoColors.systemOrange,
        title: 'Make it yours',
        detail: 'Customize Browse: reorder or hide sections, choose sources, card style and cover size, separately for Manga, Anime and Movies & TV.',
      ),
    ],
  );

  static const _subDub2026 = ReleaseNotes(
    id: '2026-12-sub-dub',
    title: 'Sub or Dub, your way',
    year: 2026,
    month: 12,
    highlights: [
      ReleaseHighlight(
        icon: CupertinoIcons.waveform,
        symbol: 'waveform.badge.mic',
        color: CupertinoColors.systemPink,
        title: 'Sub | Dub next to Play',
        detail: 'Pick Sub or Dub on the anime page and every episode plays that way. If an episode has no dub, Yorin says so and plays the sub.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.captions_bubble_fill,
        symbol: 'captions.bubble.fill',
        color: CupertinoColors.systemPurple,
        title: 'Quick switch in the player',
        detail: 'Audio & Subtitles opens with a Sub / Dub switch that keeps your place.',
      ),
      ReleaseHighlight(
        icon: CupertinoIcons.play_circle_fill,
        symbol: 'play.circle.fill',
        color: CupertinoColors.systemGreen,
        title: 'Play means Play',
        detail: 'A paused video shows Play, not a loading spinner, and never starts by itself.',
      ),
    ],
  );
}
