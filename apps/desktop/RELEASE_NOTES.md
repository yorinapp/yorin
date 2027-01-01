Every Discover row now has See all, with filters, and Windows no longer shows hidden check windows.

- **New · See all:** every Discover and Home row opens its full list as a poster grid that keeps loading as you scroll.
- **New · Filters:** sort, movies or shows, year or decade, and genre, depending on what the row's list supports. Anime grids also keep Season and Format.
- **Improved · In cinemas soon:** it can now be filtered by genre.
- **New · Suggestions and Recommendations:** each has its own page, from its row's See all or the title menu. From a source lists up to 300 titles as you scroll.
- **Fixed · Windows:** hidden source windows and Cloudflare checks no longer pop up.
- **Fixed · Seanime streaming extensions:** they now get the anime you're looking for, so they find episodes instead of nothing; their links no longer open a broken page, and a repository no longer shows 0 installed and 0 available.
- **Fixed · Aidoku:** a crash in a source's engine is fixed, and a source error no longer stops that source.

More wiki repository links work, Seanime TypeScript extensions run, and Mana books open in Books.

- **New · Seanime:** extensions written in TypeScript now run, for manga, streaming and torrents.
- **New · Mana books:** Mana book sources open in Books, for HTML and text chapters.
- **Improved · Repository links:** links from the community wiki that keep their list on a gh-pages branch, a versioned plugins branch or behind a repo.json now add, for Aidoku, LNReader, Mana, Paperback and Mihon repositories.
- **Improved · Seanime:** extensions get the page-reading helpers they expect.
- **Fixed · Torrent extensions:** Hayase and Seanime extensions that need AniDB episode ids now find results.
- **Fixed · Suwatte:** searches with several options work again instead of failing, and sources that need a Cloudflare check show it.
- **Fixed · Mana and Paperback:** sources that use UTC dates or answer with binary data load again.
- **Fixed · Site errors:** a site that is down is shown as down, not as blocking the app on your network.
- **Fixed · Aidoku:** pages a source passes through unchanged load again, and AVIF pages display.
- **Fixed · IReader and Tsundoku:** sources for the same site no longer mix up, and saved novels follow their source.
- **Fixed · Yorin Server:** its sources are no longer all marked 18+.

No more pop-up check windows.

- **Improved · Site checks:** the Cloudflare check window no longer opens by itself while you browse. Most checks still pass quietly; when one doesn't, the source or title page shows an Open check button.

A fix for Home after 0.1.27.

- **Fixed · Home:** the app opens again instead of showing "500 Internal Error" when Airing today or Because you liked has two shows with the same title.

More kinds of repository links, one row per source, and Suggestions on title pages.

- **New · Adding repositories:** almost every repository link now works, including folder links, project pages and app install links, with one Add screen and a pick list.
- **New · More formats:** Paperback, Mana, Suwatte, Seanime, IReader, Sora and Hayase repositories.
- **New · Kotatsu, Shosetsu, IReader and Tsundoku extensions:** they run on the built-in Yorin Server (0.1.13 or newer).
- **New · Seanime marketplaces:** keep one as a repository and add its manga, anime and torrent extensions; ones that can't run say why.
- **New · Suggestions:** title pages show titles from the same source and recommendations from AniList, MangaUpdates and MyAnimeList.
- **Improved · Sources:** one row per source with a language button. Your source languages sync with your phone.
- **Improved · Blocked sources:** a site check window opens when a source needs it, and a busy or blocking site is explained instead of showing an empty list.
- **Fixed · WebView:** Paperback and Mana sources open the right page, including for the Cloudflare check.
- **Fixed · Mana:** sources that send encrypted answers load correctly.

Steadier streaming, a calmer player, and fixes for subtitles, translation and episodes.

- **Improved · Streaming:** a stream that hiccups is retried, then rebuilt, then switched to another, and one that keeps freezing moves on by itself.
- **Improved · Slow add-ons:** add-ons get more time to answer before Yorin gives up on them.
- **Improved · Season packs:** Yorin picks the right episode from a season pack more reliably.
- **Fixed · Debrid:** links that are not cached yet are never played automatically.
- **Fixed · Switching streams:** your place is kept when the player moves to another stream.
- **Fixed · Continue with last source:** it asks before it uses a different source.
- **Fixed · Loading:** pausing while a stream loads no longer switches to another one.
- **Fixed · Source health:** a source is judged by its popular list when a saved title is gone, and an outdated failed check no longer counts against it.
- **Improved · Player:** one bottom bar and one right panel (Episodes, Audio & subs, Sources), a paused screen, clearer connecting and error screens, an Up next card, key feedback and a shortcuts sheet.
- **Improved · Switching streams:** if a stream fails, the player tries the next source one at a time, starting with your chosen source's own streams, and shows the error only when none work. Your own pick replaces a switch that is still under way.
- **Fixed · Player panel:** with the panel open, Space, K and the arrow keys move through its rows.
- **Fixed · Episodes:** a title keeps its real episode when you switch source, including sources that count from 0 or list only part of the episodes.
- **Fixed · Discover:** a title that appears twice in Because you watched or the airing schedule no longer breaks the page.
- **Improved · Translation:** with your own AI key, translations read more naturally in the target language, and words the text recognition misread are translated instead of left as they were.
- **Fixed · Subtitles:** right-to-left lines, like Arabic, keep their punctuation on the correct side.

A Translate sheet in the book reader, MangaDex covers, and server sources in Installed.

- **Improved · Translate chapter:** Translate in the book reader opens a sheet first: choose From and To, Online, On device or My AI key, then Translate. Show original brings the chapter back.
- **Fixed · Covers:** MangaDex covers from Aidoku sources load again.
- **Fixed · Installed:** Mihon extensions you install on the Yorin server are listed under Sources › Installed, with Browse, Update and Remove.
- **Fixed · Language lists:** the language lists in the translate sheets are readable on Windows and Linux.

Translation, Pin to top and a Windows sign-in that stays.

- **New · Translation:** translate subtitles in the player, chapters in the book reader, and manga and comic pages, lettered right into the balloons. Choose Online, On device (downloadable AI models, from fast to best quality, with a delete button) or My AI key (OpenAI, Claude, Gemini, DeepL or compatible). Serbian (Latin) is a target language.
- **New · Pin to top:** pin titles in your library; they stay first in every tab and sort.
- **New · Recently added:** an optional row on Home.
- **New · Update errors:** see which titles the last library update could not refresh, and Retry.
- **New · Pin and Hide sources:** from Browse, for every kind of source.
- **New · Sources in Browse:** Discover lists your installed sources for each section, pinned first; open one to browse it on its own.
- **Improved · Search by source:** search shows your library first, then one row per installed source with See all, like on the phone.
- **Improved · Categories:** Anime and Movies & TV have their own categories.
- **Improved · Books:** screens take your theme's colour.
- **Fixed · Windows:** you stay signed in after closing the app, and long saved logins, add-on links and keys are kept. Sign in once more after updating.
- **Fixed · Source lists:** a list that shares sources with another list you added now shows all of its sources.

More time for CloudStream links, and streams from your other sources, with Yorin Server 0.1.10.

- **Improved · More time to find links:** CloudStream sources get up to a minute to find links, so all-in-one extensions that check many sites no longer time out. Links found so far show after about 25 seconds, and the full list is ready the next time you open the picker.
- **Improved · Streams from your other sources:** titles from CloudStream extensions now find streams from your other sources too (Stremio add-ons, plugins), using the title's IMDb or TMDB id, or a lookup by name and year. Sources that can't be asked are left out instead of showing "Failed".
- **Improved · Built-in engine:** Yorin runs with Yorin Server 0.1.10.

Sources you can tell apart, a library with more in it, and statistics, new reader tools and Send to TV, matching the iPhone.

- **New · Sources:** a daily health check tells you which sources are slow or broken and which series are affected, with Find on another source. Pinned and Last used sections, an option to search only pinned sources, installed sources grouped by repository, and Install all.
- **New · Source icons and kinds:** Watching from, the stream picker and the player's source switch show each source's icon and a small kind badge (Aniyomi, CloudStream, Stremio or Extension), and Playing from shows where the stream comes from.
- **New · CloudStream for anime:** CloudStream extensions made for anime show up under Anime, in search and in Watching from. Switching a source keeps your progress, and Play uses the source you chose.
- **New · Your CloudStream sources:** Sources › Anime and Movies & TV show your CloudStream extensions and add-ons as tiles. Open one to browse its catalogs and search inside it; its titles load their episodes from it and show where they come from.
- **New · Seasons:** an anime source that lists one long episode list now groups it into seasons.
- **New · Search by source:** Anime and Movies & TV results appear per source as each one answers. A source that hangs is marked as failed after 25 seconds.
- **New · Library extras:** what gets updated and an update preview, release rhythm and the upcoming week, a binge queue and personal top lists, More like this, a warning when you add a duplicate, Surprise me, and stalled titles. Your personal data syncs with the phones.
- **New · Edit titles:** change a title, pick your own cover and save a scanlator filter. Edits survive refreshes, and covers sync through the folder.
- **New · Title pages:** customize the bar style, icon colour and buttons on the Manga, Anime and Movies pages, and Books pages follow the same layout. A show's Download is on the bar.
- **New · Stats and habits:** statistics, streaks, a daily goal, a reading plan, a PIN lock, Pick up again, the year in review and shareable recaps you can save or copy as a picture.
- **New · Reader:** panel by panel, page enhance, reading pace, a sleep timer, and live text: select and copy text on a manga page. The first use downloads the text model once.
- **New · Paperback and Send to TV:** restore a Paperback backup, and send your library to a TV or another phone in one go.
- **Fixed · Sources opens quickly:** the list appears right away instead of waiting for the slowest repository.

Yorin Server built in, Discord status and Import from Stremio.

- **New · Yorin Server:** Yorin now runs its own server, so you can add Mihon, Aniyomi and CloudStream repositories in Settings. This also fixes not being able to add a Mihon repository on the desktop.
- **New · Discord status:** Settings › Discord shows what you watch or read on your profile, with covers and a Get Yorin button. Thanks to Least Magician for the idea.
- **New · Import from Stremio:** bring your library, progress and add-ons over with a link code. You see what will be added first.
- **New · Contributors:** Settings › About thanks the people who wrote code for Yorin or gave it an idea.
- **Improved · Backups:** your repositories are kept in backups and come back when you restore, and CloudStream repositories and extensions are backed up too.

A glass sidebar on Windows 11 and macOS, and the close button works again on Windows.

- **New · Glass sidebar:** on Windows 11 the sidebar is see-through frosted glass (Acrylic), and on macOS it uses the system's frosted sidebar material, so your desktop shows softly through. Turn it off in Settings › Appearance › Translucent sidebar. Windows 10 and Linux keep the solid sidebar.
- **Fixed · Closing the window on Windows:** the close button closes Yorin again, instead of only working from Quit in the tray.
- **Improved · Novels is now Books:** the section is called Books everywhere. Nothing else changes.
