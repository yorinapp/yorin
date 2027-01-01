import type { SystemColor } from '$lib/ds/tokens/tokens.ts';

/**
 * Release notes for the What's new sheet, in the shape of the iOS `ReleaseNotes`: an id that is never reused
 * (what "seen" is stored against), a title, highlights with a coloured icon, and an optional showcase.
 */
export type Highlight = { icon: string; color: SystemColor; title: string; detail: string };
export type Release = {
  id: string;
  version: string;
  title: string;
  date: string;
  highlights: Highlight[];
  /** The first-install brand tour (logo, modes, keyboard) before the highlights. */
  showcase?: 'desktop';
  /** A big feature gets its own animated intro pages before the highlights (WhatsNewSheet). */
  intro?: 'accounts';
  /** A section this release adds, with its own switch under the highlights (off until turned on here or in Settings). */
  section?: 'novels';
};

export const releases: Release[] = [
  {
    id: '2027-01-desktop-0.1.31',
    version: '0.1.31',
    title: 'See all',
    date: 'January 2027',
    highlights: [
      {
        icon: 'grid',
        color: 'blue',
        title: 'See all',
        detail: 'Every Discover row opens its full list as a poster grid that keeps loading as you scroll.',
      },
      {
        icon: 'filter',
        color: 'purple',
        title: 'Filters',
        detail:
          'Sort, movies or shows, year or decade, and genre, as each list allows. Anime keeps Season and Format, and In cinemas soon filters by genre.',
      },
      {
        icon: 'refresh',
        color: 'green',
        title: 'No more pop-up windows',
        detail: 'On Windows, hidden source windows and Cloudflare checks stay hidden.',
      },
    ],
  },
  {
    id: '2026-12-desktop-0.1.30',
    version: '0.1.30',
    title: 'More sources',
    date: 'December 2026',
    highlights: [
      {
        icon: 'sparkles',
        color: 'blue',
        title: 'Seanime in TypeScript',
        detail:
          'Seanime extensions written in TypeScript now run, and torrent extensions that need episode ids find results.',
      },
      {
        icon: 'list',
        color: 'purple',
        title: 'Mana books',
        detail: 'Mana book sources open in Books, for HTML and text chapters.',
      },
      {
        icon: 'plus',
        color: 'orange',
        title: 'More repository links',
        detail:
          'More links from the community wiki add, including lists kept on a branch or behind a repo.json.',
      },
      {
        icon: 'refresh',
        color: 'green',
        title: 'Fixes',
        detail:
          'Suwatte, Mana, Paperback and Aidoku pages load again, a down site is shown as down, and IReader and Tsundoku sources no longer mix up.',
      },
    ],
  },
  {
    id: '2026-12-desktop-0.1.29',
    version: '0.1.29',
    title: 'Fewer pop-ups',
    date: 'December 2026',
    highlights: [
      {
        icon: 'shield',
        color: 'blue',
        title: 'Site checks stay out of your way',
        detail:
          'The check window no longer pops up by itself. When a site needs a check, the page shows an Open check button instead.',
      },
    ],
  },
  {
    id: '2026-12-desktop-0.1.28',
    version: '0.1.28',
    title: 'Home fix',
    date: 'December 2026',
    highlights: [
      {
        icon: 'refresh',
        color: 'green',
        title: 'Home opens again',
        detail: 'Home no longer shows a 500 error when two shows on it share a title.',
      },
    ],
  },
  {
    id: '2026-12-desktop-0.1.27',
    version: '0.1.27',
    title: 'Sources',
    date: 'December 2026',
    highlights: [
      {
        icon: 'plus',
        color: 'blue',
        title: 'Add almost any repository link',
        detail:
          'Folder links, project pages and app install links now work, with one Add screen and a list to pick from.',
      },
      {
        icon: 'list',
        color: 'purple',
        title: 'More formats',
        detail:
          'Paperback, Mana, Suwatte, Seanime, IReader, Sora and Hayase, plus Kotatsu, Shosetsu and Tsundoku on the built-in Yorin Server 0.1.13.',
      },
      {
        icon: 'language',
        color: 'orange',
        title: 'One row per source',
        detail: 'Pick its language from a button on the row. Your source languages sync with your phone.',
      },
      {
        icon: 'sparkles',
        color: 'teal',
        title: 'Suggestions',
        detail:
          'Title pages show titles from the same source and recommendations from AniList, MangaUpdates and MyAnimeList.',
      },
      {
        icon: 'refresh',
        color: 'green',
        title: 'Fixes',
        detail: 'WebView and the Cloudflare check open the right page, and Mana sources load again.',
      },
    ],
  },
  {
    id: '2026-12-desktop-0.1.26',
    version: '0.1.26',
    title: 'Steadier streaming',
    date: 'December 2026',
    highlights: [
      {
        icon: 'play',
        color: 'blue',
        title: 'A new player',
        detail:
          'One bottom bar and one right panel for Episodes, Audio & subs and Sources, with a paused screen, an Up next card and a shortcuts sheet.',
      },
      {
        icon: 'refresh',
        color: 'orange',
        title: 'Streams that keep going',
        detail:
          'A stream that hiccups is retried, rebuilt, then switched, and you keep your place. The player shows an error only when none work.',
      },
      {
        icon: 'sparkles',
        color: 'teal',
        title: 'Smarter picks',
        detail:
          'Slow add-ons get more time, season packs give the right episode, and links that are not cached yet are never played automatically.',
      },
      {
        icon: 'list',
        color: 'green',
        title: 'Episodes keep their place',
        detail: 'Switch a title to another source and it keeps the real episode and your progress.',
      },
      {
        icon: 'language',
        color: 'purple',
        title: 'Translation and subtitles',
        detail:
          'With your own AI key, translations read more naturally, and Arabic subtitle lines keep their punctuation on the right side.',
      },
    ],
  },
  {
    id: '2026-12-desktop-0.1.23',
    version: '0.1.23',
    title: 'Translate chapter',
    date: 'December 2026',
    highlights: [
      {
        icon: 'language',
        color: 'blue',
        title: 'Translate chapter',
        detail:
          'Translate in the book reader opens a sheet: choose the languages and Online, On device or My AI key, then Translate. Show original brings the chapter back.',
      },
      {
        icon: 'refresh',
        color: 'green',
        title: 'Fixes',
        detail:
          'MangaDex covers load again, Mihon extensions on the Yorin server are listed under Installed, and the translate language lists are readable on Windows.',
      },
    ],
  },
  {
    id: '2026-12-desktop-0.1.22',
    version: '0.1.22',
    title: 'Translation',
    date: 'December 2026',
    highlights: [
      {
        icon: 'language',
        color: 'blue',
        title: 'Translation',
        detail:
          'Translate subtitles in the player, chapters in the book reader, and manga and comic pages, lettered right into the balloons. Choose Online, On device (downloadable AI models, with a delete button) or your own AI key. Serbian (Latin) is a target.',
      },
      {
        icon: 'pin',
        color: 'orange',
        title: 'Pin to top',
        detail:
          'Pin titles in your library, add an optional Recently added row on Home, see Update errors with Retry, and Pin or Hide sources from Browse.',
      },
      {
        icon: 'user',
        color: 'green',
        title: 'Stay signed in on Windows',
        detail:
          'Yorin keeps your account, long saved logins, add-on links and keys after you close the app. Sign in once more after updating.',
      },
    ],
  },
  {
    id: '2026-12-desktop-0.1.21',
    version: '0.1.21',
    title: 'More time to find links',
    date: 'December 2026',
    highlights: [
      {
        icon: 'film',
        color: 'orange',
        title: 'More time to find links',
        detail:
          'CloudStream sources get up to a minute to find links, so all-in-one extensions that check many sites no longer time out. Links found so far show after about 25 seconds, and the full list is ready the next time you open the picker.',
      },
      {
        icon: 'server',
        color: 'blue',
        title: 'Streams from your other sources',
        detail:
          "Titles from CloudStream extensions now find streams from your other sources too, such as Stremio add-ons and plugins. Sources that can't be asked are left out instead of showing Failed. Yorin runs with Yorin Server 0.1.10.",
      },
    ],
  },
  {
    id: '2026-12-desktop-0.1.20',
    version: '0.1.20',
    title: 'As on the iPhone',
    date: 'December 2026',
    highlights: [
      {
        icon: 'server',
        color: 'blue',
        title: 'Sources you can tell apart',
        detail:
          'A daily health check, Pinned and Last used sections, sources grouped by repository, Install all, and an icon and kind badge (Aniyomi, CloudStream, Stremio, Extension) on each source in Watching from, the stream picker and the player, plus a Playing from line.',
      },
      {
        icon: 'film',
        color: 'purple',
        title: 'CloudStream for anime, seasons and search per source',
        detail:
          'CloudStream extensions made for anime show up under Anime and in Watching from, and you can browse an add-on from Your sources. Long episode lists group into seasons, and search shows each source as it answers.',
      },
      {
        icon: 'library',
        color: 'orange',
        title: 'A library with more in it',
        detail:
          'Release rhythm, binge queue, top lists, More like this, duplicate warnings, Surprise me, editing titles and covers, a saved scanlator filter and customizable title pages. Your personal data syncs with the phones.',
      },
      {
        icon: 'chart',
        color: 'green',
        title: 'Stats, recaps and habits',
        detail:
          'Statistics, streaks, a daily goal, a reading plan, a PIN lock, the year in review and shareable recaps.',
      },
      {
        icon: 'book',
        color: 'indigo',
        title: 'Reader tools, Paperback and Send to TV',
        detail:
          'Panel by panel, page enhance, reading pace, a sleep timer and live text to select and copy text on a page. Restore a Paperback backup, and send your library to a TV in one go.',
      },
    ],
  },
  {
    id: '2026-12-desktop-0.1.19',
    version: '0.1.19',
    title: 'Yorin Server',
    date: 'December 2026',
    highlights: [
      {
        icon: 'server',
        color: 'blue',
        title: 'Yorin Server is built in',
        detail:
          'Add Mihon, Aniyomi and CloudStream repositories in Settings. This also fixes not being able to add a Mihon repository on the desktop.',
      },
      {
        icon: 'users',
        color: 'indigo',
        title: 'Discord status',
        detail:
          'Settings › Discord shows what you watch or read on your profile, with covers and a Get Yorin button. Thanks to Least Magician for the idea.',
      },
      {
        icon: 'download',
        color: 'purple',
        title: 'Import from Stremio',
        detail:
          'Bring your library, progress and add-ons over with a link code. You see what will be added first.',
      },
      {
        icon: 'user',
        color: 'orange',
        title: 'Contributors',
        detail: 'Settings › About thanks the people who wrote code for Yorin or gave it an idea.',
      },
    ],
  },
  {
    id: '2026-12-desktop-0.1.18',
    version: '0.1.18',
    title: 'Glass',
    date: 'December 2026',
    highlights: [
      {
        icon: 'palette',
        color: 'indigo',
        title: 'A glass sidebar on Windows 11 and macOS',
        detail:
          'The sidebar is now frosted glass, so your desktop shows softly through: Acrylic on Windows 11, the system sidebar material on macOS. Turn it off in Settings › Appearance › Translucent sidebar.',
      },
      {
        icon: 'monitor',
        color: 'green',
        title: 'The close button works again on Windows',
        detail: 'Clicking the close button closes Yorin, as it should, instead of only Quit in the tray.',
      },
      {
        icon: 'novels',
        color: 'orange',
        title: 'Novels is now Books',
        detail:
          'The section is called Books everywhere: web novels, light novels, EPUBs and classics, all in one place. Nothing else changes.',
      },
    ],
  },
  {
    id: '2026-12-desktop-0.1.17',
    version: '0.1.17',
    title: 'Novels',
    date: 'December 2026',
    section: 'novels',
    highlights: [
      {
        icon: 'novels',
        color: 'orange',
        title: 'Novels: web novels, light novels and EPUB books, with a calm reader',
        detail:
          'A fourth section next to Manga, Anime and Movies & TV. Add a plugin repository in Sources › Novels, or import an EPUB, and read in a reader that keeps your place to the line: Paper, Sepia, Night and Black themes, Newsreader or Atkinson Hyperlegible, paged or scrolling. Nothing is on screen but the text until you click the middle or press Esc.',
      },
      {
        icon: 'downloads',
        color: 'blue',
        title: 'Read offline, and keep up with new chapters',
        detail:
          'Download chapters or a whole volume from a novel’s page. Chapters group by volume, with search, bookmarks and Mark previous as read, and new chapters from your library show up in Updates.',
      },
      {
        icon: 'sparkles',
        color: 'purple',
        title: 'Continue on',
        detail:
          'Home shows what you were watching or reading on your other signed-in devices, so you can pick it up here. A new switch, Show what my other devices are playing, hides the cards on a device.',
      },
      {
        icon: 'cloud',
        color: 'teal',
        title: 'Set up from your account',
        detail:
          'After you sign in, Yorin brings your repositories, sources, add-ons, servers and plugins along. Skip any row on this computer with Don’t set up here.',
      },
      {
        icon: 'layers',
        color: 'indigo',
        title: 'Sources on one page',
        detail:
          'Manga, anime, movies and TV, novels and books together. Paste any link and Yorin works out what it is; big repositories open on their own page.',
      },
      {
        icon: 'refresh',
        color: 'green',
        title: 'Library updates behave',
        detail:
          'A title’s first fetch no longer counts as new chapters, and the automatic update waits for its interval instead of running every time you open Yorin.',
      },
    ],
  },
  {
    id: '2026-12-desktop-0.1.16',
    version: '0.1.16',
    title: 'Faster with folder sync',
    date: 'December 2026',
    highlights: [
      {
        icon: 'refresh',
        color: 'orange',
        title: 'No more waiting during sync',
        detail:
          'With folder sync on, Library covers, Home, Discover and Updates could wait 20 seconds or more while a sync ran, above all on Windows. Sync now works beside the app instead of blocking it.',
      },
    ],
  },
  {
    id: '2026-12-desktop-0.1.15',
    version: '0.1.15',
    title: 'A new look, made yours',
    date: 'December 2026',
    highlights: [
      {
        icon: 'palette',
        color: 'pink',
        title: 'A new look',
        detail:
          'Rounder, more colourful screens with frosted glass and smooth transitions: a trending carousel on Home, covers that lift on hover, and a new Library, title pages, Sources and Settings. Your themes stay as they are.',
      },
      {
        icon: 'sliders',
        color: 'purple',
        title: 'Make it yours',
        detail:
          'Settings › Appearance: Flat or Tiles sections, horizontal or vertical, section counts, backdrop blur, and fine-tuning for corners, glow, animation speed, glass and font. Customize picks which filters, panels and Home rows show, in your order.',
      },
      {
        icon: 'filter',
        color: 'blue',
        title: 'Filters and richer title pages',
        detail:
          'A wide Filter, Sort and Display sheet with your sources by name, Downloaded and Tracked filters and per-tracker filters. Title pages show sharp art, scores, the next episode, studio, links and your library info, with Track right next to Read and Play.',
      },
      {
        icon: 'refresh',
        color: 'green',
        title: 'Automatic updates',
        detail:
          'Yorin downloads updates in the background and starts the new version next time you open it (Settings › General). Your settings now also travel in backups and folder sync to your other computers.',
      },
    ],
  },
  {
    id: '2026-12-desktop-0.1.14',
    version: '0.1.14',
    title: 'Tidy sources',
    date: 'December 2026',
    highlights: [
      {
        icon: 'puzzle',
        color: 'orange',
        title: 'Manage sources',
        detail:
          'Library › Sources is now one page for Manga, Anime and Movies & TV: repositories, installed sources, add-ons, plugins and servers in sections you can search and fold away. Remove anything from its row or right-click menu, or select several and remove them at once. Removing a repository can remove the sources it installed, removing a server (Suwayomi, Jellyfin, Emby or a shared folder) takes its sources with it, and titles in your library always stay.',
      },
    ],
  },
  {
    id: '2026-12-desktop-0.1.13',
    version: '0.1.13',
    title: 'Libraries your way',
    date: 'December 2026',
    highlights: [
      {
        icon: 'tag',
        color: 'pink',
        title: 'Categories for Anime and Movies & TV',
        detail:
          'Each video library has its own categories and smart categories (✨: unwatched episodes, airing, finished on a tracker, added or watched recently, downloaded). Watching, Plan to watch and the other statuses are filters above the grid. Change a title’s status and categories in one click with the tag beside In library on its page, or right-click › Move to… in the library; order or hide the status filters in Settings › Library › Categories.',
      },
      {
        icon: 'layers',
        color: 'blue',
        title: 'Lay out your categories',
        detail:
          'Settings › Library › Category layout: Tabs, Sections (every category one under the other, each folds) or Title only (just the name; switch with ← →, a two-finger swipe or the dropdown). Every category has a Show in library switch, and each library’s display menu sets the poster size, compact cards, badges (unwatched, downloaded, server, language) and sort per category.',
      },
      {
        icon: 'download',
        color: 'green',
        title: 'Import from trackers',
        detail:
          'Settings › Tracking › Import from trackers reads your lists on AniList, MyAnimeList, Kitsu, MangaUpdates, Trakt and Simkl, shows what’s there per status, and adds the titles you pick: manga from the first of your sources that has it, anime and movies & TV into their status, with your progress marked and the tracker linked. Titles already in your library are only linked, and anything not found gets a Search button.',
      },
      {
        icon: 'puzzle',
        color: 'orange',
        title: 'Aidoku sources',
        detail:
          'Add an Aidoku source list (index.min.json) in Manga › Sources › Repos, then install its sources under Extensions, the same ones Yorin runs on iPhone. They browse, search with their filters, update your library, read and download like any source, and run in a sandbox. Sources with settings get a settings button on their page.',
      },
      {
        icon: 'link',
        color: 'purple',
        title: 'Clearer repository links',
        detail:
          'Add repository now has a What can I add here? note, and a link Yorin can’t add gets a plain message saying why and what works instead, like Mihon repositories through a Suwayomi server.',
      },
    ],
  },
  {
    id: '2026-12-desktop-0.1.12',
    version: '0.1.12',
    title: 'Video plays again on Mac',
    date: 'December 2026',
    highlights: [
      {
        icon: 'play',
        color: 'green',
        title: 'Video plays again on Mac',
        detail:
          'On macOS, 0.1.11 couldn’t start any movie, show or anime (“Couldn’t play this · loading failed”). The built-in player now trusts your Mac’s certificates, so everything plays again.',
      },
    ],
  },
  {
    id: '2026-12-desktop-0.1.11',
    version: '0.1.11',
    title: 'Torrents on by default',
    date: 'December 2026',
    highlights: [
      {
        icon: 'film',
        color: 'indigo',
        title: 'A new title page',
        detail:
          'Movies and shows open on their big backdrop with the title’s logo, one row of actions (Play, Where to watch, Download, Library, Trailer) and the cast with photos and roles, plus directors and writers. Seasons are poster cards with their episode counts, Specials last; the button beside them switches to plain tabs. In the player, Episodes shows one season at a time with stills, runtimes and progress.',
      },
      {
        icon: 'play',
        color: 'pink',
        title: 'Play continues with your last source',
        detail:
          'Play now starts the episode from the source you last watched that title on, movies too, without asking. When that source doesn’t have the episode or can’t play it, Where to watch opens and says so; it never switches source behind your back. Settings › Anime, Movies & TV › When I press Play: Continue with last source, Always ask or Play the best stream. Right-click a Continue watching card for Where to watch.',
      },
      {
        icon: 'search',
        color: 'blue',
        title: 'Search like Stremio',
        detail:
          'Before you type, Search shows Popular movies, TV shows and anime, each with Show all. Results keep In your library first and every type has Show all. Searching from the Anime, Movies & TV or Manga library shows only that section’s titles. The Library results switch (on Search and in ⌘K) hides or shows your own titles.',
      },
      {
        icon: 'downloads',
        color: 'orange',
        title: 'A nicer Downloads screen',
        detail:
          'Every download shows its type (Movie, TV show, Anime, Manga) and you can filter by type. The queue shows progress, speed and time left; finished downloads are grouped per title with the cover, count and size, and open to their episodes or chapters.',
      },
      {
        icon: 'sparkles',
        color: 'purple',
        title: 'Smart categories',
        detail:
          'Manga categories that fill themselves from rules: unread count, genre, source, tracker status, publishing status, updates, last read, downloads or another category. They show as ✨ tabs after your categories; start from Binge-ready, Finished on tracker, Updated this week or Stalled. Settings › Library › Categories has them all in one place, a Show in library switch for each, and “Hide Default when smart categories cover it”.',
      },
      {
        icon: 'download',
        color: 'purple',
        title: 'Torrent streaming is on',
        detail:
          'Torrent and magnet streams from your add-ons now show for everyone, after the normal streams. The first one you pick explains what torrents mean before it starts, and nothing is ever uploaded. The next episode stays on the same add-on, and a torrent with no peers gets a retry, then the add-on’s next torrent.',
      },
      {
        icon: 'shield',
        color: 'green',
        title: 'VPN rule, if you want it',
        detail:
          'Turn on “Only when a VPN is connected” in Settings › Anime, Movies & TV › Torrent streaming, and torrents start only with a VPN and pause if it drops.',
      },
      {
        icon: 'cloud',
        color: 'teal',
        title: 'TorBox',
        detail:
          'Paste your TorBox API key in Settings › Anime, Movies & TV › Debrid, and torrents TorBox has cached play from its servers as fast “TB ⚡” streams, no peer to peer.',
      },
      {
        icon: 'layers',
        color: 'indigo',
        title: 'Your own servers and folders',
        detail:
          'Add your Jellyfin or Emby server, or a WebDAV shared folder, in Sources › Your servers & folders and watch your own movies and shows in Yorin. Jellyfin and Emby keep your progress in sync.',
      },
      {
        icon: 'server',
        color: 'purple',
        title: 'Your servers in Library',
        detail:
          'Your Jellyfin, Emby and WebDAV servers sit above your Movies & TV and Anime library, one tap from their shelves, with a filter for each server and a small badge on their posters. Picking a server in the filter shows that server’s own movies or shows for the section, loading more as you scroll, with the titles already in Yorin marked In library; if it can’t load, Open <server> takes you there.',
      },
      {
        icon: 'server',
        color: 'green',
        title: 'Suwayomi servers',
        detail:
          'Use Android extensions through your own Suwayomi server: Connect a Suwayomi server right in Manga › Sources. Its sources are listed there under the server’s name and work like any other source, in browse and in search, with your library, updates and reader; Extensions shows each server to install and update its extensions. Setup guide at yorin.app/guides/suwayomi.',
      },
      {
        icon: 'storage',
        color: 'indigo',
        title: 'Your servers next to your sources',
        detail:
          'In Anime and Movies & TV, Sources lists your Jellyfin, Emby and WebDAV servers under Your servers: one click opens the server’s library. Each part of Sources is its own step, so Back returns to the one before.',
      },
      {
        icon: 'puzzle',
        color: 'orange',
        title: 'Plugins',
        detail:
          'Add Nuvio or SkyStream plugin repositories in Sources › Plugins for more streams for movies, shows and anime. A bundle link or a GitHub repository page adds every repository it holds. Plugins are code you choose to install; they run sandboxed with network access only.',
      },
      {
        icon: 'grid',
        color: 'pink',
        title: 'A clearer Sources page',
        detail:
          'Sources opens on one card per kind of source, each saying what it is for and how it is set up: Sources, Stremio add-ons, Plugins, Your servers & folders, and Streaming setup.',
      },
      {
        icon: 'play',
        color: 'red',
        title: 'Streams as they come',
        detail:
          'Where to watch opens at once and fills in as each source, add-on and plugin answers. Play best match and Continue with your last source sit on top, and plugins are never picked for you while an add-on has a stream. A slow source can be retried. Anime gets your add-ons and plugins too, with no switch to turn on. Anime that Stremio lists under TV shows or movies now says Anime, in search too, goes to your Anime library when you add it and gets your anime sources too.',
      },
      {
        icon: 'search',
        color: 'blue',
        title: 'Find a setting finds more',
        detail: 'Search in Settings now looks inside each page: try "torrent", "subtitles" or "trackers".',
      },
      {
        icon: 'sparkles',
        color: 'pink',
        title: 'Search, downloads and subtitles, tidied up',
        detail:
          '⌘K searches your library and every source, split into Movies, TV shows, Anime and Manga, with recent searches. Download asks "Download from…" once per title, Download… on a show queues the next 5 or 10, every unwatched or every episode (or ⌘-click episodes to pick them), the subtitle panel has sections, SubtitleCat and "Load subtitle file…", and × removes a title from Continue watching. Pick your subtitle languages in Settings and the player lists only those, with the rest one click away.',
      },
    ],
  },
  {
    id: '2026-12-desktop-0.1.10',
    version: '0.1.10',
    title: 'Smarter updates, history everywhere',
    date: 'December 2026',
    highlights: [
      {
        icon: 'refresh',
        color: 'blue',
        title: 'Library updates like the phone',
        detail:
          'Updating your library now checks only the titles that are due: smart update predicts when each series releases and skips finished, unread or unstarted ones. Settings › Library has the rules, and "Update everything" still checks it all.',
      },
      {
        icon: 'user',
        color: 'indigo',
        title: 'History syncs both ways',
        detail:
          'With a Yorin account, what you read or watch on your phone shows up in History here, and the other way round.',
      },
      {
        icon: 'puzzle',
        color: 'orange',
        title: 'Find repositories',
        detail:
          'Sources › Repos links to a list of public repositories, so adding sources is one paste away.',
      },
      {
        icon: 'monitor',
        color: 'green',
        title: 'Now on Linux',
        detail: 'Yorin is out for Linux too: an AppImage that updates itself, or a .deb.',
      },
    ],
  },
  {
    id: '2026-12-desktop-0.1.9',
    version: '0.1.9',
    title: 'Your sources, your choice',
    date: 'December 2026',
    highlights: [
      {
        icon: 'puzzle',
        color: 'orange',
        title: 'Add your sources',
        detail:
          'Yorin now comes with no built-in sources. Open Sources › Repos and paste a repository URL to add one. Extensions you already have keep updating.',
      },
      {
        icon: 'users',
        color: 'indigo',
        title: 'Join the community',
        detail:
          'Settings › About has a new Community section with our Discord and GitHub. Yorin is open source, under the Apache 2.0 licence.',
      },
      {
        icon: 'monitor',
        color: 'green',
        title: 'Linux is on the way',
        detail: 'Linux builds (AppImage and .deb) are on the way, alongside Windows and macOS.',
      },
    ],
  },
  {
    id: '2026-12-desktop-0.1.8',
    version: '0.1.8',
    title: 'Your library, everywhere',
    date: 'December 2026',
    intro: 'accounts',
    highlights: [
      {
        icon: 'user',
        color: 'indigo',
        title: 'Yorin account (beta)',
        detail:
          'Settings › Yorin account: sign in with Google or Discord to back up your library and keep progress in sync with your phone, TV and other computers.',
      },
      {
        icon: 'refresh',
        color: 'green',
        title: 'Sign in with your phone',
        detail:
          'Show a QR code and approve it from Yorin on your phone. Friends: add them by code, recommend titles from any title page and see what they share.',
      },
      {
        icon: 'play',
        color: 'pink',
        title: 'Smoother watching',
        detail:
          'Windows streaming works again, opening an anime no longer freezes the app, Play goes straight to the source you picked, and you can choose the sound output.',
      },
      {
        icon: 'sparkles',
        color: 'orange',
        title: 'Tidier title pages',
        detail:
          'Anime and TV pages share the movie layout: Play, Sources and Download up top, with a clear Watching from row.',
      },
    ],
  },
  {
    id: '2026-12-desktop-0.1.2',
    version: '0.1.2',
    title: 'Pick a stream, press Play',
    date: 'December 2026',
    highlights: [
      {
        icon: 'layers',
        color: 'indigo',
        title: 'Streams like Stremio',
        detail:
          'Sources list every stream with quality, size, languages and peers, sorted by peers. The recommended one balances peers, your language and quality.',
      },
      {
        icon: 'play',
        color: 'pink',
        title: 'One-click play',
        detail:
          'Yorin remembers the release, subtitles and audio you picked for each show, and Settings has a preferred quality.',
      },
      {
        icon: 'download',
        color: 'green',
        title: 'Downloads, sync and torrents',
        detail:
          'Download chapters and episodes, sync with your phone through a folder, and opt in to torrent streaming (VPN by default).',
      },
      {
        icon: 'sparkles',
        color: 'orange',
        title: 'Nicer pages',
        detail:
          'Movie pages put Play, Sources and Download side by side, descriptions sit under the title, and More like this opens every title.',
      },
    ],
  },
  {
    id: '2026-11-desktop-m0',
    version: '0.0.1',
    title: 'Yorin, now on your desktop',
    date: 'November 2026',
    showcase: 'desktop',
    highlights: [
      {
        icon: 'layers',
        color: 'indigo',
        title: 'Three modes, one app',
        detail:
          'Manga, Anime and Movies & TV share one calm layout, each with its own colour. Switch with ⌥1–3.',
      },
      {
        icon: 'command',
        color: 'purple',
        title: 'Everything from the keyboard',
        detail: 'Press ⌘K to jump anywhere, open a title or run a command. Every list works with arrow keys.',
      },
      {
        icon: 'palette',
        color: 'pink',
        title: 'Your themes came along',
        detail:
          'All twelve palettes from the phone apps, plus Night ring, the new Yorin look. Light, dark or pure black.',
      },
      {
        icon: 'refresh',
        color: 'green',
        title: 'Updates that install themselves',
        detail: 'Yorin checks quietly in the background and asks before it restarts.',
      },
    ],
  },
];

export const latestRelease = releases[0]!;

/** Mock notes for the update sheet in dev (the real ones come from the release body). */
export const mockUpdate = {
  version: '0.0.2',
  date: '2026-12-01',
  notes: [
    'Library: drag titles onto a category in the sidebar.',
    'Command palette: recent items show first.',
    'Faster cold start on Windows.',
    'Fixes: the sidebar no longer flickers when resizing.',
  ],
  size: '14.2 MB',
};
