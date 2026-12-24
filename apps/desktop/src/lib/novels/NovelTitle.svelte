<script lang="ts">
  import { untrack } from 'svelte';
  import { checkInDownloadError, passCheck } from './challenge';
  import { goto } from '$app/navigation';
  import { api, challengeOf, errorText } from '$lib/api';
  import Button from '$lib/ds/components/Button.svelte';
  import EmptyState from '$lib/ds/components/EmptyState.svelte';
  import Icon from '$lib/ds/components/Icon.svelte';
  import IconButton from '$lib/ds/components/IconButton.svelte';
  import Poster from '$lib/ds/components/Poster.svelte';
  import CoverBackdrop from '$lib/manga/CoverBackdrop.svelte';
  import ProgressBar from '$lib/ds/components/ProgressBar.svelte';
  import SearchField from '$lib/ds/components/SearchField.svelte';
  import Skeleton from '$lib/ds/components/Skeleton.svelte';
  import type { MenuItem } from '$lib/ds/components/contextmenu.svelte';
  import { downloads } from '$lib/downloads/store.svelte';
  import ConfirmSheet from '$lib/manga/ConfirmSheet.svelte';
  import { checkItem, openMenu } from '$lib/manga/menu';
  import TrackingChips from '$lib/tracking/TrackingChips.svelte';
  import { ui } from '$lib/stores/ui.svelte';
  import { importEpubs, novelHref, readChapter, readChapterAt } from './actions';
  import { GUTENBERG_SOURCE_ID } from './api';
  import type {
    Novel,
    NovelChapter,
    NovelContentsNode,
    NovelDetails,
    NovelDetailsView,
    NovelKind,
  } from './api';
  import {
    ASSUMED_WORDS_PER_CHAPTER,
    WORDS_PER_MINUTE,
    bookLeftLabel,
    chapterLabel,
    truncate,
    continueBookChapter,
    continueChapter,
    duration,
    kindLabel,
    shortDate,
    sortChapters,
    statusLabel,
    wordsToMinutes,
  } from './format';
  import ContentsList from './ContentsList.svelte';
  import {
    filterTree,
    fromChapters,
    fromCore,
    fromOutline,
    openable,
    outlinePage,
    totalMinutes,
    type ChapterFilter,
    type ContentsNode,
  } from './contents';
  import { readPdfOutline } from './pdfDoc';
  import type { OutlineEntry } from './pdf';
  import { novelPageState, rowEntry } from './pageState';
  import { knownWords, savedWpm } from './words';
  import { novelsApi } from './index';
  import BookFilesSheet from './BookFilesSheet.svelte';
  import DetailsBlock from './DetailsBlock.svelte';
  import DetailsMatchSheet from './DetailsMatchSheet.svelte';
  import { covers } from './covers.svelte';
  import { mergeDetails, pickCover, seriesLine } from './details';
  import NovelCategoryPicker from './NovelCategoryPicker.svelte';
  import TitleBar from '$lib/titlepage/TitleBar.svelte';
  import TitlePageEditor from '$lib/titlepage/TitlePageEditor.svelte';
  import { settings } from '$lib/settings/settings.svelte';
  import {
    layoutFor,
    menuItems as titleMenuItems,
    pinned,
    shownButtons,
    visibleMenu,
    type TitleAction,
    type TitleButton,
  } from '$lib/titlepage/layout';
  import { novelStore } from './store.svelte';

  /**
   * A novel's page: a hero (the cover blurred behind it, kicker, serif title, series, one meta line, one primary
   * button, progress), then About and Contents beside the Details, Your reading and Source cards (from 1100 px wide;
   * one column below). Contents is the book's own table of contents or the web novel's chapters under their volumes.
   */
  let { id }: { id: number } = $props();

  let novel = $state<Novel | null>(null);
  let chapters = $state<NovelChapter[]>([]);
  let loading = $state(true);
  let refreshing = $state(false);
  let error = $state<{ text: string; kind: string; challenge: { host: string; url: string } | null } | null>(
    null,
  );
  let query = $state('');
  let newestFirst = $state(false);
  let chapterFilter = $state<ChapterFilter>('all');
  let list = $state<ReturnType<typeof ContentsList>>();
  let more = $state(false);
  let bookFilesOpen = $state(false);
  let bookFilesReadAfter = $state(false);
  let pickOpen = $state(false);
  let removeBookOpen = $state(false);
  let trackingOpen = $state(false);
  let trackedOn = $state(0);

  // Details from catalogs: the entry's own fields come first, the catalog only fills gaps (`details.ts`).
  let detailsView = $state<NovelDetailsView | null>(null);
  let detailsLoading = $state(true);
  let matchOpen = $state(false);
  let coverFailed = $state(false);
  let catalogCoverFailed = $state(false);
  let detailsToken = 0;

  // What the page offers comes from the entry's own url and file format (`pageState.ts`), never from its source or
  // its web/light/book tag.
  const ps = $derived(
    novel
      ? novelPageState({
          url: novel.url,
          fileFormat: novel.fileFormat,
          hasBookFiles: novel.hasBookFiles,
          chapterCount: chapters.length,
          fileMissing: novel.fileMissing,
        })
      : null,
  );
  const isBook = $derived(ps?.entry === 'book');
  // A book in a format Yorin does not read (mobi, fb2, txt, ...): it opens in another app.
  const external = $derived(ps?.reader === 'external');

  /**
   * A Project Gutenberg book that came from the account (the library row without its file): the page shows what the
   * row has and offers the download, instead of a web novel's empty chapter list.
   */
  const isGutenbergShell = (n: Novel) =>
    n.sourceId === GUTENBERG_SOURCE_ID && n.fileMissing && !n.fileFormat && !n.url.startsWith('sha256:');
  const gutenbergGone = $derived(!!novel && isGutenbergShell(novel));
  let fetching = $state(false);
  async function fetchFromGutenberg() {
    if (!novel || fetching) return;
    fetching = true;
    try {
      await novelsApi.gutenbergAdd(novel.url);
      await loadLocal();
    } catch (e) {
      ui.toast({ title: "Couldn't download the book", detail: errorText(e), tone: 'danger', icon: 'alert' });
    } finally {
      fetching = false;
    }
  }

  async function openExternal() {
    try {
      await novelsApi.openBookExternal(id);
    } catch (e) {
      fail('Could not open the file', e);
    }
  }

  async function revealFile() {
    try {
      await novelsApi.revealBook(id);
    } catch (e) {
      fail('Could not show the file', e);
    }
  }

  const offline = $derived(
    !!error && (error.kind === 'Network' || error.kind === 'Timeout') && chapters.length > 0,
  );

  /** The page's own data is local; when the core doesn't answer in this long, the page says so instead of waiting. */
  const LOAD_TIMEOUT_MS = 15_000;
  let loadFailed = $state(false);

  async function loadLocal() {
    let timer: ReturnType<typeof setTimeout> | undefined;
    try {
      const both = Promise.all([novelsApi.get(id), novelsApi.chapters(id)]);
      const late = new Promise<never>((_, reject) => {
        timer = setTimeout(
          () => reject(new Error('Yorin did not answer. Try again in a moment.')),
          LOAD_TIMEOUT_MS,
        );
      });
      const [n, c] = await Promise.race([both, late]);
      novel = n;
      chapters = c;
      loadFailed = false;
      return n;
    } catch (e) {
      // A background reload that fails keeps the page that is showing.
      if (!novel) {
        loadFailed = true;
        error = { text: errorText(e), kind: 'NotFound', challenge: null };
      }
      return null;
    } finally {
      clearTimeout(timer);
      loading = false;
    }
  }

  /** The Retry of the page that could not load. */
  async function reload() {
    loading = true;
    error = null;
    const n = await loadLocal();
    if (n && rowEntry(n) === 'web' && !gutenbergGone && (!n.initialized || chapters.length === 0))
      void refresh(true);
  }

  async function refresh(quiet = false) {
    if (!novel || refreshing) return;
    refreshing = true;
    try {
      const r = await novelsApi.refresh(id);
      novel = r.novel;
      chapters = await novelsApi.chapters(id);
      error = null;
      if (r.added > 0 && !quiet) {
        ui.toast({ title: `${r.added} new ${r.added === 1 ? 'chapter' : 'chapters'}`, tone: 'success' });
      }
    } catch (e) {
      const k = (e as { kind?: string }).kind ?? 'Source';
      error = { text: errorText(e), kind: k, challenge: challengeOf(e) };
    } finally {
      refreshing = false;
    }
  }

  /** Chapter downloads of this novel that stopped at a browser check, and the address that showed it. */
  const downloadCheck = $derived.by(() => {
    void downloads.version;
    const failed = chapters
      .map((c) => downloads.of('novel', c.id))
      .filter((d): d is NonNullable<typeof d> => !!d && d.state === 'failed');
    const withCheck = failed.find((d) => checkInDownloadError(d.error));
    return withCheck
      ? {
          url: checkInDownloadError(withCheck.error)!,
          ids: failed.filter((d) => checkInDownloadError(d.error)).map((d) => d.id),
        }
      : null;
  });
  async function solveDownloads() {
    const c = downloadCheck;
    if (!c) return;
    try {
      await passCheck(c.url);
      await downloads.resume(c.ids);
    } catch (e) {
      ui.toast({ title: 'The check window could not open', detail: errorText(e), tone: 'danger' });
    }
  }

  async function solve() {
    if (!error?.challenge) return;
    try {
      if (await passCheck(error.challenge.url)) void refresh();
    } catch (e) {
      ui.toast({ title: 'The check window could not open', detail: errorText(e), tone: 'danger' });
    }
  }

  $effect(() => {
    void id;
    void loadLocal().then((n) => {
      // A novel opened from browse has nothing yet: fetch its details and chapters now.
      if (n && rowEntry(n) === 'web' && !isGutenbergShell(n) && (!n.initialized || chapters.length === 0))
        void refresh(true);
    });
  });

  // Reload when the core changes anything (progress from the reader, downloads), without a spinner.
  let reloadTimer: ReturnType<typeof setTimeout> | undefined;
  $effect(() => {
    let off: (() => void) | undefined;
    let gone = false;
    void novelsApi
      .onChanged(() => {
        clearTimeout(reloadTimer);
        reloadTimer = setTimeout(() => void loadLocal(), 250);
      })
      .then((u) => (gone ? u() : (off = u)));
    return () => {
      gone = true;
      clearTimeout(reloadTimer);
      off?.();
    };
  });
  $effect(() => {
    void downloads.version;
    // Only a download change reloads: reading `novel` here would make every reload (which sets it) run this again.
    if (untrack(() => novel)) void untrack(() => loadLocal());
  });

  // ── Derived ───────────────────────────────────────────────────────────────────────────────────
  const cont = $derived(isBook ? continueBookChapter(chapters) : continueChapter(chapters));
  const started = $derived(
    !!cont && (cont.progress > 0 || cont.lastRead > 0 || chapters.some((c) => c.read)),
  );
  const left = $derived(
    external || novel?.fileMissing ? null : bookLeftLabel(chapters, knownWords(chapters.map((c) => c.id))),
  );
  const hasVolumes = $derived(chapters.some((c) => c.volume != null));
  const wpm = $derived(savedWpm() || WORDS_PER_MINUTE);

  // ── Contents ──────────────────────────────────────────────────────────────────────────────────
  // A book's tree comes from its file (`novel_contents`); a web novel's is its chapters under their volumes.
  let coreTree = $state<NovelContentsNode[] | null>(null);
  let contentsLoading = $state(false);
  let contentsError = $state<string | null>(null);
  let contentsToken = 0;
  async function loadContents() {
    const t = ++contentsToken;
    contentsLoading = true;
    try {
      const tree = await novelsApi.contents(id);
      if (t !== contentsToken) return;
      coreTree = tree;
      contentsError = null;
    } catch (e) {
      if (t !== contentsToken) return;
      contentsError = errorText(e);
    } finally {
      if (t === contentsToken) contentsLoading = false;
    }
  }
  // The tree follows the chapters (read marks and progress change them), without a spinner after the first load.
  $effect(() => {
    void chapters;
    const wantsToc = ps?.contents === 'toc';
    untrack(() => {
      if (wantsToc) void loadContents();
      else {
        coreTree = null;
        contentsError = null;
      }
    });
  });
  // A PDF's outline comes from the file itself (pdf.js reads it, as the reader does), once per book.
  let pdfOutline = $state<OutlineEntry[] | null>(null);
  let pdfOutlineFor = 0;
  async function loadPdfOutline(chapterId: number) {
    try {
      const o = await novelsApi.chapterOpen(chapterId);
      const entries = o.pdfUrl ? await readPdfOutline(o.pdfUrl) : [];
      if (chapterId === pdfOutlineFor) pdfOutline = entries;
    } catch {
      if (chapterId === pdfOutlineFor) pdfOutline = [];
    }
  }
  $effect(() => {
    const wants = ps?.contents === 'outline' && !novel?.fileMissing;
    const chapterId = chapters[0]?.id ?? 0;
    untrack(() => {
      if (!wants || !chapterId) {
        pdfOutline = null;
        pdfOutlineFor = 0;
      } else if (chapterId !== pdfOutlineFor) {
        pdfOutlineFor = chapterId;
        pdfOutline = null;
        void loadPdfOutline(chapterId);
      }
    });
  });
  const outlineTree = $derived(pdfOutline ? fromOutline(pdfOutline, chapters[0]?.id ?? 0) : []);
  const bookTree = $derived(coreTree ? fromCore(coreTree, wpm) : []);
  const searching = $derived(query.trim().length > 0);
  const tree = $derived<ContentsNode[]>(
    ps?.contents === 'toc'
      ? filterTree(bookTree, query)
      : fromChapters(chapters, {
          query,
          newestFirst,
          filter: offline ? 'downloaded' : chapterFilter,
        }),
  );
  const sectionCount = $derived(openable(bookTree).length);
  const bookMinutes = $derived(totalMinutes(bookTree));
  // The whole book's reading time: measured words where the reader knows them, else the assumed chapter length.
  const totalMinutesAll = $derived.by(() => {
    if (!chapters.length || external || novel?.fileMissing) return 0;
    if (ps?.contents === 'toc' && bookMinutes > 0) return bookMinutes;
    const known = knownWords(chapters.map((c) => c.id));
    return wordsToMinutes(
      chapters.reduce((n, c) => n + (known[c.id] ?? ASSUMED_WORDS_PER_CHAPTER), 0),
      wpm,
    );
  });
  const finished = $derived(chapters.length > 0 && chapters.every((c) => c.read));
  const catalogDetails = $derived<NovelDetails | null>(
    detailsView?.status === 'linked' ? detailsView.details : null,
  );
  const merged = $derived(
    novel
      ? mergeDetails(
          { description: novel.description, genres: novel.genres, coverUrl: novel.coverUrl },
          catalogDetails,
        )
      : null,
  );
  const detailsPhase = $derived<'loading' | 'linked' | 'none' | 'unlinked' | 'error'>(
    detailsLoading ? 'loading' : (detailsView?.status ?? 'none'),
  );
  const linkedKey = $derived(catalogDetails ? `${catalogDetails.catalog}:${catalogDetails.id}` : null);
  // Which cover: the source's own, or the catalog's first when the source is set to "Catalog first" (`pickCover`).
  const catalogCoverUrl = $derived(catalogDetails?.coverUrl ?? null);
  const coverShown = $derived(
    pickCover(
      novel && covers.catalogFirst(novel.sourceId) ? 'catalog' : 'source',
      !novel?.coverUrl ? 'missing' : coverFailed ? 'failed' : 'ok',
      catalogCoverUrl ? (catalogCoverFailed ? 'matchFailed' : 'match') : detailsLoading ? 'pending' : 'none',
    ),
  );
  // A source cover that hasn't arrived after a moment (a slow or dead image server can take 30 s to fail) gives way to
  // the catalog's, once there is one; it doesn't swap back.
  let entryCoverLoaded = $state(false);
  const SLOW_COVER_MS = 3000;
  $effect(() => {
    if (coverShown !== 'entry' || entryCoverLoaded || !catalogCoverUrl || catalogCoverFailed) return;
    const t = setTimeout(() => {
      if (!entryCoverLoaded) coverFailed = true;
    }, SLOW_COVER_MS);
    return () => clearTimeout(t);
  });
  const coverSrc = $derived(
    coverShown === 'catalog' ? catalogCoverUrl : coverShown === 'entry' ? (novel?.coverUrl ?? null) : null,
  );
  const synopsis = $derived(merged?.description?.trim() ?? '');
  const longSynopsis = $derived(synopsis.length > 240);
  const category = $derived(
    novel?.categoryIds.length
      ? novelStore.categories.find((c) => c.id === novel!.categoryIds[0])?.name
      : undefined,
  );
  const pageTitle = $derived(novel?.title ?? 'Book');

  // ── Details from catalogs ─────────────────────────────────────────────────────────────────────
  // One request per catalog when nothing is cached; a fresh cache asks nothing. A stale cache shows at once and is
  // refreshed behind it. Failures stay quiet: the page simply has no Details block content, with a retry.
  async function loadDetails(retry = false) {
    const t = ++detailsToken;
    detailsLoading = true;
    try {
      const v = await (retry ? novelsApi.detailsRefresh(id) : novelsApi.details(id));
      if (t !== detailsToken) return;
      detailsView = v;
      detailsLoading = false;
      if (v.stale) {
        const fresh = await novelsApi.detailsRefresh(id).catch(() => null);
        if (t === detailsToken && fresh?.status === 'linked') detailsView = fresh;
      }
    } catch {
      if (t !== detailsToken) return;
      detailsView = { status: 'error', manual: false, details: null, stale: false, message: null };
      detailsLoading = false;
    }
  }
  function detailsLinked(v: NovelDetailsView) {
    detailsToken++;
    detailsView = v;
    detailsLoading = false;
    coverFailed = false;
    catalogCoverFailed = false;
  }
  async function unlinkDetails() {
    detailsToken++;
    try {
      detailsView = await novelsApi.detailsUnlink(id);
      coverFailed = false;
    } catch (e) {
      fail("Couldn't unlink the details", e);
    }
  }
  // Loads once per novel; progress and download events reload the entry, not the catalog details.
  const detailsFor = $derived(novel?.id);
  $effect(() => {
    const n = detailsFor;
    if (n == null) return;
    untrack(() => {
      detailsView = null;
      coverFailed = false;
      catalogCoverFailed = false;
      entryCoverLoaded = false;
      void covers.load();
      void loadDetails();
    });
  });

  // ── Actions ───────────────────────────────────────────────────────────────────────────────────
  const fail = (title: string, e: unknown) => ui.toast({ title, detail: errorText(e), tone: 'danger' });

  async function addToLibrary() {
    if (!novel) return;
    try {
      await novelsApi.setFavorite(novel.id, true, []);
      novel = { ...novel, favorite: true };
      void novelStore.load();
      ui.toast({ title: 'Added to your library', detail: novel.title, tone: 'success' });
    } catch (e) {
      fail("Couldn't add it", e);
    }
  }
  async function removeFromLibrary() {
    if (!novel) return;
    try {
      await novelsApi.removeFromLibrary([novel.id]);
      novel = { ...novel, favorite: false, categoryIds: [] };
      void novelStore.load();
      ui.toast({ title: 'Removed from your library' });
    } catch (e) {
      fail("Couldn't remove it", e);
    }
  }
  async function tag(kind: NovelKind) {
    if (!novel) return;
    try {
      await novelsApi.setKind(novel.id, kind);
      novel = { ...novel, kind };
      void novelStore.load();
    } catch (e) {
      fail("Couldn't change the type", e);
    }
  }

  function libraryMenu(e: MouseEvent) {
    openMenu(e, [
      { label: 'Set categories…', icon: 'folder', run: () => (pickOpen = true) },
      { separator: true },
      { label: 'Remove from library', icon: 'trash', danger: true, run: () => void removeFromLibrary() },
    ]);
  }

  const idsOf = (list: NovelChapter[]) => list.filter((c) => !c.downloaded).map((c) => c.id);
  const unreadAfter = (from: NovelChapter | null) => {
    const sorted = sortChapters(chapters, false);
    const i = from ? sorted.findIndex((c) => c.id === from.id) : 0;
    return sorted.slice(Math.max(0, i)).filter((c) => !c.read);
  };
  async function download(list: NovelChapter[]) {
    const ids = idsOf(list);
    if (!ids.length) {
      ui.toast({ title: 'Nothing to download', detail: 'Those chapters are already on this computer.' });
      return;
    }
    const n = await downloads.enqueue('novel', ids, true);
    if (n) ui.toast({ title: `${n} ${n === 1 ? 'chapter' : 'chapters'} queued`, detail: novel?.title });
  }
  function downloadMenu(e: MouseEvent) {
    const volume = cont?.volume;
    openMenu(e, [
      ...(hasVolumes && volume != null
        ? [
            {
              label: `Download volume ${volume}`,
              icon: 'download',
              run: () => void download(chapters.filter((c) => c.volume === volume)),
            },
          ]
        : []),
      {
        label: 'Download the next 10 unread',
        icon: 'download',
        run: () => void download(unreadAfter(cont).slice(0, 10)),
      },
      { label: 'Download all unread', icon: 'download', run: () => void download(unreadAfter(null)) },
      { separator: true },
      {
        label: 'Delete downloads',
        icon: 'trash',
        danger: true,
        disabled: !chapters.some((c) => c.downloaded),
        run: () => void downloads.removeTitle('novel', id),
      },
    ]);
  }
  // ── Title page layout (Settings › Appearance › Title pages) ──
  const layout = $derived(layoutFor(settings.value.titlePages, 'books'));
  let editorOpen = $state(false);

  function share() {
    const url = novel?.webUrl;
    if (url) void navigator.clipboard?.writeText(url).then(() => ui.toast({ title: 'Link copied' }));
  }

  /** What each action does for this title; an action without a button here isn't offered. */
  const actionButtons = $derived.by(() => {
    const out: Partial<Record<TitleAction, TitleButton>> = {};
    if (!novel) return out;
    const n = novel;
    out.library = n.favorite
      ? { label: category ?? 'In library', icon: 'check', active: true, onclick: (e) => libraryMenu(e) }
      : { label: 'Add', icon: 'plus', onclick: () => void addToLibrary() };
    out.tracking = {
      label: trackedOn > 0 ? `Tracking · ${trackedOn}` : 'Track',
      icon: 'list-checks',
      active: trackedOn > 0,
      title: isBook
        ? 'Track this book on Hardcover, AniList, MyAnimeList, Novel Updates or NovelList'
        : 'Track this novel on AniList, MyAnimeList, Hardcover, Novel Updates or NovelList',
      onclick: () => (trackingOpen = true),
    };
    if (n.webUrl) {
      out.webView = {
        label: 'WebView',
        icon: 'globe',
        title: 'Open in browser',
        onclick: () => void api.openExternal(n.webUrl!),
      };
      out.share = { label: 'Share', icon: 'share', title: 'Copy the link', onclick: share };
    }
    if (ps?.updates && ps.chapterList && cont)
      out.download = {
        label: hasVolumes ? 'Download volume' : 'Download',
        icon: 'download',
        onclick: (e) => downloadMenu(e),
      };
    return out;
  });
  const offered = $derived(new Set(Object.keys(actionButtons) as TitleAction[]));
  const inBar = $derived(shownButtons(layout, offered));
  const topShare = $derived(layout.topShare && !!actionButtons.share);

  function moreMenu(e: MouseEvent) {
    if (!novel) return;
    const n = novel;
    const sep: MenuItem = { separator: true };
    const entries: Record<string, MenuItem[]> = {
      details: [
        {
          label: detailsView?.status === 'linked' ? 'Change match…' : 'Find details…',
          icon: 'search',
          run: () => (matchOpen = true),
        },
        ...(detailsView?.status === 'linked'
          ? [{ label: 'Unlink details', icon: 'close', run: () => void unlinkDetails() } as MenuItem]
          : []),
      ],
      editCategories: n.favorite
        ? [{ label: 'Set categories…', icon: 'folder', run: () => (pickOpen = true) }]
        : [],
      download:
        ps?.bookFilesAction && cont
          ? [
              {
                label: 'Download as a book file…',
                icon: 'book',
                run: () => {
                  bookFilesReadAfter = false;
                  bookFilesOpen = true;
                },
              },
            ]
          : [],
      sourceTools: [
        { label: 'Refresh', icon: 'refresh', disabled: rowEntry(n) === 'book', run: () => void refresh() },
        ...(rowEntry(n) === 'web'
          ? [
              checkItem('Web novel', n.kind === 'web', () => void tag('web')),
              checkItem('Light novel', n.kind === 'light', () => void tag('light')),
            ]
          : [
              {
                label: 'Remove book…',
                icon: 'trash',
                danger: true,
                run: () => (removeBookOpen = true),
              } as MenuItem,
            ]),
      ],
    };
    const first: MenuItem[] = pinned(inBar, layout.topShare).flatMap((a): MenuItem[] => {
      const b = actionButtons[a];
      if (!b || a === 'library') return [];
      return [{ label: b.title ?? b.label ?? a, icon: b.icon, run: () => b.onclick(e) }];
    });
    const rest = visibleMenu(
      layout,
      titleMenuItems('books').map((x) => x.id),
    ).flatMap((id) => entries[id] ?? []);
    openMenu(e, [
      ...first,
      ...(first.length ? [sep] : []),
      ...rest,
      sep,
      { label: 'Customize page…', icon: 'sliders', run: () => (editorOpen = true) },
    ]);
  }

  async function mark(list: NovelChapter[], read: boolean) {
    try {
      await novelsApi.setChaptersRead(
        list.map((c) => c.id),
        read,
      );
      await loadLocal();
      void novelStore.load();
    } catch (e) {
      fail("Couldn't update the chapters", e);
    }
  }
  async function bookmark(c: NovelChapter) {
    try {
      await novelsApi.setChaptersBookmark([c.id], !c.bookmark);
      await loadLocal();
    } catch (e) {
      fail("Couldn't bookmark it", e);
    }
  }
  async function markPrevious(c: NovelChapter) {
    try {
      await novelsApi.markPreviousRead(c.id);
      await loadLocal();
      void novelStore.load();
    } catch (e) {
      fail("Couldn't update the chapters", e);
    }
  }
  const chapterMenu = (c: NovelChapter): MenuItem[] => [
    { label: 'Read', icon: 'novels', run: () => readChapter(c.id) },
    { separator: true },
    {
      label: c.read ? 'Mark as unread' : 'Mark as read',
      icon: c.read ? 'eye-off' : 'check',
      run: () => void mark([c], !c.read),
    },
    {
      label: c.bookmark ? 'Remove bookmark' : 'Bookmark',
      icon: 'bookmark',
      run: () => void bookmark(c),
    },
    ...(isBook
      ? []
      : [
          {
            label: c.downloaded ? 'Delete download' : 'Download',
            icon: c.downloaded ? 'trash' : 'download',
            run: () =>
              c.downloaded
                ? void downloads.remove([downloads.of('novel', c.id)?.id ?? -1])
                : void download([c]),
          } as MenuItem,
        ]),
    { separator: true },
    { label: 'Mark previous as read', icon: 'check-circle', run: () => void markPrevious(c) },
  ];
  const nodeMenu = (n: ContentsNode): MenuItem[] => {
    const c = chapters.find((x) => x.id === n.chapterId);
    return c ? chapterMenu(c) : [];
  };

  const sortMenu = (e: MouseEvent) =>
    openMenu(e, [
      checkItem('Oldest first', !newestFirst, () => (newestFirst = false)),
      checkItem('Newest first', newestFirst, () => (newestFirst = true)),
      { separator: true } as MenuItem,
      checkItem('All chapters', chapterFilter === 'all', () => (chapterFilter = 'all')),
      checkItem('Unread', chapterFilter === 'unread', () => (chapterFilter = 'unread')),
      checkItem('Downloaded', chapterFilter === 'downloaded', () => (chapterFilter = 'downloaded')),
    ]);

  // ── Hero ──────────────────────────────────────────────────────────────────────────────────────
  const orderedChapters = $derived(sortChapters(chapters, false));
  const contIndex = $derived(cont ? orderedChapters.findIndex((c) => c.id === cont.id) + 1 : 0);
  const series = $derived(catalogDetails?.series ? seriesLine(catalogDetails.series) : '');
  // A book's TOC entries are chapters; only the spine fallback ("Section n") is sections.
  const spineOnly = $derived(bookTree.length > 0 && bookTree.every((n) => /^Section \d+$/.test(n.title)));
  const sectionWord = $derived(isBook && spineOnly ? 'section' : 'chapter');
  const progressLine = $derived.by(() => {
    if (!left || !started) return '';
    if (finished)
      return `Finished · ${chapters.length} ${chapters.length === 1 ? sectionWord : `${sectionWord}s`}`;
    const rest = left.label.split(' · ')[1] ?? '';
    return [`${left.percent}%`, `${sectionWord} ${contIndex} of ${chapters.length}`, rest]
      .filter(Boolean)
      .join(' · ');
  });
  const readLabel = $derived.by(() => {
    if (finished) return 'Read again';
    if (!started) return 'Start reading';
    return 'Continue';
  });
  const readName = $derived(
    cont && chapters.length > 1 && !finished
      ? ` · ${truncate(isBook ? cont.name : chapterLabel(cont, ps?.entry), 30)}`
      : '',
  );
  function readPrimary() {
    const target = finished ? orderedChapters[0] : cont;
    if (target) readChapter(target.id);
  }
  const rating = $derived(catalogDetails?.rating ?? null);
  const ratingCount = $derived(catalogDetails?.ratingCount ?? null);
  const metaParts = $derived.by(() => {
    const out: string[] = [];
    if (rating != null && rating > 0) {
      out.push(`★ ${rating.toFixed(1)}${ratingCount ? ` (${ratingCount.toLocaleString('en-US')})` : ''}`);
    }
    if (catalogDetails?.year) out.push(String(catalogDetails.year));
    if (catalogDetails?.pages) out.push(`${catalogDetails.pages.toLocaleString('en-US')} pages`);
    else if (!isBook && chapters.length) {
      out.push(`${chapters.length} ${chapters.length === 1 ? 'chapter' : 'chapters'}`);
    }
    if (ps?.badge) out.push(ps.badge);
    if (totalMinutesAll >= 1) out.push(`about ${duration(totalMinutesAll)}`);
    return out;
  });
  const genres = $derived((merged?.genres ?? novel?.genres ?? []).slice(0, 6));

  // Your reading: from what the chapters remember.
  const firstRead = $derived(
    chapters.reduce((m, c) => (c.lastRead > 0 && (m === 0 || c.lastRead < m) ? c.lastRead : m), 0),
  );
  const lastRead = $derived(chapters.reduce((m, c) => Math.max(m, c.lastRead), 0));
  const bookmarks = $derived(chapters.filter((c) => c.bookmark).length);
</script>

<svelte:head><title>{pageTitle} · Yorin</title></svelte:head>

<div class="page">
  {#if loading}
    <header class="hero" aria-busy="true">
      <div class="inner">
        <div class="cover"><Skeleton ratio="2 / 3" radius="6px 14px 14px 6px" /></div>
        <div class="info">
          <Skeleton width="150px" height="14px" />
          <Skeleton width="min(70%, 460px)" height="48px" />
          <Skeleton width="220px" height="16px" />
          <Skeleton width="min(90%, 520px)" height="16px" />
          <div class="acts">
            <Skeleton width="200px" height="44px" radius="22px" />
            <Skeleton width="130px" height="44px" radius="22px" />
          </div>
        </div>
      </div>
    </header>
    <div class="body">
      <section class="about">
        <Skeleton width="90px" height="24px" />
        <Skeleton width="100%" height="16px" />
        <Skeleton width="92%" height="16px" />
        <Skeleton width="60%" height="16px" />
      </section>
      <section class="contents">
        {#each Array.from({ length: 6 }, (_, i) => i) as i (i)}
          <div class="skrow"><Skeleton width="100%" height="40px" radius="12px" /></div>
        {/each}
      </section>
    </div>
  {:else if !novel}
    <div class="gone">
      <EmptyState
        icon="alert"
        title={loadFailed ? "This page didn't load" : "This novel isn't here"}
        message={error?.text ?? 'It may have been removed.'}
      >
        {#snippet actions()}
          {#if loadFailed}<Button variant="mode" onclick={() => void reload()}>Retry</Button>{/if}
          <Button variant={loadFailed ? 'secondary' : 'mode'} onclick={() => goto('/library')}>
            Back to the library
          </Button>
        {/snippet}
      </EmptyState>
    </div>
  {:else}
    <header class="hero">
      <div class="backdrop" aria-hidden="true"><CoverBackdrop src={coverSrc} /></div>
      <div class="topright" class:white={layout.iconColor === 'white'}>
        {#if topShare}
          <IconButton icon="share" label="Share (copy the link)" variant="glass" size="lg" onclick={share} />
        {/if}
        <IconButton icon="more" label="More" variant="glass" size="lg" onclick={moreMenu} />
      </div>
      <div class="inner">
        <div class="cover" class:book={isBook}>
          <Poster
            src={coverSrc}
            title={novel.title}
            kind="novels"
            onfail={() => {
              if (coverShown === 'entry') coverFailed = true;
              else if (coverShown === 'catalog') catalogCoverFailed = true;
            }}
            onloaded={() => {
              if (coverShown === 'entry') entryCoverLoaded = true;
            }}
          />
        </div>
        <div class="info">
          <span class="kicker">
            {kindLabel[novel.kind]}{statusLabel(novel.status) ? ` · ${statusLabel(novel.status)}` : ''}
          </span>
          <h1 class="serif" title={novel.title}>{novel.title}</h1>
          {#if series}<p class="series">{series}</p>{/if}
          {#if novel.author || metaParts.length}
            <p class="meta">
              {#if novel.author}
                <button
                  type="button"
                  class="author"
                  title="Search for {novel.author}"
                  onclick={() =>
                    void goto(`/search?q=${encodeURIComponent(novel!.author ?? '')}&scope=novels`)}
                >
                  {novel.author}
                </button>
              {/if}
              {#each metaParts as part, i (part)}
                {#if novel.author || i > 0}<span class="sep" aria-hidden="true">·</span>{/if}
                <span class="tabular">{part}</span>
              {/each}
            </p>
          {/if}
          {#if ps?.primary === 'importAgain'}
            <div class="banner" role="alert">
              <Icon name="alert" size={18} />
              <span>File missing: import it again.</span>
              <Button size="sm" variant="secondary" onclick={() => void importEpubs()}>Import a book</Button>
            </div>
          {/if}
          <div class="acts">
            {#if ps?.primary === 'openExternal'}
              <!-- Yorin cannot read this format yet: the file opens in the system's default app. -->
              <Button variant="mode" size="lg" icon="external" onclick={() => void openExternal()}>
                Open in another app
              </Button>
              <Button variant="secondary" size="lg" icon="folder" onclick={() => void revealFile()}>
                Show in folder
              </Button>
            {:else if gutenbergGone}
              <!-- The account brought the row, not the file: it comes from Project Gutenberg. -->
              <Button
                variant="mode"
                size="lg"
                icon="download"
                loading={fetching}
                onclick={() => void fetchFromGutenberg()}
              >
                Download book
              </Button>
            {:else if ps?.primary === 'bookFiles'}
              <!-- The source offers the novel only as a file: reading starts with the download. -->
              <Button
                variant="mode"
                size="lg"
                icon="download"
                onclick={() => {
                  bookFilesReadAfter = true;
                  bookFilesOpen = true;
                }}
              >
                Download &amp; read
              </Button>
            {:else}
              <Button
                variant="mode"
                size="lg"
                icon={finished ? 'refresh' : 'play'}
                disabled={!cont || ps?.primary === 'importAgain'}
                onclick={readPrimary}
              >
                {#if cont}{readLabel}{readName}{:else}No chapters yet{/if}
              </Button>
            {/if}
          </div>
          <div class="titlebar"><TitleBar {layout} buttons={actionButtons} /></div>
          {#if progressLine}
            <div class="progress">
              <div class="bar">
                <ProgressBar
                  value={(left?.percent ?? 0) / 100}
                  height={5}
                  color="var(--color-primary)"
                  label="Read {left?.percent ?? 0}%"
                />
              </div>
              <span class="pline tabular">{progressLine}</span>
            </div>
          {/if}
          <div class="tracking-chips">
            <TrackingChips
              owner="novel"
              localId={id}
              hideAdd
              bind:sheet={trackingOpen}
              bind:linked={trackedOn}
              oncaughtup={() => void loadLocal()}
            />
          </div>
        </div>
      </div>
    </header>

    <div class="body">
      {#if synopsis || genres.length}
        <section class="about" aria-label="About">
          <h2>About</h2>
          {#if synopsis}
            <p class="syn serif" class:open={more}>{synopsis}</p>
            {#if longSynopsis}
              <button type="button" class="more" aria-expanded={more} onclick={() => (more = !more)}>
                {more ? 'Less' : 'More'}
              </button>
            {/if}
          {/if}
          {#if genres.length}
            <div class="chips">
              {#each genres as g (g)}<span class="chip">{g}</span>{/each}
            </div>
          {/if}
        </section>
      {/if}

      {#if !gutenbergGone && (ps?.chapterList || (ps?.contents === 'outline' && !(pdfOutline && !pdfOutline.length)) || external || error)}
        <section class="contents" aria-label="Contents">
          <div class="c-head">
            <div class="c-title">
              <h2>{ps?.contents === 'toc' || ps?.contents === 'outline' ? 'Contents' : 'Chapters'}</h2>
              {#if ps?.contents === 'toc' && sectionCount}
                <span class="count tabular">
                  {sectionCount}
                  {sectionCount === 1 ? sectionWord : `${sectionWord}s`}{bookMinutes >= 1
                    ? ` · ${duration(bookMinutes)}`
                    : ''}
                </span>
              {:else if ps?.contents === 'chapters' && chapters.length}
                <span class="count tabular">
                  {chapters.length}
                  {chapters.length === 1 ? 'chapter' : 'chapters'}{totalMinutesAll >= 1
                    ? ` · about ${duration(totalMinutesAll)}`
                    : ''}
                </span>
              {/if}
            </div>
            {#if ps?.chapterList}
              {#if started && cont && !searching && tree.length}
                <Button variant="ghost" size="sm" icon="play" onclick={() => list?.jumpToCurrent()}>
                  Jump to current
                </Button>
              {/if}
              <div class="search">
                <SearchField
                  bind:value={query}
                  placeholder={ps.contents === 'toc' ? 'Search contents' : 'Search chapters'}
                />
              </div>
              {#if ps.contents === 'chapters'}
                <Button variant="secondary" size="sm" trailingIcon="chevron-down" onclick={sortMenu}>
                  {chapterFilter === 'all'
                    ? newestFirst
                      ? 'Newest first'
                      : 'Oldest first'
                    : chapterFilter === 'unread'
                      ? 'Unread'
                      : 'Downloaded'}
                </Button>
              {/if}
              {#if ps.updates}
                <IconButton
                  icon="refresh"
                  label="Refresh chapters"
                  size="sm"
                  class={refreshing ? 'spinning' : ''}
                  disabled={refreshing}
                  onclick={() => void refresh()}
                />
              {/if}
            {/if}
          </div>

          {#if error}
            <div class="banner err" role="alert">
              <Icon name={error.challenge ? 'shield' : 'alert'} size={18} />
              <span class="txt">{error.text}</span>
              <Button size="sm" variant="secondary" loading={refreshing} onclick={() => void refresh()}>
                Retry
              </Button>
              {#if error.challenge}
                <Button size="sm" variant="secondary" icon="globe" onclick={() => void solve()}>
                  Solve in browser
                </Button>
              {/if}
            </div>
          {/if}
          {#if downloadCheck}
            <div class="banner err" role="alert">
              <Icon name="shield" size={18} />
              <span class="txt">Chapter downloads stopped at a browser check.</span>
              <Button size="sm" variant="secondary" icon="globe" onclick={() => void solveDownloads()}>
                Pass the check
              </Button>
            </div>
          {/if}
          {#if offline}<h3 class="offline">Offline: downloaded chapters</h3>{/if}

          {#if external}
            <p class="none">
              Yorin cannot read {novel?.fileFormat ? novel.fileFormat.toUpperCase() : 'this'} files yet. Open it
              in another app.
            </p>
          {:else if ps?.contents === 'toc' && contentsError && !coreTree}
            <div class="banner err" role="alert">
              <Icon name="alert" size={18} />
              <span class="txt">The contents could not be read. {contentsError}</span>
              <Button
                size="sm"
                variant="secondary"
                loading={contentsLoading}
                onclick={() => void loadContents()}
              >
                Retry
              </Button>
            </div>
          {:else if ps?.contents === 'outline'}
            {#if pdfOutline === null}
              {#each Array.from({ length: 4 }, (_, i) => i) as i (i)}
                <div class="skrow"><Skeleton width="100%" height="40px" radius="12px" /></div>
              {/each}
            {:else}
              <ContentsList
                tree={outlineTree}
                current={null}
                label="Contents"
                onopen={(n) => {
                  if (n.chapterId == null) return;
                  const at = outlinePage(n);
                  if (at == null) readChapter(n.chapterId);
                  else readChapterAt(n.chapterId, at);
                }}
              />
            {/if}
          {:else if (ps?.contents === 'toc' && !coreTree) || (refreshing && !chapters.length && ps?.chapterList)}
            {#each Array.from({ length: 6 }, (_, i) => i) as i (i)}
              <div class="skrow"><Skeleton width="100%" height="40px" radius="12px" /></div>
            {/each}
          {:else if ps?.chapterList && !tree.length}
            <p class="none">
              {searching
                ? `Nothing matches “${query.trim()}”.`
                : ps.contents === 'toc'
                  ? 'No contents in this book.'
                  : offline || chapterFilter === 'downloaded'
                    ? 'Nothing is downloaded yet.'
                    : chapterFilter === 'unread'
                      ? 'Everything is read.'
                      : 'No chapters yet.'}
            </p>
          {:else if ps?.chapterList}
            <ContentsList
              {tree}
              current={started && cont ? cont.id : null}
              forceOpen={searching}
              bind:this={list}
              label={ps.contents === 'toc' ? 'Contents' : 'Chapters'}
              menu={nodeMenu}
              onopen={(n) => n.chapterId != null && readChapter(n.chapterId)}
            />
          {/if}
        </section>
      {/if}

      <aside class="side" aria-label="Details">
        <DetailsBlock
          phase={detailsPhase}
          {merged}
          details={catalogDetails}
          manual={detailsView?.manual ?? false}
          onfind={() => (matchOpen = true)}
          onretry={() => void loadDetails(true)}
        />

        {#if firstRead > 0}
          <section class="card" aria-label="Your reading">
            <h2>Your reading</h2>
            <dl>
              <dt>Started</dt>
              <dd>{shortDate(firstRead)}</dd>
              <dt>Last read</dt>
              <dd>{shortDate(lastRead)}</dd>
              {#if bookmarks > 0}
                <dt>Bookmarks</dt>
                <dd class="tabular">{bookmarks}</dd>
              {/if}
            </dl>
          </section>
        {/if}

        <section class="card" aria-label="Source">
          <h2>Source</h2>
          <p class="src">
            {#if isBook}{novel.sourceName && novel.sourceName !== 'Books'
                ? `${novel.sourceName}, a file on this computer`
                : 'A file on this computer'}{:else}{novel.sourceName ?? 'Plugin'}{/if}
          </p>
          <div class="src-acts">
            {#if isBook && !novel.fileMissing}
              <Button size="sm" variant="secondary" icon="folder" onclick={() => void revealFile()}>
                Show in folder
              </Button>
            {/if}
            {#if novel.webUrl}
              <Button
                size="sm"
                variant="secondary"
                icon="external"
                onclick={() => void api.openExternal(novel!.webUrl!)}
              >
                Open in browser
              </Button>
            {/if}
          </div>
        </section>
      </aside>
    </div>

    <DetailsMatchSheet
      bind:open={matchOpen}
      novelId={novel.id}
      title={novel.title}
      current={linkedKey}
      onlinked={detailsLinked}
    />
  {/if}
</div>

<TitlePageEditor bind:open={editorOpen} kind="books" />
<NovelCategoryPicker
  bind:open={pickOpen}
  title="Set categories"
  initial={novel?.categoryIds ?? []}
  onsave={(ids) => {
    if (!novel) return;
    void novelsApi
      .setCategories([novel.id], ids)
      .then(() => loadLocal())
      .then(() => novelStore.load())
      .catch((e) => fail("Couldn't save", e));
  }}
/>
{#if novel && ps?.bookFilesAction}
  <BookFilesSheet
    bind:open={bookFilesOpen}
    {novel}
    readAfter={bookFilesReadAfter}
    onreplaced={(book) => void goto(novelHref(book.id), { replaceState: true })}
  />
{/if}
<ConfirmSheet
  bind:open={removeBookOpen}
  title="Remove this book?"
  message="The book and its reading position are removed from this computer. The original file is not touched."
  confirm="Remove book"
  onconfirm={() =>
    void novelsApi
      .removeBook(id)
      .then(() => {
        void novelStore.load();
        void goto('/library');
      })
      .catch((e) => fail("Couldn't remove it", e))}
/>

<style>
  .page {
    position: relative;
    min-height: 100%;
    container: novel-title / inline-size;
  }
  .serif {
    font-family: 'Newsreader', Georgia, 'Times New Roman', serif;
  }
  .gone {
    padding: calc(var(--layout-titlebar) + 24px) var(--page-x) 72px;
  }

  /* ── Hero: the cover blurred and dimmed behind it, light text in every theme (as the anime page) ── */
  .hero {
    --hero-base: var(--color-bg);
    --color-text: #fff;
    --color-text-2: rgb(255 255 255 / 0.8);
    --color-text-3: rgb(255 255 255 / 0.6);
    --color-hairline: rgb(255 255 255 / 0.14);
    --color-separator: rgb(255 255 255 / 0.16);
    --color-hover: rgb(255 255 255 / 0.14);
    --color-fill: rgb(255 255 255 / 0.12);
    --color-fill-2: rgb(255 255 255 / 0.2);
    position: relative;
    isolation: isolate;
    padding: calc(var(--layout-titlebar) + 36px) var(--page-x) 40px;
    box-sizing: border-box;
    overflow: hidden;
    background: #0b0a1c;
    color: var(--color-text);
  }
  :global([data-theme='light']) .hero {
    --hero-base: #0b0a1c;
    border-radius: 0 0 var(--radius-xl) var(--radius-xl);
  }
  .backdrop {
    position: absolute;
    inset: -8%;
    z-index: -2;
    opacity: 0.85;
    transform: scale(1.1);
  }
  .titlebar {
    margin-top: 4px;
    --mode-accent: var(--color-primary);
  }
  .topright {
    position: absolute;
    top: calc(var(--layout-titlebar) + 8px);
    right: var(--page-x);
    display: flex;
    gap: 2px;
    padding: 2px;
    border-radius: 999px;
    background: rgb(255 255 255 / 0.16);
    box-shadow: 0 0 0 1px rgb(255 255 255 / 0.3) inset;
    z-index: 2;
    color: var(--color-accent-text);
  }
  .topright.white {
    color: var(--color-text);
  }
  .topright :global(.ib) {
    background: none;
    box-shadow: none;
    color: inherit;
  }
  .hero::after {
    content: '';
    position: absolute;
    inset: 0;
    z-index: -1;
    background:
      radial-gradient(
        900px 480px at 18% 0%,
        color-mix(in srgb, var(--color-primary) 20%, transparent),
        transparent 62%
      ),
      linear-gradient(0deg, var(--hero-base) 0%, transparent 55%),
      linear-gradient(90deg, rgb(11 10 28 / 0.66) 0%, rgb(11 10 28 / 0.38) 60%, rgb(11 10 28 / 0.5) 100%),
      linear-gradient(180deg, rgb(11 10 28 / 0.5) 0%, transparent 28%);
  }
  .inner {
    display: grid;
    grid-template-columns: clamp(150px, 15cqw, 230px) minmax(0, 1fr);
    gap: clamp(22px, 3cqw, 44px);
    align-items: end;
    max-width: var(--layout-contentMax);
    margin: 0 auto;
  }
  .cover {
    aspect-ratio: 2 / 3;
    border-radius: 6px 14px 14px 6px;
    overflow: hidden;
    box-shadow:
      inset -6px 0 0 color-mix(in srgb, var(--color-primary) 45%, #000),
      0 30px 60px -20px rgb(0 0 0 / 0.75),
      0 0 0 1px rgb(255 255 255 / 0.1);
  }
  .cover :global(.poster) {
    border-radius: 0;
  }
  .info {
    display: flex;
    flex-direction: column;
    align-items: flex-start;
    gap: 12px;
    min-width: 0;
  }
  .kicker {
    font-size: 12px;
    font-weight: 800;
    letter-spacing: 0.14em;
    text-transform: uppercase;
    color: var(--color-accent-text);
  }
  h1 {
    margin: 0;
    font-size: clamp(32px, 4.4cqw, 54px);
    font-style: italic;
    font-weight: 500;
    line-height: 1.06;
    letter-spacing: -0.01em;
    display: -webkit-box;
    -webkit-line-clamp: 2;
    line-clamp: 2;
    -webkit-box-orient: vertical;
    overflow: hidden;
    text-shadow: 0 2px 24px rgb(0 0 0 / 0.35);
  }
  .series {
    margin: -4px 0 0;
    font-size: 16px;
    font-weight: 500;
    color: var(--color-text-2);
  }
  .meta {
    margin: 0;
    display: flex;
    flex-wrap: wrap;
    align-items: center;
    gap: 4px 10px;
    font-size: 14.5px;
    font-weight: 500;
    color: var(--color-text-2);
  }
  .sep {
    color: var(--color-text-3);
  }
  .author {
    border: none;
    background: none;
    padding: 0;
    font: inherit;
    font-weight: 700;
    color: var(--color-text);
    cursor: pointer;
    border-radius: 4px;
    text-decoration: underline transparent;
    text-underline-offset: 3px;
    transition: text-decoration-color var(--dur-base);
  }
  .author:hover {
    text-decoration-color: currentColor;
  }
  .author:focus-visible {
    outline: 2px solid var(--color-focus);
    outline-offset: 2px;
  }
  .acts {
    display: flex;
    gap: 10px;
    flex-wrap: wrap;
    align-items: center;
    margin-top: 6px;
  }
  .progress {
    display: flex;
    flex-direction: column;
    gap: 8px;
    width: min(100%, 460px);
  }
  .pline {
    font-size: 13px;
    font-weight: 600;
    color: var(--color-text-2);
  }
  .tracking-chips:empty {
    display: none;
  }
  .banner {
    display: flex;
    align-items: center;
    gap: 10px;
    padding: 10px 12px 10px 14px;
    border-radius: var(--radius-lg);
    background: color-mix(in srgb, var(--sys-orange) 12%, var(--color-card));
    box-shadow: 0 0 0 0.5px color-mix(in srgb, var(--sys-orange) 35%, transparent);
    font-size: 14px;
    color: var(--color-text);
  }
  .banner.err {
    margin-bottom: 8px;
  }
  .banner .txt {
    flex: 1;
  }

  /* ── Body: About and Contents beside Details, Your reading and Source (from 1100 px) ── */
  .body {
    display: grid;
    grid-template-columns: minmax(0, 1fr);
    grid-template-areas: 'about' 'contents' 'side';
    gap: 40px 48px;
    align-items: start;
    max-width: var(--layout-contentMax);
    margin: 0 auto;
    padding: 40px var(--page-x) 72px;
    box-sizing: border-box;
  }
  @container novel-title (min-width: 1100px) {
    .body {
      grid-template-columns: minmax(0, 1fr) 340px;
      grid-template-areas: 'about side' 'contents side';
      grid-template-rows: auto 1fr;
    }
  }
  .about {
    grid-area: about;
    display: flex;
    flex-direction: column;
    align-items: flex-start;
    gap: 14px;
    min-width: 0;
  }
  .contents {
    grid-area: contents;
    display: flex;
    flex-direction: column;
    gap: 2px;
    min-width: 0;
  }
  .side {
    grid-area: side;
    display: flex;
    flex-direction: column;
    gap: 16px;
    min-width: 0;
  }
  h2 {
    margin: 0;
    font-size: 22px;
    font-weight: 600;
    letter-spacing: -0.005em;
  }
  .syn {
    margin: 0;
    max-width: 680px;
    font-size: 17px;
    line-height: 1.7;
    color: var(--color-text);
    display: -webkit-box;
    -webkit-line-clamp: 5;
    line-clamp: 5;
    -webkit-box-orient: vertical;
    overflow: hidden;
    white-space: pre-line;
  }
  .syn.open {
    display: block;
    -webkit-line-clamp: unset;
    line-clamp: unset;
  }
  .more {
    margin-top: -6px;
    border: none;
    background: none;
    padding: 0;
    font-weight: 700;
    font-size: 13px;
    color: var(--mode-text, var(--color-accent-text));
    cursor: pointer;
    border-radius: 6px;
  }
  .more:focus-visible {
    outline: 2px solid var(--color-focus);
    outline-offset: 2px;
  }
  .chips {
    display: flex;
    gap: 6px;
    flex-wrap: wrap;
  }
  .chip {
    display: inline-flex;
    align-items: center;
    height: 28px;
    padding: 0 12px;
    border-radius: var(--radius-pill);
    background: var(--color-fill);
    box-shadow: 0 0 0 1px var(--color-hairline);
    font-size: 12.5px;
    font-weight: 600;
    color: var(--color-text-2);
  }

  .c-head {
    display: flex;
    align-items: center;
    gap: 10px;
    flex-wrap: wrap;
    margin-bottom: 10px;
  }
  .c-title {
    flex: 1;
    min-width: 160px;
    display: flex;
    align-items: baseline;
    gap: 12px;
    flex-wrap: wrap;
  }
  .count {
    font-size: 13px;
    font-weight: 600;
    color: var(--color-text-2);
  }
  .search {
    width: 220px;
  }
  .offline {
    margin: 4px 0 8px;
    font-size: 13px;
    font-weight: 700;
    color: var(--color-text-2);
  }
  .none {
    margin: 0;
    padding: 20px 4px;
    color: var(--color-text-2);
  }
  .skrow {
    padding: 3px 0;
  }

  .card {
    display: flex;
    flex-direction: column;
    gap: 10px;
    padding: 18px 20px;
    border-radius: var(--radius-lg, 14px);
    background: var(--color-fill);
    box-shadow: 0 0 0 1px var(--color-hairline);
  }
  .card h2 {
    font-size: 16px;
  }
  .card dl {
    margin: 0;
    display: grid;
    grid-template-columns: max-content 1fr;
    gap: 6px 18px;
    font-size: 14px;
  }
  .card dt {
    color: var(--color-text-2);
    font-weight: 600;
  }
  .card dd {
    margin: 0;
  }
  .src {
    margin: 0;
    font-size: 14px;
    color: var(--color-text);
  }
  .src-acts {
    display: flex;
    gap: 8px;
    flex-wrap: wrap;
  }
  .src-acts:empty {
    display: none;
  }

  /* One column and a narrower window: the cover sits above the title. */
  @container novel-title (max-width: 640px) {
    .inner {
      grid-template-columns: minmax(0, 1fr);
      align-items: start;
    }
    .cover {
      width: 150px;
    }
  }
  :global(.spinning .yorin-icon) {
    animation: nt-spin 0.9s linear infinite;
  }
  @keyframes nt-spin {
    to {
      transform: rotate(360deg);
    }
  }
</style>
