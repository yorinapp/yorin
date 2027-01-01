/**
 * What each Yorin app can do: the single source of truth for /features.
 *
 * Written from docs/PARITY.md in plain user language. Rules (tested in features.test.ts):
 * - Plain builds only: nothing from the social build appears here.
 * - No file paths and no internal behaviour differences; a feature that works a little differently on one app is
 *   still "available" there, with an optional `note` the user would care about.
 * - "soon" only for gaps with an open NEXUS task that is not paused; any other gap is "no".
 * - Rule YOR-14: a change that closes or records a gap in docs/PARITY.md updates this file in the same piece of work.
 */
import type { IconName } from '$lib/components/Icon.svelte';

export type Status = 'available' | 'soon' | 'no';

export const platforms = [
  { id: 'ios', label: 'iPhone & iPad', short: 'iPhone', icon: 'phone' },
  { id: 'android', label: 'Android', short: 'Android', icon: 'phone' },
  { id: 'androidTv', label: 'Android TV', short: 'TV', icon: 'tv' },
  { id: 'desktop', label: 'Desktop', short: 'Desktop', icon: 'monitor' },
] as const satisfies readonly { id: string; label: string; short: string; icon: IconName }[];

export type PlatformId = (typeof platforms)[number]['id'];

export const statusLabels: Record<Status, string> = {
  available: 'Available',
  soon: 'Coming soon',
  no: 'Not on this platform',
};

/**
 * Where a feature is. `desktop` covers Mac, Windows and Linux (one app, one column on the site); `tv` defaults to
 * `android`, since Android TV runs the Android app with its own TV interface.
 */
type On = {
  ios: Status;
  android: Status;
  tv?: Status;
  desktop: Status;
};

export type Feature = {
  id: string;
  name: string;
  text: string;
  on: On;
  /** Something a user would want to know, such as how the feature looks on one app. */
  note?: string;
  /** First version that had it, e.g. `{ ios: '0.21' }`. Optional. */
  since?: Partial<Record<PlatformId, string>>;
};

export type Area = { id: string; title: string; icon: IconName; text: string; features: Feature[] };

const Y = 'available' as const;
const S = 'soon' as const;
const N = 'no' as const;

/** Available on every app. */
const all: On = { ios: Y, android: Y, desktop: Y };
/** Phones and TV, not the desktop app. */
const mobile: On = { ios: Y, android: Y, desktop: N };

export const areas: Area[] = [
  {
    id: 'library',
    title: 'Library',
    icon: 'archive',
    text: 'Everything you follow, in one place.',
    features: [
      {
        id: 'library',
        name: 'Library with categories',
        text: 'Sort and filter your manga, shows and movies into your own categories.',
        on: all,
      },
      {
        id: 'pin-to-top',
        name: 'Pin to top',
        text: 'Pin titles in your library so they stay first in every tab and sort.',
        on: all,
      },
      {
        id: 'recently-added',
        name: 'Recently added',
        text: 'An optional row of what you added lately at the top of Recents.',
        on: all,
      },
      {
        id: 'update-errors',
        name: 'Update errors',
        text: 'See which titles the last library update could not refresh, and retry them.',
        on: all,
      },
      {
        id: 'ipad-layout',
        name: 'Made for iPad',
        text: 'A sidebar with a Mode switch, keyboard shortcuts, a denser library and side-by-side title pages.',
        on: { ios: Y, android: N, desktop: N },
      },
      {
        id: 'library-display',
        name: 'Library layouts',
        text: 'Grids, list, items per row and badges, set apart for manga, anime and movies.',
        on: all,
      },
      {
        id: 'smart-shelves',
        name: 'Smart shelves',
        text: 'Shelves that fill themselves from rules, like “unread and ongoing”.',
        on: all,
      },
      {
        id: 'update-check',
        name: 'Automatic update checks',
        text: 'Yorin checks for new chapters on a schedule and tells you what came out.',
        on: all,
      },
      {
        id: 'updates-feed',
        name: 'Updates feed',
        text: 'New chapters and episodes from your library, newest first.',
        on: all,
      },
      {
        id: 'history',
        name: 'History',
        text: 'Pick up where you left off, from everything you read and watched recently.',
        on: all,
      },
      {
        id: 'title-aliases',
        name: 'English or romaji titles',
        text: 'Show titles the way you know them.',
        on: all,
      },
      {
        id: 'update-preview',
        name: 'Update preview',
        text: 'See what an update check found before it changes your library.',
        on: all,
      },
      {
        id: 'rhythm',
        name: 'Release rhythm and upcoming',
        text: 'When the next chapter is likely to land, a binge queue and your personal top lists.',
        on: all,
      },
      {
        id: 'recommendations',
        name: 'Suggestions',
        text: 'Similar titles from the series’ own source, plus recommendations from AniList, MangaUpdates and MyAnimeList, on every series page. Each row can be switched off.',
        on: { ios: Y, android: Y, desktop: Y },
      },
      {
        id: 'duplicates',
        name: 'Duplicate detection',
        text: 'Yorin notices when you add something that’s already in your library.',
        on: all,
      },
      {
        id: 'edit-title',
        name: 'Edit titles and covers',
        text: 'Change a title, pick your own cover and filter chapters by group.',
        on: { ios: Y, android: Y, desktop: Y },
      },
      {
        id: 'stats',
        name: 'Stats and reading habits',
        text: 'Time spent, streaks and your year in review.',
        on: { ios: Y, android: Y, desktop: Y },
      },
      {
        id: 'recaps',
        name: 'Recaps',
        text: 'Shareable cards that sum up what you read and watched.',
        on: { ios: Y, android: Y, desktop: Y },
      },
    ],
  },
  {
    id: 'reader',
    title: 'Manga reader',
    icon: 'book',
    text: 'A reader that gets out of the way.',
    features: [
      {
        id: 'reading-modes',
        name: 'Paged and webtoon modes',
        text: 'Left to right, right to left, vertical or long strip, with the fit you like.',
        on: all,
      },
      {
        id: 'page-width',
        name: 'Page width',
        text: 'On tablets and in landscape, set how wide the page is, from full down to 50%.',
        on: { ios: Y, android: Y, desktop: N },
      },
      {
        id: 'spreads',
        name: 'Double-page spreads',
        text: 'Two pages side by side on wide screens.',
        on: all,
      },
      {
        id: 'zoom-filters',
        name: 'Zoom and colour filters',
        text: 'Zoom in on details; warm or dim the page for night reading.',
        on: all,
      },
      { id: 'auto-scroll', name: 'Auto-scroll', text: 'Hands-free reading at your own speed.', on: all },
      {
        id: 'page-bookmarks',
        name: 'Page bookmarks',
        text: 'Mark a page and jump back to it later.',
        on: all,
      },
      {
        id: 'keyboard',
        name: 'Keyboard shortcuts',
        text: 'Turn pages and change settings from the keyboard.',
        on: all,
      },
      {
        id: 'incognito',
        name: 'Incognito mode',
        text: 'Read without adding anything to your history.',
        on: all,
      },
      {
        id: 'page-enhance',
        name: 'Page enhance',
        text: 'Sharper, cleaner pages from low-resolution scans.',
        on: all,
      },
      {
        id: 'reading-pace',
        name: 'Time left',
        text: 'How long the rest of the chapter will take at your pace.',
        on: all,
      },
      {
        id: 'panel-reading',
        name: 'Panel by panel',
        text: 'Read one panel at a time, select text on the page and set a sleep timer.',
        on: { ios: Y, android: N, desktop: Y },
      },
    ],
  },
  {
    id: 'sources',
    title: 'Manga sources',
    icon: 'puzzle',
    text: 'You choose where your manga comes from. Yorin ships no content.',
    features: [
      {
        id: 'extensions',
        name: 'Extensions',
        text: 'Add a repository by almost any of its links and pick the sources you want.',
        on: all,
      },
      {
        id: 'aidoku',
        name: 'Aidoku sources',
        text: 'Add Aidoku source lists, by link, and install the sources you want.',
        on: { ios: Y, android: Y, desktop: Y },
      },
      {
        id: 'tsundoku',
        name: 'Tsundoku novel extensions',
        text: 'Install Tsundoku extensions and read their novels in Books.',
        on: all,
        note: 'On iPhone these run through a Yorin Server 0.1.13 or newer that you connect; the desktop app has the server built in.',
      },
      {
        id: 'kotatsu',
        name: 'Kotatsu parser files',
        text: 'Add a Kotatsu parser file, by link, and read its sources in Manga.',
        on: all,
        note: 'On iPhone these run through a Yorin Server 0.1.13 or newer that you connect; the desktop app has the server built in. Only files built for Android or the server run.',
      },
      {
        id: 'shosetsu',
        name: 'Shosetsu repositories',
        text: 'Add a Shosetsu repository, install its extensions and read their novels in Books.',
        on: all,
        note: 'On iPhone these run through a Yorin Server 0.1.13 or newer that you connect; the desktop app has the server built in.',
      },
      {
        id: 'ireader',
        name: 'IReader extensions',
        text: 'Add an IReader repository, install its extensions and read their novels in Books.',
        on: all,
        note: 'JavaScript sources run on the device. Others: on iPhone these run through a Yorin Server 0.1.13 or newer that you connect; the desktop app has the server built in.',
      },
      {
        id: 'browse',
        name: 'Browse and search',
        text: 'Popular, latest and search with each source’s filters.',
        on: all,
      },
      {
        id: 'global-search',
        name: 'Search everywhere',
        text: 'One search across all your sources, with your recent searches.',
        on: all,
      },
      {
        id: 'suwayomi',
        name: 'Suwayomi server',
        text: 'Use the sources of your own Suwayomi server.',
        on: all,
      },
      {
        id: 'yorin-server',
        name: 'Yorin Server',
        text: 'Use Mihon, Aniyomi and CloudStream extensions through a Yorin Server that you or someone you know runs.',
        on: { ios: Y, android: Y, desktop: Y },
        note: 'The desktop app has the server built in.',
      },
      {
        id: 'on-device-extensions',
        name: 'Mihon extensions on the device',
        text: 'Run Mihon manga extensions on the phone itself, with no server.',
        on: { ios: Y, android: Y, desktop: N },
        note: 'On iPhone it is a beta: turn it on in Settings, under Sources, Manga. On the desktop, extensions run through the built-in Yorin Server.',
      },
      {
        id: 'cloudstream',
        name: 'CloudStream extensions',
        text: 'Add CloudStream repositories and install their extensions.',
        on: { ios: Y, android: Y, desktop: Y },
        note: 'On iPhone it is a beta that runs on the phone itself: add a repository in Browse, then install and update its extensions there. On Android it comes with the Yorin CloudStream add-on; on the desktop it runs through the built-in Yorin Server.',
      },
      {
        id: 'sora-modules',
        name: 'Sora modules',
        text: 'Add a Sora module by its link and use it as an anime, movie or show source.',
        on: all,
        note: 'A module is a script from its author, so it is shown as unverified.',
      },
      {
        id: 'hayase-extensions',
        name: 'Hayase extensions',
        text: 'Add a Hayase manifest: its torrent sources add streams to the anime player, its subtitle sources add subtitles.',
        on: all,
        note: 'Needs torrent streaming turned on. Usenet sources are not supported.',
      },
      {
        id: 'js-source-formats',
        name: 'Paperback, Mana, Suwatte and Seanime sources',
        text: 'Add a repository link from these apps and use its sources for manga and anime; Mana book sources open in Books.',
        on: all,
        note: 'Sources are scripts from their authors, so they are shown as unverified. Seanime extensions in JavaScript or TypeScript run; Seanime plugins and trackers are not supported.',
      },
      {
        id: 'local-files',
        name: 'Your own files',
        text: 'Read CBZ files and folders from your device.',
        on: all,
        note: 'On the desktop app you can drag files in.',
      },
      {
        id: 'manga-downloads',
        name: 'Downloads',
        text: 'Download chapters for offline reading, automatically if you like, and clean up after.',
        on: all,
      },
      {
        id: 'migration',
        name: 'Move to another source',
        text: 'Move one title or your whole library to another source and keep your progress.',
        on: all,
      },
      {
        id: 'source-health',
        name: 'Source health',
        text: 'See which sources are slow or broken, and manage them.',
        on: all,
      },
    ],
  },
  {
    id: 'media',
    title: 'Anime, movies and TV',
    icon: 'film',
    text: 'Discover, follow and watch from the services you add.',
    features: [
      {
        id: 'discover',
        name: 'Discover',
        text: 'Trending and seasonal anime, shows and movies, and an airing schedule.',
        on: all,
        note: 'On the desktop app, movies and shows need a free TMDB key.',
      },
      {
        id: 'see-all',
        name: 'See all',
        text: 'Open any Discover row as a full grid, filtered by sort, year or decade, and genre.',
        on: all,
      },
      {
        id: 'show-page',
        name: 'Show pages',
        text: 'Seasons, episodes and details for every title.',
        on: all,
      },
      {
        id: 'media-library',
        name: 'Continue watching',
        text: 'Your shows and movies, what’s next and new episodes.',
        on: all,
      },
      {
        id: 'simple-play',
        name: 'Simpler Play',
        text: 'Play uses the source you picked, and falls back to another one if it fails.',
        on: mobile,
      },
      {
        id: 'media-extensions',
        name: 'Media extensions',
        text: 'Add repositories with anime and video sources.',
        on: all,
      },
      { id: 'stremio', name: 'Stremio add-ons', text: 'Use the Stremio add-ons you already have.', on: all },
      {
        id: 'stremio-import',
        name: 'Import from Stremio',
        text: 'Bring your Stremio library, progress and add-ons into Yorin.',
        on: all,
      },
      { id: 'nuvio', name: 'Nuvio plugins', text: 'Add Nuvio plugins as sources.', on: all },
      {
        id: 'jellyfin',
        name: 'Jellyfin and Emby',
        text: 'Watch from your own media server.',
        on: all,
      },
      {
        id: 'webdav',
        name: 'WebDAV shares',
        text: 'Play videos from a WebDAV share on your network.',
        on: all,
      },
      {
        id: 'smb',
        name: 'SMB shares',
        text: 'Play videos from a Windows or NAS share.',
        on: mobile,
        note: 'On a computer, mount the share in your system and open it as a folder.',
      },
      { id: 'torbox', name: 'TorBox', text: 'Stream from your TorBox account.', on: all },
      {
        id: 'torrent',
        name: 'Torrent streaming',
        text: 'Off by default. Turn it on to stream torrents while they download.',
        on: all,
      },
      {
        id: 'media-downloads',
        name: 'Offline viewing',
        text: 'Download episodes and movies and watch them without a connection.',
        on: all,
      },
    ],
  },
  {
    id: 'novels',
    title: 'Books',
    icon: 'book',
    text: 'Web novels, light novels and books, with their own library and a calm reader.',
    features: [
      {
        id: 'novel-sources',
        name: 'Book sources',
        text: 'Add the LNReader plugin repositories you choose, then browse, search and add novels from them.',
        on: { ios: Y, android: Y, tv: N, desktop: Y },
      },
      {
        id: 'novel-reader',
        name: 'Book reader',
        text: 'Paged or scrolling text with your choice of font, size, spacing, margins and paper, sepia, night or black pages. It picks up where you left off.',
        on: { ios: Y, android: Y, tv: N, desktop: Y },
      },
      {
        id: 'novel-reader-continuous',
        name: 'Continuous reading and auto-scroll',
        text: 'Chapters run on with a divider and you can scroll up into the previous one. Auto-scroll reads hands-free in Scroll and Continuous.',
        on: { ios: Y, android: Y, tv: N, desktop: N },
        since: { ios: '0.22.24', android: '0.22.24' },
      },
      {
        id: 'novel-selection',
        name: 'Text selection and highlights',
        text: 'Select text to copy, look up, translate or share it, highlight it, or read aloud from there, with speed, voice and a sleep timer.',
        on: { ios: Y, android: Y, tv: N, desktop: N },
        since: { ios: '0.22.24', android: '0.22.24' },
      },
      {
        id: 'ebooks',
        name: 'Your own books',
        text: 'Import EPUB and PDF books and read them next to your novels.',
        on: { ios: Y, android: Y, tv: N, desktop: Y },
      },
      {
        id: 'book-servers',
        name: 'Book servers',
        text: 'Connect an OPDS catalogue such as Calibre-Web, Kavita, Komga or Standard Ebooks, and read Project Gutenberg’s public-domain books.',
        on: { ios: Y, android: Y, tv: N, desktop: Y },
      },
      {
        id: 'find-a-copy',
        name: 'Book discovery',
        text: 'Trending light novels and books, and a search that shows where you can get a copy.',
        on: { ios: Y, android: Y, tv: N, desktop: Y },
      },
      {
        id: 'novel-updates',
        name: 'New chapters',
        text: 'Your novels are checked for new chapters with the rest of your library, and chapters can be saved for offline reading.',
        on: { ios: Y, android: Y, tv: N, desktop: Y },
      },
      {
        id: 'novel-tracking',
        name: 'Book tracking',
        text: 'Track light novels on AniList, MyAnimeList, Novel Updates and NovelList, and books on Hardcover, and import your lists.',
        on: { ios: Y, android: Y, tv: N, desktop: Y },
      },
      {
        id: 'novel-sync',
        name: 'Books in backups and sync',
        text: 'Novels, reading positions and reader settings are kept in backups and synced across your devices.',
        on: { ios: Y, android: Y, tv: N, desktop: Y },
      },
    ],
  },
  {
    id: 'player',
    title: 'Player',
    icon: 'play',
    text: 'Made for binge nights.',
    features: [
      {
        id: 'subtitles',
        name: 'Subtitles',
        text: 'Built-in tracks, your own files or online search, styled the way you like.',
        on: all,
      },
      {
        id: 'translation',
        name: 'Translation',
        text: 'Translate manga and comics right into the balloons and captions, plus subtitles for anime, movies and TV, and books. Pick Online (free), On device (works offline) or your own AI key, then set the font, colours, size and capitals, or blur a page until it is translated. Serbian comes in Latin script.',
        on: { ios: Y, android: Y, tv: N, desktop: Y },
        note: 'Your own keys (OpenAI, Claude, Gemini, DeepL, OpenRouter, DeepSeek, Groq, Ollama, LM Studio or any OpenAI-compatible service) stay on your device and are never backed up or synced.',
      },
      { id: 'sub-dub', name: 'Sub or dub', text: 'Switch audio and subtitles in one tap.', on: all },
      {
        id: 'skip-intro',
        name: 'Skip intro and outro',
        text: 'Jump past openings and endings.',
        on: all,
      },
      {
        id: 'auto-next',
        name: 'Next episode and resume',
        text: 'Plays the next episode and remembers where you stopped.',
        on: all,
      },
      {
        id: 'start-fullscreen',
        name: 'Start in full screen',
        text: 'Episodes open straight into the full-screen player.',
        on: all,
      },
      {
        id: 'pip',
        name: 'Picture in picture',
        text: 'Keep watching while you do something else.',
        on: { ios: Y, android: Y, tv: N, desktop: Y },
        note: 'On the desktop app, a small always-on-top window.',
      },
      {
        id: 'sleep-timer',
        name: 'Sleep timer',
        text: 'Stop playing after a while.',
        on: mobile,
      },
      {
        id: 'gestures',
        name: 'Gestures and audio boost',
        text: 'Swipe for brightness, volume and seeking; boost quiet audio.',
        on: { ios: Y, android: Y, tv: N, desktop: N },
      },
      {
        id: 'airplay',
        name: 'AirPlay',
        text: 'Send what you’re watching to an Apple TV or another AirPlay screen.',
        on: { ios: Y, android: N, desktop: N },
      },
      {
        id: 'desktop-player',
        name: 'Audio device and media keys',
        text: 'Pick the audio output, control playback with media keys and see playback stats.',
        on: { ios: N, android: N, desktop: Y },
      },
    ],
  },
  {
    id: 'trackers',
    title: 'Trackers',
    icon: 'listCheck',
    text: 'Your progress, kept up to date where you already track it.',
    features: [
      {
        id: 'anime-manga-trackers',
        name: 'AniList, MyAnimeList, Kitsu, MangaUpdates',
        text: 'Progress and scores update as you read and watch.',
        on: all,
      },
      {
        id: 'tv-trackers',
        name: 'Trakt and Simkl',
        text: 'Track shows and movies.',
        on: all,
      },
      {
        id: 'novel-site-trackers',
        name: 'Novel Updates and NovelList',
        text: 'Track your novels on Novel Updates and NovelList. Status and chapters read sync when you finish a chapter (beta).',
        on: { ios: N, android: Y, desktop: N },
        since: { android: '0.22.24' },
      },
      {
        id: 'more-trackers',
        name: 'More trackers',
        text: 'Bangumi, Comick, Hikka, Kavita, Komga, MangaBaka and Shikimori.',
        on: { ios: N, android: Y, desktop: N },
      },
      {
        id: 'tracker-import',
        name: 'Import from a tracker',
        text: 'Build your library from your tracker lists.',
        on: all,
      },
      {
        id: 'scrobbling',
        name: 'Automatic scrobbling',
        text: 'Episodes you finish are marked as watched, and retried if you were offline.',
        on: all,
      },
    ],
  },
  {
    id: 'sync',
    title: 'Backup and sync',
    icon: 'cloud',
    text: 'Your library goes where you go.',
    features: [
      {
        id: 'backup',
        name: 'Backups',
        text: 'Automatic backups you can restore anywhere, compatible with Mihon and Aniyomi.',
        on: all,
      },
      {
        id: 'account',
        name: 'Yorin account',
        text: 'Optional. Sign in on a new device by scanning a QR code; see and remove your devices.',
        on: all,
      },
      {
        id: 'account-setup',
        name: 'Set up from your account',
        text: 'Sign in on a new device and it gets your repositories, sources, add-ons, servers and plugins too. Skip any of them on one device.',
        on: all,
      },
      {
        id: 'account-sync',
        name: 'Sync between devices',
        text: 'Library and progress stay in step across your phone, TV and computer.',
        on: all,
      },
      {
        id: 'folder-sync',
        name: 'Folder sync',
        text: 'Sync through a folder you choose, such as Dropbox or OneDrive (or iCloud Drive between Apple devices), without an account.',
        on: { ios: Y, android: Y, tv: S, desktop: Y },
      },
      {
        id: 'continue',
        name: 'Continue on another device',
        text: 'Start on one device and carry on from the same page or minute on another.',
        on: { ios: Y, android: Y, tv: S, desktop: Y },
      },
      {
        id: 'send-to-tv',
        name: 'Send to TV',
        text: 'Move your library to a TV or another phone in one go.',
        on: all,
      },
    ],
  },
  {
    id: 'app',
    title: 'The app',
    icon: 'sparkles',
    text: 'Small things that make it feel at home on each device.',
    features: [
      {
        id: 'themes',
        name: 'Themes',
        text: 'Light and dark, colour palettes and searchable settings.',
        on: all,
      },
      {
        id: 'notifications',
        name: 'Notifications',
        text: 'New chapters, new episodes and reminders.',
        on: all,
      },
      {
        id: 'updater',
        name: 'Updates itself',
        text: 'Yorin tells you when a new version is out and installs it.',
        on: all,
      },
      {
        id: 'discord-presence',
        name: 'Discord status',
        text: 'Show what you watch or read on your Discord profile, with cover and time left.',
        on: { ios: Y, android: S, tv: N, desktop: Y },
      },
      {
        id: 'contributors',
        name: 'Contributors page',
        text: 'The people who wrote code for Yorin or gave it an idea, thanked by name.',
        on: all,
      },
      {
        id: 'app-lock',
        name: 'App lock',
        text: 'Lock Yorin with a PIN, Face ID or fingerprint.',
        on: mobile,
      },
      {
        id: 'shortcuts',
        name: 'Shortcuts',
        text: 'Jump straight into the app from your home screen, quick actions or a voice assistant.',
        on: { ios: Y, android: Y, tv: N, desktop: N },
      },
      {
        id: 'widgets',
        name: 'Home-screen widgets',
        text: 'Updates and continue reading on your home screen.',
        on: { ios: N, android: Y, tv: N, desktop: N },
      },
      {
        id: 'spotlight',
        name: 'Spotlight and Handoff',
        text: 'Find titles from Spotlight search and hand them off to your other Apple devices.',
        on: { ios: Y, android: N, desktop: N },
      },
      {
        id: 'tv-app',
        name: 'TV interface',
        text: 'A home screen built for the remote.',
        on: { ios: N, android: N, tv: Y, desktop: N },
      },
      {
        id: 'desktop-shell',
        name: 'Command palette and tray',
        text: 'Find anything with Ctrl+K or ⌘K, keep Yorin in the tray and drag files in.',
        on: { ios: N, android: N, desktop: Y },
      },
      {
        id: 'deep-links',
        name: 'Open links in Yorin',
        text: 'yorin:// and tachiyomi:// links open straight in the app.',
        on: all,
      },
    ],
  },
];

/** A feature's status on one platform. */
export function statusOn(f: Feature, p: PlatformId): Status {
  const o = f.on;
  switch (p) {
    case 'ios':
      return o.ios;
    case 'android':
      return o.android;
    case 'androidTv':
      return o.tv ?? o.android;
    case 'desktop':
      return o.desktop;
  }
}

/** How many features each platform has, by status. */
export function countOn(p: PlatformId): Record<Status, number> {
  const c: Record<Status, number> = { available: 0, soon: 0, no: 0 };
  for (const a of areas) for (const f of a.features) c[statusOn(f, p)]++;
  return c;
}
