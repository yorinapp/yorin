part of 'release_notes.dart';

// 0.22.25 to 0.23.3 (iOS `ReleaseNotes.swift`), and the first Yorin Nightly of the new app on top.

const _newYorinNightly = ReleaseNotes(
  id: '2026-12-new-yorin',
  title: 'The new Yorin',
  year: 2026,
  month: 12,
  highlights: [
    ReleaseHighlight(
      icon: CupertinoIcons.sparkles,
      symbol: 'sparkles',
      color: CupertinoColors.systemIndigo,
      title: 'The new Yorin',
      detail:
          'Yorin was rebuilt from the ground up. It looks and works the way you know it, and runs smoother on every '
          'device.',
    ),
    ReleaseHighlight(
      icon: CupertinoIcons.collections_solid,
      symbol: 'books.vertical.fill',
      color: CupertinoColors.systemBlue,
      title: 'Your library came along',
      detail:
          'Your library, categories, history, downloads, trackers and settings moved over by themselves. Nothing '
          'to import and nothing to set up again.',
    ),
    ReleaseHighlight(
      icon: CupertinoIcons.exclamationmark_bubble_fill,
      symbol: 'exclamationmark.bubble.fill',
      color: CupertinoColors.systemOrange,
      title: 'Tell us what is off',
      detail:
          'Something missing, different or broken? Report it in Settings › About › Report a nightly bug, so it can be '
          'fixed quickly.',
    ),
  ],
);

const _fixes0233 = ReleaseNotes(
  id: '2026-12-fixes-0233',
  version: '0.23.3',
  title: 'Fixes',
  year: 2026,
  month: 12,
  highlights: [
    ReleaseHighlight(
      icon: CupertinoIcons.checkmark_seal_fill,
      symbol: 'checkmark.seal.fill',
      color: CupertinoColors.systemGreen,
      title: 'Steadier source health',
      detail:
          'A source is no longer marked broken over one stored series, and a failed check is ignored when real '
          'browsing just worked.',
    ),
    ReleaseHighlight(
      icon: CupertinoIcons.play_circle_fill,
      symbol: 'play.circle.fill',
      color: CupertinoColors.systemBlue,
      title: 'Steadier streaming',
      detail:
          'A stream that hiccups is retried, or recovered mid-play, before the player moves to another one. Add-ons '
          'get more time to answer, anime add-ons try another id when one finds nothing, TorBox picks the right '
          "episode in a season pack, and links that aren't cached yet are never autoplayed.",
    ),
  ],
);

const _ipad0232 = ReleaseNotes(
  id: '2026-12-ipad-0232',
  version: '0.23.2',
  title: 'A better iPad',
  androidTitle: 'Page width and a simpler Play',
  year: 2026,
  month: 12,
  highlights: [
    ReleaseHighlight(
      icon: CupertinoIcons.sidebar_left,
      symbol: 'ipad.landscape',
      color: CupertinoColors.systemBlue,
      iphoneOnly: true,
      title: 'A redesigned iPad',
      detail:
          'A sidebar with a clear Mode switch and shortcuts, a denser library with Continue cards, manga pages with '
          'labelled actions and a pinned bar, a collapsible sources column in Browse and a split Settings.',
    ),
    ReleaseHighlight(
      icon: CupertinoIcons.arrow_left_right_square_fill,
      symbol: 'arrow.left.and.right.square.fill',
      color: CupertinoColors.systemOrange,
      title: 'Page width',
      detail: "On a tablet or in landscape, set how wide the reader's page is, from Full down to 50%.",
    ),
    ReleaseHighlight(
      icon: CupertinoIcons.play_circle_fill,
      symbol: 'play.circle.fill',
      color: CupertinoColors.systemGreen,
      title: 'A simpler Play',
      detail:
          'Play uses the source you picked in Watching from. If a source fails, the player says so and plays from '
          'another one.',
    ),
  ],
);

const _fixes0231 = ReleaseNotes(
  id: '2026-12-fixes-0231',
  version: '0.23.1',
  title: 'Fixes',
  year: 2026,
  month: 12,
  highlights: [
    ReleaseHighlight(
      icon: CupertinoIcons.play_circle_fill,
      symbol: 'play.circle.fill',
      color: CupertinoColors.systemGreen,
      title: 'Streams that start',
      detail:
          "Some streams from debrid links that don't show a file type spun forever at 0:00. They now start playing.",
    ),
    ReleaseHighlight(
      icon: CupertinoIcons.chat_bubble_text_fill,
      symbol: 'character.bubble.fill',
      color: CupertinoColors.systemBlue,
      title: 'More natural translations',
      detail:
          'With your own AI key, translations read more naturally in the target language, and words the text '
          'recognition misread are translated instead of left as they were.',
    ),
  ],
);

const _translation2026 = ReleaseNotes(
  id: '2026-12-translation',
  version: '0.23.0',
  title: 'Translation',
  year: 2026,
  month: 12,
  highlights: [
    ReleaseHighlight(
      icon: CupertinoIcons.chat_bubble_text_fill,
      symbol: 'character.bubble.fill',
      color: CupertinoColors.systemBlue,
      title: 'Translation',
      detail:
          'Translate subtitles in the player, chapters in the book reader, and manga and comic pages in the reader, '
          'lettered right into the balloons.',
    ),
    ReleaseHighlight(
      icon: CupertinoIcons.globe,
      symbol: 'globe',
      color: CupertinoColors.systemPurple,
      title: 'Online, On device or your AI key',
      detail:
          'Pick how to translate in Settings › Translation. On device downloads an AI model, from fast to best '
          'quality, and you can delete it again. My AI key uses your own OpenAI, Claude, Gemini, DeepL or '
          'compatible key. Serbian (Latin) is a target.',
    ),
    ReleaseHighlight(
      icon: CupertinoIcons.slider_horizontal_3,
      symbol: 'slider.horizontal.3',
      color: CupertinoColors.systemOrange,
      title: 'Reader bottom bar',
      detail:
          'A Translate button, button names always shown, and a choice of buttons in Reader settings › Interface.',
    ),
    ReleaseHighlight(
      icon: CupertinoIcons.pin_fill,
      symbol: 'pin.fill',
      color: CupertinoColors.systemGreen,
      title: 'Library',
      detail:
          'Pin to top, an optional Recently added row on Recents, an Update errors screen with Retry, categories '
          'for each mode, and Pin and Hide for sources in Browse.',
    ),
  ],
);

const _lazyExtensions2026 = ReleaseNotes(
  id: '2026-12-lazy-extensions',
  version: '0.22.31',
  title: 'A faster start',
  year: 2026,
  month: 12,
  highlights: [
    ReleaseHighlight(
      icon: CupertinoIcons.bolt_fill,
      symbol: 'bolt.fill',
      color: CupertinoColors.systemGreen,
      title: 'Faster start',
      detail:
          'Extensions now load only when you use them, so the app starts faster and stays smooth even with many '
          'extensions installed.',
    ),
    ReleaseHighlight(
      icon: CupertinoIcons.play_rectangle_fill,
      symbol: 'play.rectangle.fill',
      color: CupertinoColors.systemBlue,
      title: 'Where to watch finds more',
      detail:
          'CloudStream extensions now also show in Where to watch for films and series opened from search and other '
          'sources.',
    ),
  ],
);

const _fasterInstalls2026 = ReleaseNotes(
  id: '2026-12-faster-installs',
  version: '0.22.30',
  title: 'Much faster installs',
  year: 2026,
  month: 12,
  highlights: [
    ReleaseHighlight(
      icon: CupertinoIcons.bolt_fill,
      symbol: 'bolt.fill',
      color: CupertinoColors.systemGreen,
      iphoneOnly: true,
      title: 'Much faster installs',
      detail:
          'Extensions on this iPhone are converted with WebAssembly: big extensions install in about 20 to 30 '
          "seconds instead of several minutes, small ones in a second or two. If it can't be used, for example in "
          'Lockdown Mode, Yorin falls back automatically. The extension runtime updates to 8 and downloads '
          'automatically.',
    ),
    ReleaseHighlight(
      icon: CupertinoIcons.clock_fill,
      symbol: 'clock.fill',
      color: CupertinoColors.systemOrange,
      title: 'More time to find links',
      detail:
          'CloudStream sources get up to a minute to find links, so all-in-one extensions that check many sites no '
          'longer time out. Links found so far show after about 25 seconds, and the full list is ready the next '
          'time you open the picker.',
    ),
    ReleaseHighlight(
      icon: CupertinoIcons.rectangle_stack_fill,
      symbol: 'rectangle.stack.fill',
      color: CupertinoColors.systemBlue,
      title: 'Streams from your other sources',
      detail:
          'Titles from CloudStream extensions now find streams from your other sources too, such as Stremio add-ons '
          "and plugins. Sources that can't be asked are left out instead of showing Failed.",
    ),
  ],
);

const _engineStable2026 = ReleaseNotes(
  id: '2026-12-engine-stable',
  version: '0.22.29',
  title: 'A steadier engine on this iPhone',
  androidTitle: 'Big extensions work',
  year: 2026,
  month: 12,
  highlights: [
    ReleaseHighlight(
      icon: CupertinoIcons.shield_fill,
      symbol: 'bolt.shield.fill',
      color: CupertinoColors.systemBlue,
      iphoneOnly: true,
      title: 'A steadier engine on this iPhone',
      detail:
          'CloudStream and extensions run much more reliably: the engine no longer stops when a big extension runs '
          "out of memory, and it isn't wrongly shown as stopped while it works. If it really stops, Yorin tells you "
          'once and what to do.',
    ),
    ReleaseHighlight(
      icon: CupertinoIcons.rectangle_stack_fill,
      symbol: 'puzzlepiece.extension.fill',
      color: CupertinoColors.systemPurple,
      title: 'Big extensions work',
      detail:
          'Big extensions now install and work fully. Installs show real steps (Downloading, Preparing, Loading) '
          'and use several cores, so they are faster.',
    ),
    ReleaseHighlight(
      icon: CupertinoIcons.hare_fill,
      symbol: 'hare.fill',
      color: CupertinoColors.systemGreen,
      title: 'Ready in seconds',
      detail:
          'Installed extensions are ready in seconds after opening Yorin. New ones are prepared in the background '
          'without holding up the others.',
    ),
    ReleaseHighlight(
      icon: CupertinoIcons.info_circle_fill,
      symbol: 'info.circle.fill',
      color: CupertinoColors.systemOrange,
      iphoneOnly: true,
      title: 'Engine version and runtime',
      detail:
          'The engine page shows its real version and runtime number, so you can see when it updated. The extension '
          'runtime updates to 7 and downloads automatically.',
    ),
  ],
);

const _cloudStreamInstalls2026 = ReleaseNotes(
  id: '2026-12-cloudstream-installs',
  version: '0.22.27',
  title: 'CloudStream installs that work',
  year: 2026,
  month: 12,
  highlights: [
    ReleaseHighlight(
      icon: CupertinoIcons.arrow_down_circle_fill,
      symbol: 'arrow.down.circle.fill',
      color: CupertinoColors.systemBlue,
      iphoneOnly: true,
      title: 'Install on this iPhone just works',
      detail:
          'Run extensions on this iPhone starts the engine and waits for it, so the first install no longer needs '
          'Try again. A stopped engine restarts once, and you see clear messages with a Restart button.',
    ),
    ReleaseHighlight(
      icon: CupertinoIcons.rectangle_stack_fill,
      symbol: 'puzzlepiece.extension.fill',
      color: CupertinoColors.systemPurple,
      title: 'More CloudStream extensions install',
      detail:
          'Extensions whose repository lists an outdated checksum install again. The app downloads the new engine '
          'once at launch and keeps your extensions.',
    ),
  ],
);

const _sourceKinds2026 = ReleaseNotes(
  id: '2026-12-source-kinds',
  version: '0.22.26',
  title: 'Sources you can tell apart',
  year: 2026,
  month: 12,
  highlights: [
    ReleaseHighlight(
      icon: CupertinoIcons.square_stack_3d_up_fill,
      symbol: 'square.stack.3d.up.fill',
      color: CupertinoColors.systemBlue,
      title: 'Source icons and kinds',
      detail:
          "Watching from, the player and Where to watch show each source's icon and a small badge: Aniyomi, "
          'CloudStream, Stremio or Extension. A Playing from line says which one you are using.',
    ),
    ReleaseHighlight(
      icon: CupertinoIcons.play_rectangle_fill,
      symbol: 'play.rectangle.fill',
      color: CupertinoColors.systemPurple,
      title: 'CloudStream for anime',
      detail:
          'CloudStream extensions made for anime show up in Browse › Anime, in search and in Watching from. Play '
          'uses the source you chose.',
    ),
    ReleaseHighlight(
      icon: CupertinoIcons.list_number,
      symbol: 'list.number',
      color: CupertinoColors.systemOrange,
      title: 'Seasons for anime sources',
      detail: 'An anime source that lists one long episode list now opens with the seasons picker.',
    ),
    ReleaseHighlight(
      icon: CupertinoIcons.search,
      symbol: 'magnifyingglass',
      color: CupertinoColors.systemIndigo,
      title: 'Search by source',
      detail:
          'Movies & TV and Anime show each source and add-on catalog as it answers, and a source that hangs no '
          'longer loads forever.',
    ),
    ReleaseHighlight(
      icon: CupertinoIcons.ant_fill,
      symbol: 'ladybug.fill',
      color: CupertinoColors.systemGreen,
      title: 'Fewer crashes',
      detail:
          'Background updates and downloads no longer crash, extensions keep working after the engine update, and '
          'switching a source works again.',
    ),
  ],
);

const _discordNovels2026 = ReleaseNotes(
  id: '2026-12-discord-novel-sites',
  version: '0.22.25',
  title: 'Discord status and novel trackers',
  androidTitle: 'Novel trackers',
  year: 2026,
  month: 12,
  highlights: [
    ReleaseHighlight(
      icon: CupertinoIcons.person_crop_circle_badge_checkmark,
      symbol: 'person.crop.circle.badge.checkmark',
      color: CupertinoColors.systemIndigo,
      title: 'Discord status',
      detail:
          'Show what you watch or read on your Discord profile. Turn it on in Settings › Discord; it now works in '
          'the release app.',
    ),
    ReleaseHighlight(
      icon: CupertinoIcons.collections_solid,
      symbol: 'books.vertical.fill',
      color: CupertinoColors.systemOrange,
      title: 'Novel Updates and NovelList',
      detail: 'Track your novels on both. Sign in under Settings › Tracking › Novel sites.',
    ),
    ReleaseHighlight(
      icon: CupertinoIcons.arrow_2_circlepath,
      symbol: 'arrow.triangle.2.circlepath',
      color: CupertinoColors.systemBlue,
      iphoneOnly: true,
      title: 'The extension engine updates itself',
      detail:
          'The engine that runs extensions on this iPhone updates at launch, and the app tells you once. Your '
          'extensions and repositories are kept.',
    ),
  ],
);
