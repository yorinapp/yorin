<script lang="ts">
  import { passCheck } from './challenge';
  import { onDestroy, onMount, tick, untrack } from 'svelte';
  import { fade } from 'svelte/transition';
  import { goto } from '$app/navigation';
  import { api, challengeOf, errorText } from '$lib/api';
  import Button from '$lib/ds/components/Button.svelte';
  import Icon from '$lib/ds/components/Icon.svelte';
  import { menuState, type MenuItem } from '$lib/ds/components/contextmenu.svelte';
  import { reducedMotion } from '$lib/ds/components/motion';
  import { keys } from '$lib/keys/scopes.svelte';
  import ConfirmSheet from '$lib/manga/ConfirmSheet.svelte';
  import { isMac, isTauri } from '$lib/platform';
  import { settings } from '$lib/settings/settings.svelte';
  import { ui } from '$lib/stores/ui.svelte';
  import BookTranslateBar from '$lib/translation/BookTranslateBar.svelte';
  import BookPopover from '$lib/translation/BookPopover.svelte';
  import { BookTranslation } from '$lib/translation/books.svelte';
  import { annotationStore, type Annotation } from './annotations';
  import type { NovelChapter, NovelChapterOpen, NovelContentsNode } from './api';
  import { BookSearch, type ChapterHits, type Hit } from './bookSearch';
  import { fromChapters, fromCore } from './contents';
  import { chapterOpening } from './opening';
  import ReaderEndCard from './ReaderEndCard.svelte';
  import ReaderKeysSheet from './ReaderKeysSheet.svelte';
  import ReaderSearch from './ReaderSearch.svelte';
  import ReaderSheet from './ReaderSheet.svelte';
  import Scrubber from './Scrubber.svelte';
  import { fromBook, segments, ticks, toBook } from './scrub';
  import {
    bookProgression,
    chapterLabel,
    chapterLeftLabel,
    countWords,
    duration,
    SpeedMeter,
    ASSUMED_WORDS_PER_CHAPTER,
  } from './format';
  import { knownWords, rememberWords, rememberWpm, savedWpm } from './words';
  import {
    ReaderFrame,
    fontFacesFor,
    inlineReaderDoc,
    readerSettings,
    type ReaderLocator,
    type ReaderMessage,
    type VoiceInfo,
  } from './frame';
  import { novelsApi } from './index';
  import { applyNovelPrefs, effectiveTheme, novelRanges, themeColours, type NovelPrefs } from './prefs';
  import PdfView from './PdfView.svelte';
  import ReaderSettingsPanel from './ReaderSettingsPanel.svelte';

  /**
   * The Novels reader, outside the shell: it hosts the shared reader (`shared/novel-reader`) in a frame and owns
   * everything around it. While reading nothing shows but the text and a thin progress line; a click in the middle,
   * Esc, or the mouse at the top or bottom edge shows the chrome. Positions are saved (debounced) with
   * `novel_save_position`; reaching the end marks the chapter read and opens the next.
   */
  let {
    chapterId: initialId,
    startPage = null,
    onchapter,
  }: { chapterId: number; startPage?: number | null; onchapter?: (id: number) => void } = $props();

  let frameEl = $state<HTMLIFrameElement>();
  let frameSrc = $state<string | undefined>();
  let frameDoc = $state<string | undefined>();
  let frame: ReaderFrame | null = null;
  let offFrame: (() => void) | undefined;

  let open = $state<NovelChapterOpen | null>(null);

  // ── Translate chapter (docs/translation-engine.md) ───────────────────────────────────────────
  let lastOpen: Record<string, unknown> | null = null;
  const bookTr = new BookTranslation({
    show: (html) => {
      if (!frame || !lastOpen || !open) return;
      const here = lastPos?.locator;
      frame.send({ ...lastOpen, html: html ?? open.html, locator: here ?? lastOpen.locator });
    },
    toast: (t) => ui.toast(t),
  });
  /** Translate opens the sheet (From ⇄ To, how to translate); it starts from there. */
  let translateOpen = $state(false);
  function translateChapter() {
    if (!open || pdf) return;
    translateOpen = !translateOpen;
  }
  async function startTranslation() {
    if (!open) return;
    if (bookTr.active) await bookTr.off();
    void bookTr.start({
      chapterKey: open.chapterKey,
      html: open.html,
      progression: () => lastPos?.locator.progression ?? 0,
    });
  }
  /** The chapter when the book is a PDF: pdf.js draws it in `PdfView` instead of the frame. */
  let pdf = $state<NovelChapterOpen | null>(null);
  let pdfView = $state<PdfView>();
  let loading = $state(true);
  let error = $state<{ text: string; challenge: { host: string; url: string } | null } | null>(null);
  let chrome = $state(false);
  let panel = $state(false);
  let fullscreen = $state(false);
  let progression = $state(0);
  let words = $state(ASSUMED_WORDS_PER_CHAPTER);
  let linkAsk = $state<string | null>(null);
  let linkOpen = $state(false);
  /** The left sheet (contents, bookmarks, highlights), the search panel, the shortcuts list and the end-of-book card. */
  let sheet = $state(false);
  let sheetTab = $state<'contents' | 'bookmarks' | 'highlights'>('contents');
  let searchOpen = $state(false);
  let keysOpen = $state(false);
  let endOpen = $state(false);
  let bookmarked = $state(false);
  /** The novel's chapters (the scrubber, the contents, the search scope) and the pace measured for each. */
  let chapters = $state<NovelChapter[]>([]);
  let chaptersFor = 0;
  let wordsById = $state<Record<number, number>>({});
  let annots = $state<Annotation[]>([]);

  const prefs = $derived(settings.value.novels);
  const dark = $derived(settings.scheme === 'dark');
  const themeId = $derived(effectiveTheme(prefs, dark));
  const look = $derived(themeColours(prefs, themeId));
  const meter = new SpeedMeter();
  /** What the reader measured in this chapter (position messages), shown in the status line. */
  let page = $state(0);
  let pages = $state(0);
  /** The reader's estimate of the whole book's pages (its layout, the chapters' words). */
  let bookPage = $state(0);
  let bookPages = $state(0);
  let wordsPerPage = $state(0);
  let minutesLeft = $state(0);
  let readerWpm = 0;
  let wroteWpm = 0;
  const leftLabel = $derived(chapterLeftLabel(progression, words, readerWpm || meter.wpm));
  const isBook = $derived(open?.kind === 'book');
  let coreTree = $state<NovelContentsNode[] | null>(null);
  const contentsTree = $derived(
    isBook && coreTree
      ? fromCore(coreTree, readerWpm || savedWpm() || undefined)
      : fromChapters(
          chapters.map((c) => ({ ...c })),
          {},
        ),
  );
  const pageOf = (n: number, of: number) => `${guessed ? '~' : ''}Page ${n} of ${of}`;
  /** The line under the scrubber: where you are and how long is left. */
  const positionLine = $derived(
    open
      ? isBook && open.total > 1
        ? `${bookPage > 0 ? `${pageOf(bookPage, bookPages)} · ` : ''}${chapterLabel(open.chapter, open.kind)} · ${leftLabel}`
        : bookPage > 0
          ? `${pageOf(bookPage, bookPages)} · ${leftLabel}`
          : leftLabel
      : '',
  );
  /** A downloaded or imported book reads as one whole: its percent is the book's, not the spine item's. */
  const wholeBook = $derived(open?.kind === 'book' && open.total > 1);
  const bookPercent = $derived(
    wholeBook && open ? bookProgression(open.index, open.total, progression) : progression,
  );
  const statusText = $derived(
    prefs.status === 'percent'
      ? `${Math.round(bookPercent * 100)}%`
      : prefs.status === 'page'
        ? pages > 0
          ? `Page ${page + 1} of ${pages}${wholeBook && open ? ` · Section ${open.index} of ${open.total}` : ''}`
          : ''
        : prefs.status === 'timeLeft'
          ? minutesLeft < 1
            ? 'Under a minute left'
            : `${duration(minutesLeft)} left`
          : '',
  );
  let now = $state(new Date());
  const clock = $derived(now.toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' }));

  // Auto-scroll (or auto page turns) runs in the reader at the stored speed; `autoRun` is only the host's start/stop.
  let autoRun = $state(false);
  // Read aloud: the reader speaks with the web view's speechSynthesis (`engine: 'web'`) and reports back.
  let tts = $state<'stopped' | 'playing' | 'paused'>('stopped');
  let voices = $state<VoiceInfo[]>([]);
  /** Read aloud was on when a chapter ended: speak the next one from its start. */
  let ttsContinue = false;
  const title = $derived(open ? `${open.novelTitle} · ${chapterLabel(open.chapter, open.kind)}` : 'Book');
  const dur = (ms: number) => (reducedMotion() ? 0 : ms);

  // ── Saving ────────────────────────────────────────────────────────────────────────────────────
  type Pos = ReaderMessage & { type: 'position' };
  let lastPos: Pos | null = null;
  let lastPosAt = 0;
  let activeMs = 0;
  let reachedEnd = false;
  let saveTimer: ReturnType<typeof setTimeout> | undefined;
  let lastSavedAt = 0;

  async function flush(markRead = false) {
    clearTimeout(saveTimer);
    saveTimer = undefined;
    const cur = open;
    const pos = lastPos;
    if (!cur || !pos) return;
    const ms = activeMs;
    activeMs = 0;
    lastSavedAt = Date.now();
    try {
      await novelsApi.savePosition(
        cur.chapter.id,
        JSON.stringify(pos.locator),
        pos.locator.progression,
        markRead || reachedEnd,
        ms,
      );
    } catch (e) {
      console.warn('novel position:', errorText(e));
    }
  }
  function scheduleSave() {
    if (saveTimer) return;
    const wait = Math.max(300, 2000 - (Date.now() - lastSavedAt));
    saveTimer = setTimeout(() => void flush(), wait);
  }

  function onPosition(m: Pos) {
    const now = Date.now();
    if (lastPos && lastPosAt) {
      const gap = now - lastPosAt;
      // A pause longer than 45 s was not reading.
      if (gap < 45_000) {
        activeMs += gap;
        meter.add(Math.max(0, m.locator.progression - lastPos.locator.progression) * words, gap);
      }
    }
    lastPosAt = now;
    lastPos = m;
    progression = m.locator.progression;
    page = m.page;
    pages = m.pages;
    bookPage = m.bookPage ?? 0;
    bookPages = m.bookPages ?? 0;
    wordsPerPage = m.wordsPerPage ?? 0;
    minutesLeft = m.minutesLeft ?? 0;
    if (m.wpm) {
      readerWpm = m.wpm;
      if (Math.abs(m.wpm - wroteWpm) >= 5) {
        wroteWpm = m.wpm;
        rememberWpm(m.wpm);
      }
    }
    bookmarked = !!m.bookmarked;
    // The last page (or the last block on a scrolled view) counts as read.
    const atEnd = m.pages > 0 && m.page >= m.pages - 1;
    if (atEnd && !reachedEnd) {
      reachedEnd = true;
      void flush(true);
      return;
    }
    scheduleSave();
  }

  // ── Opening chapters ──────────────────────────────────────────────────────────────────────────
  let sendToken = 0;
  let lastFont = '';
  const fontKey = () => `${prefs.font}|${prefs.customFontName}`;
  /** The reader's whole settings message for the current prefs, the saved pace and the auto-scroll state. */
  const currentSettings = () =>
    readerSettings(prefs, dark, !settings.value.motion, {
      wpm: untrack(savedWpm),
      autoScroll: autoRun ? prefs.autoScroll : 0,
      kind: open?.kind === 'book' ? 'book' : 'web',
    });

  async function ensureFrame(o: NovelChapterOpen) {
    if (frame) return;
    if (isTauri) frameSrc = o.readerUrl;
    else frameDoc = await inlineReaderDoc();
    await tick();
    if (!frameEl) return;
    frame = new ReaderFrame(frameEl);
    offFrame = frame.on(onMessage);
    await frame.ready;
  }

  type LoadOpts = {
    atEnd?: boolean;
    /** Open here instead of at the saved position. */
    locator?: ReaderLocator | null;
    /** Open at the start, whatever was saved ("Read again"). */
    fresh?: boolean;
    /** Open at this place in the chapter, 0..1 (the scrubber). */
    progression?: number;
    /** Mark this search once the chapter is open (a result of another chapter). */
    near?: { block: number; offset: number };
  };

  async function load(id: number, opts: LoadOpts = {}) {
    const token = ++sendToken;
    await flush();
    loading = true;
    error = null;
    endOpen = false;
    try {
      const o = await novelsApi.chapterOpen(id);
      if (token !== sendToken) return;
      if (o.format === 'pdf') {
        pdf = o;
        open = o;
        lastPos = null;
        onchapter?.(o.chapter.id);
        loading = false;
        return;
      }
      pdf = null;
      await ensureFrame(o);
      if (token !== sendToken || !frame) return;
      open = o;
      await loadChapters(o.novelId);
      if (token !== sendToken) return;
      searcher.seed(o.chapter.id, o.html, o.baseUrl);
      words = Math.max(50, countWords(o.html)) || ASSUMED_WORDS_PER_CHAPTER;
      if (o.html) rememberWords(o.chapter.id, words);
      lastPos = null;
      lastPosAt = 0;
      reachedEnd = false;
      progression = o.chapter.progress;
      bookmarked = false;
      let locator: unknown = null;
      try {
        locator = o.locator ? JSON.parse(o.locator) : null;
      } catch {
        locator = null;
      }
      if (opts.locator) locator = opts.locator;
      if (opts.fresh || opts.progression !== undefined) locator = null;
      const opening = chapterOpening(o.chapter.name, o.chapter.number, o.kind);
      const upcoming = o.nextId ? chapters.find((c) => c.id === o.nextId) : undefined;
      lastFont = fontKey();
      page = 0;
      pages = 0;
      minutesLeft = 0;
      const openMsg = {
        type: 'open',
        html: o.html,
        baseUrl: o.baseUrl ?? undefined,
        chapter: o.chapterKey,
        title: opening.title,
        kicker: opening.kicker || undefined,
        chapters: bookWordList.words.length ? bookWordList.words : undefined,
        chapterIndex: bookWordList.index >= 0 ? bookWordList.index : undefined,
        chaptersEstimated: bookWordList.estimated || undefined,
        book: o.kind === 'book' ? o.novelTitle : undefined,
        locator: opts.atEnd ? null : locator,
        css: o.css || undefined,
        next: o.nextId
          ? {
              title: upcoming ? chapterLabel(upcoming, o.kind) : 'Next chapter',
              detail: upcoming ? minutesOf(upcoming.id) : undefined,
            }
          : null,
        settings: {
          ...currentSettings(),
          fontFaces: await fontFacesFor(prefs.font, prefs.customFontName),
        },
      };
      lastOpen = openMsg;
      frame.send(openMsg);
      if (bookTr.active) {
        bookTr.reset();
        void bookTr.start(
          {
            chapterKey: o.chapterKey,
            html: o.html,
            progression: () => opts.progression ?? lastPos?.locator.progression ?? 0,
          },
          bookTr.view,
        );
      } else bookTr.reset();
      if (opts.atEnd) frame.send({ type: 'goto', progression: 1 });
      else if (opts.progression !== undefined) frame.send({ type: 'goto', progression: opts.progression });
      frame.send({ type: 'tts', action: 'voices' });
      sendAnnotations();
      if (searchOpen && BookSearch.valid(query)) {
        frame.send({ type: 'search', query: query.trim(), near: opts.near });
      }
      if (ttsContinue) {
        ttsContinue = false;
        frame.send({ type: 'tts', action: 'speakFrom', id: 0, engine: 'web' });
      }
      onchapter?.(o.chapter.id);
      loading = false;
      focusHost();
    } catch (e) {
      if (token !== sendToken) return;
      error = { text: errorText(e), challenge: challengeOf(e) };
      loading = false;
      chrome = true;
    }
  }

  async function solve() {
    if (!error?.challenge) return;
    try {
      if (await passCheck(error.challenge.url)) void load(open?.chapter.id ?? initialId);
    } catch (e) {
      ui.toast({ title: 'The check window could not open', detail: errorText(e), tone: 'danger' });
    }
  }

  async function step(dir: 1 | -1, atEnd = false) {
    const id = dir === 1 ? open?.nextId : open?.previousId;
    if (!id) {
      if (dir === 1 && open?.kind === 'book') {
        endOpen = true;
        return;
      }
      ui.toast({ title: dir === 1 ? 'You’ve reached the latest chapter' : 'This is the first chapter' });
      if (dir === 1 && !chrome) chrome = true;
      return;
    }
    await load(id, { atEnd });
  }

  // ── The novel around the open chapter: chapters, scrubber, annotations ───────────────────────────
  const idOfUrl = (url: string) => chapters.find((c) => c.url === url)?.id ?? 0;
  async function loadChapters(novelId: number) {
    if (chaptersFor === novelId) {
      wordsById = knownWords(chapters.map((c) => c.id));
      return;
    }
    chaptersFor = novelId;
    coreTree = null;
    const contentsLoaded = novelsApi
      .contents(novelId)
      .then((t) => chaptersFor === novelId && (coreTree = t))
      .catch(() => {});
    try {
      const list = await novelsApi.chapters(novelId);
      if (chaptersFor !== novelId) return;
      chapters = list;
      wordsById = knownWords(list.map((c) => c.id));
      await contentsLoaded;
    } catch {
      chapters = [];
    }
    try {
      const list = await annotationStore.list(novelId, idOfUrl);
      if (chaptersFor === novelId) {
        annots = list;
        sendAnnotations();
      }
    } catch {
      annots = [];
    }
  }

  const avgWords = $derived.by(() => {
    const known = Object.values(wordsById);
    return known.length ? known.reduce((a, b) => a + b, 0) / known.length : ASSUMED_WORDS_PER_CHAPTER;
  });
  const segs = $derived(
    segments(
      chapters.map((c) => ({ id: c.id, name: chapterLabel(c, open?.kind ?? 'web') })),
      (id) => wordsById[id],
      avgWords,
    ),
  );
  /** Words in every chapter, for the reader's book page numbers: the core's counts for a book, else what was measured. */
  const coreWords = $derived.by(() => {
    const m: Record<number, number> = {};
    const walk = (nodes: NovelContentsNode[]) => {
      for (const n of nodes) {
        if (n.chapterId != null && n.words > 0) m[n.chapterId] = (m[n.chapterId] ?? 0) + n.words;
        walk(n.children);
      }
    };
    if (coreTree) walk(coreTree);
    return m;
  });
  const bookWordList = $derived.by(() => {
    let estimated = false;
    const words = chapters.map((c) => {
      const w = Math.max(coreWords[c.id] ?? 0, wordsById[c.id] ?? 0);
      if (w > 0) return w;
      estimated = true;
      return Math.round(avgWords);
    });
    return { words, index: open ? chapters.findIndex((c) => c.id === open!.chapter.id) : -1, estimated };
  });
  /** The numbers are guessed: a web novel, or a chapter whose length is not known. */
  const guessed = $derived(!isBook || bookWordList.estimated);
  const bookTicks = $derived(isBook && segs.length > 1 ? ticks(segs) : []);
  const scrubValue = $derived(
    isBook && open && segs.length ? toBook(segs, open.chapter.id, progression) : progression,
  );
  const minutesOf = (id: number) =>
    duration(Math.max(1, Math.round((wordsById[id] ?? avgWords) / (readerWpm || savedWpm() || 230))));

  function scrubTip(v: number): string {
    const pct = `${Math.round(v * 100)}%`;
    if (!isBook) return `${pct} of this chapter`;
    const at = fromBook(segs, v);
    if (!at) return pct;
    // "p. 142 · Chapter 5: The Bell" from the reader's words per page (the percent while that is not known yet).
    const total = bookWordList.words.reduce((a, b) => a + b, 0) || 1;
    if (wordsPerPage > 0 && bookPages > 0)
      return `${guessed ? '~' : ''}p. ${Math.min(bookPages, Math.floor((v * total) / wordsPerPage) + 1)} · ${at.segment.name}`;
    return `${at.segment.name} · ${pct}`;
  }
  function scrubTo(v: number) {
    if (!isBook || !segs.length) {
      frame?.send({ type: 'goto', progression: v });
      return;
    }
    const at = fromBook(segs, v);
    if (!at) return;
    if (at.segment.id === open?.chapter.id) frame?.send({ type: 'goto', progression: at.inChapter });
    else void load(at.segment.id, { progression: at.inChapter });
  }

  const asIn = (a: Annotation) => ({
    id: a.id,
    kind: a.kind,
    locator: a.locator,
    color: a.color,
    text: a.text,
    note: a.note,
  });
  function sendAnnotations() {
    if (!frame || !open) return;
    const id = open.chapter.id;
    frame.send({ type: 'annotations', items: annots.filter((a) => a.chapterId === id).map(asIn) });
  }
  async function refreshAnnotations() {
    if (!open) return;
    annots = await annotationStore.list(open.novelId, idOfUrl);
    sendAnnotations();
  }
  async function onAnnotate(m: ReaderMessage & { type: 'annotate' }) {
    if (!open) return;
    try {
      if (m.action === 'add' && m.locator) {
        await annotationStore.add({
          novelId: open.novelId,
          chapterId: open.chapter.id,
          chapterUrl: open.chapter.url,
          kind: 'highlight',
          locator: m.locator,
          text: m.text ?? '',
          color: m.color,
          note: m.note,
        });
      } else if (m.action === 'update' && typeof m.id === 'number') {
        await annotationStore.update(m.id, { color: m.color, note: m.note });
      } else if (m.action === 'remove' && typeof m.id === 'number') {
        await annotationStore.remove(m.id);
      }
      await refreshAnnotations();
    } catch (e) {
      ui.toast({ title: 'That could not be saved', detail: errorText(e), tone: 'danger' });
    }
  }
  async function onBookmark(m: ReaderMessage & { type: 'bookmark' }) {
    if (!open) return;
    try {
      if (m.action === 'add' && m.locator) {
        await annotationStore.add({
          novelId: open.novelId,
          chapterId: open.chapter.id,
          chapterUrl: open.chapter.url,
          kind: 'bookmark',
          locator: m.locator,
          text: m.text ?? '',
        });
        ui.toast({ title: 'Bookmark added' });
      } else if (m.action === 'remove' && typeof m.id === 'number') {
        await annotationStore.remove(m.id);
      }
      await refreshAnnotations();
    } catch (e) {
      ui.toast({ title: 'That could not be saved', detail: errorText(e), tone: 'danger' });
    }
  }
  async function deleteAnnotation(id: number) {
    await annotationStore.remove(id);
    await refreshAnnotations();
  }
  /** Open a chapter at a saved place (a bookmark or highlight, or the top of a chapter from the contents). */
  function openAt(chapterId: number, locator: ReaderLocator | null) {
    sheet = false;
    if (chapterId === open?.chapter.id) {
      if (locator) frame?.send({ type: 'goto', locator });
      return;
    }
    void load(chapterId, { locator, fresh: !locator ? true : undefined });
  }
  const toggleBookmark = () => {
    if (!pdf) frame?.send({ type: 'toggleBookmark' });
  };

  // ── Search in the book ────────────────────────────────────────────────────────────────────────
  const searcher = new BookSearch(async (id) => {
    const o = await novelsApi.chapterOpen(id);
    return { html: o.html, baseUrl: o.baseUrl };
  });
  let query = $state('');
  let results = $state<ChapterHits[]>([]);
  let searching = $state(false);
  let sDone = $state(0);
  let sTotal = $state(0);
  let sFailed = $state(0);
  let matchCount = $state(0);
  let matchAt = $state(-1);
  let searchRun = 0;
  let searchTimer: ReturnType<typeof setTimeout> | undefined;
  const searchScope = $derived(
    isBook
      ? `Searching every chapter of ${open?.novelTitle ?? 'the book'}.`
      : `Searching the ${chapters.filter((c) => c.downloaded).length} downloaded chapters and the open one. Download more to search them too.`,
  );

  async function runSearch() {
    const q = query.trim();
    const run = ++searchRun;
    results = [];
    sFailed = 0;
    if (!open || !BookSearch.valid(q)) {
      searcher.cancel();
      searching = false;
      matchCount = 0;
      matchAt = -1;
      frame?.send({ type: 'search', query: '' });
      return;
    }
    frame?.send({ type: 'search', query: q });
    const list = BookSearch.scope(
      chapters.map((c) => ({ id: c.id, name: chapterLabel(c, open!.kind), downloaded: c.downloaded })),
      open.kind === 'book',
      open.chapter.id,
    );
    searching = true;
    sDone = 0;
    sTotal = list.length;
    const failed = await searcher.run(list, q, (r, done, total) => {
      if (run !== searchRun) return;
      if (r) results = [...results, r];
      sDone = done;
      sTotal = total;
    });
    if (run !== searchRun) return;
    sFailed = failed;
    searching = false;
  }

  $effect(() => {
    const q = query;
    const on = searchOpen;
    clearTimeout(searchTimer);
    if (!on) {
      untrack(() => {
        searchRun++;
        searcher.cancel();
        searching = false;
        results = [];
        matchCount = 0;
        matchAt = -1;
        frame?.send({ type: 'search', query: '' });
      });
      return;
    }
    void q;
    searchTimer = setTimeout(() => untrack(() => void runSearch()), 220);
    return () => clearTimeout(searchTimer);
  });

  const orderOf = (id: number) => chapters.findIndex((c) => c.id === id);
  function pickHit(chapterId: number, hit: Hit) {
    const near = { block: hit.block, offset: hit.start };
    if (chapterId === open?.chapter.id) {
      frame?.send({ type: 'search', query: query.trim(), near });
      return;
    }
    void load(chapterId, {
      locator: { chapter: String(chapterId), block: hit.block, offset: hit.start, progression: 0 },
      near,
    });
  }
  /** Next or previous match: in this chapter, then in the next chapter that has one. */
  function stepSearch(dir: 1 | -1) {
    const here = open?.chapter.id ?? 0;
    const edge = dir === 1 ? matchAt >= matchCount - 1 : matchAt <= 0;
    if (matchCount > 0 && !edge) {
      frame?.send({ type: 'searchStep', dir });
      return;
    }
    const other = results.filter((r) => r.chapterId !== here);
    if (other.length === 0) {
      if (matchCount > 0) frame?.send({ type: 'searchStep', dir });
      return;
    }
    const at = orderOf(here);
    const ahead =
      dir === 1
        ? other.find((r) => orderOf(r.chapterId) > at)
        : [...other].reverse().find((r) => orderOf(r.chapterId) < at);
    const target = ahead ?? (dir === 1 ? other[0]! : other[other.length - 1]!);
    pickHit(target.chapterId, dir === 1 ? target.hits[0]! : target.hits[target.hits.length - 1]!);
  }

  // ── Panels and chrome ─────────────────────────────────────────────────────────────────────────
  function showSheet(tab: typeof sheetTab) {
    searchOpen = false;
    panel = false;
    if (sheet && sheetTab === tab) sheet = false;
    else {
      sheetTab = tab;
      sheet = true;
    }
  }
  function toggleSearch() {
    if (pdf) return;
    sheet = false;
    panel = false;
    searchOpen = !searchOpen;
  }
  function toggleSettings() {
    if (pdf) return;
    sheet = false;
    searchOpen = false;
    panel = !panel;
  }
  const anyLayer = $derived(sheet || searchOpen || panel || keysOpen || endOpen);

  function moreMenu(e: MouseEvent) {
    const r = (e.currentTarget as HTMLElement).getBoundingClientRect();
    const items: MenuItem[] = [
      {
        label: tts === 'stopped' ? 'Read aloud' : 'Stop reading aloud',
        icon: 'headphones',
        shortcut: 'R',
        run: () => (tts === 'stopped' ? readAloud() : stopAloud()),
      },
      {
        label: autoRun
          ? 'Stop auto-' + (prefs.mode === 'paged' ? 'page' : 'scroll')
          : 'Start auto-' + (prefs.mode === 'paged' ? 'page' : 'scroll'),
        icon: autoRun ? 'pause' : 'play',
        run: toggleAuto,
      },
      {
        label: fullscreen ? 'Leave full screen' : 'Full screen',
        icon: 'maximize',
        shortcut: 'F',
        run: () => void toggleFullscreen(),
      },
      {
        label: 'Translate chapter…',
        icon: 'language',
        shortcut: isMac ? '⌘T' : 'Ctrl+T',
        run: translateChapter,
      },
      { separator: true },
      { label: 'Book details', icon: 'info', run: details },
      { label: 'Keyboard shortcuts', icon: 'keyboard', shortcut: '?', run: () => (keysOpen = true) },
    ];
    menuState.show(items, r.right - 220, r.bottom + 6);
  }

  // The bars hide again a few seconds after the last move over them, unless a panel is open.
  let hideTimer: ReturnType<typeof setTimeout> | undefined;
  function wake() {
    clearTimeout(hideTimer);
    if (!chrome || anyLayer || error) return;
    hideTimer = setTimeout(() => {
      if (!anyLayer && !menuState.open) chrome = false;
    }, 4500);
  }
  $effect(() => {
    void chrome;
    void anyLayer;
    wake();
    return () => clearTimeout(hideTimer);
  });

  async function markFinished() {
    if (!chapters.length || !open) return;
    await novelsApi.setChaptersRead(
      chapters.map((c) => c.id),
      true,
    );
    chapters = chapters.map((c) => ({ ...c, read: true }));
  }
  function readAgain() {
    endOpen = false;
    const first = chapters[0];
    if (first) void load(first.id, { fresh: true });
  }
  function details() {
    void flush().then(() => void goto(open ? `/novel/${open.novelId}` : '/'));
  }

  // ── Messages from the reader ──────────────────────────────────────────────────────────────────
  function onMessage(m: ReaderMessage) {
    switch (m.type) {
      case 'position':
        onPosition(m);
        break;
      case 'tapCentre':
        toggleChrome();
        focusHost();
        break;
      case 'chapterEnd':
        reachedEnd = true;
        void flush(true).then(() => step(1));
        break;
      case 'chapterStart':
        void step(-1, true);
        break;
      case 'searchResult':
        matchCount = m.count;
        matchAt = m.current;
        break;
      case 'annotate':
        void onAnnotate(m);
        break;
      case 'bookmark':
        void onBookmark(m);
        break;
      case 'readAloudHere':
        tts = 'playing';
        frame?.send({ type: 'tts', action: 'speakFrom', id: m.id, engine: 'web' });
        break;
      case 'ttsVoices':
        voices = m.voices;
        break;
      case 'ttsState':
        if (m.state === 'error') {
          ui.toast({ title: 'Read aloud isn’t available', detail: m.error, tone: 'danger' });
          tts = 'stopped';
        } else if (!(ttsContinue && m.state === 'stopped')) tts = m.state;
        break;
      case 'ttsChapterEnd':
        if (!open?.nextId) {
          tts = 'stopped';
          ui.toast({ title: 'Read aloud finished the last chapter' });
        } else {
          ttsContinue = true;
          reachedEnd = true;
          void flush(true).then(() => step(1));
        }
        break;
      case 'linkTapped':
        if (m.external && /^https?:\/\//i.test(m.href)) {
          linkAsk = m.href;
          linkOpen = true;
        }
        break;
    }
  }

  /** The frame is cross-origin inside the app: keys reach it only while it has focus, so keep focus on the page. */
  function focusHost() {
    if (frameEl && document.activeElement === frameEl) frameEl.blur();
  }

  function toggleChrome() {
    if (panel) panel = false;
    else if (!searchOpen && !sheet) chrome = !chrome;
  }

  // ── Keys ──────────────────────────────────────────────────────────────────────────────────────
  const set = (patch: Partial<NovelPrefs>) =>
    settings.set('novels', applyNovelPrefs(settings.value.novels, patch));

  function readAloud() {
    if (pdf || !frame) return;
    if (tts === 'playing') frame.send({ type: 'tts', action: 'pause' });
    else if (tts === 'paused') frame.send({ type: 'tts', action: 'resume' });
    else {
      tts = 'playing';
      frame.send({ type: 'tts', action: 'speakFrom', engine: 'web' });
    }
  }
  function stopAloud() {
    frame?.send({ type: 'tts', action: 'stop' });
    tts = 'stopped';
    ttsContinue = false;
  }
  /** Starts auto-scroll at a gentle speed when none is set; stops it when running. */
  function toggleAuto() {
    if (autoRun) autoRun = false;
    else {
      if (prefs.autoScroll === 0) set({ autoScroll: 3 });
      autoRun = true;
    }
  }
  const size = (d: number) =>
    pdf
      ? pdfView?.zoomBy(d > 0 ? 1 : -1)
      : set({
          fontSize: Math.min(novelRanges.fontSize[1], Math.max(novelRanges.fontSize[0], prefs.fontSize + d)),
        });
  const turn = (dir: 'next' | 'prev') => (pdf ? pdfView?.turn(dir) : frame?.send({ type: dir }));
  /** Arrow up and down: scroll a zoomed PDF page, else turn like the other keys. */
  const nudge = (dir: 'next' | 'prev') => (pdf ? pdfView?.scrollOrTurn(dir) : turn(dir));

  async function toggleFullscreen() {
    if (!isTauri) {
      if (document.fullscreenElement) await document.exitFullscreen();
      else await document.documentElement.requestFullscreen().catch(() => {});
      fullscreen = !!document.fullscreenElement;
      return;
    }
    const { getCurrentWindow } = await import('@tauri-apps/api/window');
    const w = getCurrentWindow();
    fullscreen = !(await w.isFullscreen());
    await w.setFullscreen(fullscreen);
  }

  function leave() {
    void flush().then(() => {
      if (fullscreen) void toggleFullscreen();
      if (history.length > 1) history.back();
      else void goto(open ? `/novel/${open.novelId}` : '/');
    });
  }

  /** Esc closes the top layer (a popup in the page, a panel), and only then the controls. */
  function escape() {
    if (linkOpen || keysOpen) return;
    if (endOpen) endOpen = false;
    else if (searchOpen) searchOpen = false;
    else if (sheet) sheet = false;
    else if (panel) panel = false;
    else if (pdf && pdfView?.closeTop()) return;
    else {
      frame?.send({ type: 'closePopups' });
      chrome = !chrome;
    }
  }

  onMount(() => {
    void load(initialId);
    const pop = keys.push('novel-reader', [
      { combo: 'ArrowRight', run: () => turn('next'), label: 'Next page' },
      { combo: 'ArrowLeft', run: () => turn('prev'), label: 'Previous page' },
      { combo: 'ArrowDown', run: () => nudge('next') },
      { combo: 'ArrowUp', run: () => nudge('prev') },
      { combo: 'Home', run: () => pdfView?.first() },
      { combo: 'End', run: () => pdfView?.last() },
      { combo: 'W', run: () => pdfView?.setFit('width'), label: 'PDF: fit width' },
      { combo: 'P', run: () => pdfView?.setFit('page') },
      { combo: '0', run: () => pdfView?.setFit('page'), label: 'PDF: fit page' },
      { combo: 'PageDown', run: () => turn('next') },
      { combo: 'PageUp', run: () => turn('prev') },
      { combo: 'Space', run: () => turn('next'), label: 'Next page' },
      { combo: 'Shift+Space', run: () => turn('prev') },
      { combo: 'Shift+ArrowRight', run: () => void step(1) },
      { combo: 'Shift+ArrowLeft', run: () => void step(-1) },
      { combo: ']', run: () => void step(1), label: 'Next chapter' },
      { combo: '[', run: () => void step(-1), label: 'Previous chapter' },
      { combo: 'T', run: () => (pdf ? pdfView?.toggleContents() : showSheet('contents')), label: 'Contents' },
      { combo: 'B', run: toggleBookmark, label: 'Bookmark this page' },
      { combo: 'Mod+T', run: translateChapter, label: 'Translate chapter' },
      {
        combo: 'Mod+F',
        run: () => (pdf ? pdfView?.toggleSearch() : toggleSearch()),
        label: 'Search in the book',
        inInputs: true,
      },
      {
        combo: 'Mod+G',
        run: () => (pdf ? pdfView?.stepFind(1) : searchOpen && stepSearch(1)),
        label: 'Next match',
      },
      {
        combo: 'Shift+Mod+G',
        run: () => (pdf ? pdfView?.stepFind(-1) : searchOpen && stepSearch(-1)),
        label: 'Previous match',
      },
      {
        combo: 'A',
        run: () => (pdf ? pdfView?.toggleSettings() : toggleSettings()),
        label: 'Reading settings',
      },
      { combo: 'S', run: () => (pdf ? pdfView?.toggleSettings() : toggleSettings()) },
      { combo: 'R', run: readAloud, label: 'Read aloud' },
      { combo: '+', run: () => size(1), label: 'Larger text' },
      { combo: '=', run: () => size(1) },
      { combo: '-', run: () => size(-1), label: 'Smaller text' },
      { combo: 'F', run: () => void toggleFullscreen(), label: 'Full screen' },
      { combo: '?', run: () => (keysOpen = true), label: 'Keyboard shortcuts' },
      { combo: 'Escape', run: escape, label: 'Close the top panel, then the controls', inInputs: true },
    ]);
    const tick30 = setInterval(() => (now = new Date()), 30_000);
    const hide = () => void flush();
    const blur = () => setTimeout(focusHost, 0);
    const vis = () => document.visibilityState === 'hidden' && void flush();
    const fs = () => (fullscreen = !!document.fullscreenElement || (isTauri && fullscreen));
    window.addEventListener('pagehide', hide);
    window.addEventListener('blur', blur);
    document.addEventListener('visibilitychange', vis);
    document.addEventListener('fullscreenchange', fs);
    return () => {
      pop();
      clearInterval(tick30);
      window.removeEventListener('pagehide', hide);
      window.removeEventListener('blur', blur);
      document.removeEventListener('visibilitychange', vis);
      document.removeEventListener('fullscreenchange', fs);
    };
  });

  onDestroy(() => {
    if (tts !== 'stopped') frame?.send({ type: 'tts', action: 'stop' });
    void flush();
    bookTr.stop();
    void bookTr.cancel();
    offFrame?.();
    frame?.destroy();
    if (fullscreen && isTauri) void toggleFullscreen();
  });

  // The look follows the settings (and the app's light or dark) while reading.
  $effect(() => {
    const p = prefs;
    void dark;
    void autoRun;
    void settings.value.motion;
    if (!frame || !open) return;
    const msg = currentSettings();
    if (fontKey() !== lastFont) {
      lastFont = fontKey();
      void fontFacesFor(p.font, p.customFontName).then((fontFaces) =>
        frame?.send({ type: 'settings', settings: { ...msg, fontFaces } }),
      );
    } else frame.send({ type: 'settings', settings: msg });
  });

  // A font was imported or replaced under the same name: send its file again.
  onMount(() => {
    const again = () =>
      void fontFacesFor(prefs.font, prefs.customFontName).then((fontFaces) =>
        frame?.send({ type: 'settings', settings: { ...currentSettings(), fontFaces } }),
      );
    window.addEventListener('novel-font-changed', again);
    return () => window.removeEventListener('novel-font-changed', again);
  });

  // Edge hover: the frame swallows mouse moves, so thin strips over its top and bottom edge wake the chrome.
  const edge = () => {
    if (!chrome) chrome = true;
  };
</script>

<svelte:head><title>{title} · Yorin</title></svelte:head>

<div class="reader" style:--bg={look.bg} style:--ink={look.fg} data-theme-name={themeId}>
  {#if frameSrc || frameDoc}
    <iframe
      bind:this={frameEl}
      title="Chapter text"
      class="frame"
      class:hidden={loading || !!error}
      src={frameSrc}
      srcdoc={frameDoc}
      allow="fullscreen"
    ></iframe>
  {/if}

  {#if pdf}
    {#key pdf.chapter.id}
      <PdfView
        bind:this={pdfView}
        open={pdf}
        {chrome}
        title={pdf.novelTitle}
        {startPage}
        ontoggle={toggleChrome}
        onleave={leave}
      />
    {/key}
  {/if}

  {#if loading && !error}
    <div class="state" aria-live="polite">
      <span class="spin"><Icon name="refresh" size={22} /></span>
      <p>Opening the chapter…</p>
    </div>
  {/if}
  {#if error}
    <div class="state" role="alert">
      <Icon name="alert" size={26} />
      <p>{error.text}</p>
      <div class="acts">
        <Button variant="mode" onclick={() => void load(open?.chapter.id ?? initialId)}>Retry</Button>
        {#if error.challenge}
          <Button variant="secondary" icon="globe" onclick={() => void solve()}>Solve in browser</Button>
        {/if}
        <Button variant="ghost" onclick={leave}>Back</Button>
      </div>
    </div>
  {/if}

  {#if !chrome && open && !error && !pdf && prefs.mode === 'scroll'}
    <div class="status" aria-hidden="true" transition:fade={{ duration: dur(150) }}>
      {#if prefs.header}<p class="head">{open.chapter.name}</p>{/if}
      {#if prefs.status !== 'none'}
        <span class="thin"><span class="fill" style:width="{bookPercent * 100}%"></span></span>
      {/if}
      {#if statusText || prefs.clock}
        <p class="foot tabular">
          <span>{statusText}</span>
          {#if prefs.clock}<span>{clock}</span>{/if}
        </p>
      {/if}
    </div>
  {/if}

  <div class="edge top" aria-hidden="true" onmouseenter={edge}></div>
  <div class="edge bottom" aria-hidden="true" onmouseenter={edge}></div>

  {#if chrome && !pdf}
    <!-- svelte-ignore a11y_no_static_element_interactions -->
    <header
      class="bar top-bar"
      class:mac={isMac}
      data-tauri-drag-region
      transition:fade={{ duration: dur(150) }}
      onpointermove={wake}
    >
      <button type="button" class="ib" aria-label="Back to the book" onclick={leave}>
        <Icon name="back" size={20} stroke={2} />
      </button>
      <h1 class="ttl" data-tauri-drag-region>{title}</h1>
      <div class="icons" role="toolbar" aria-label="Reader tools">
        <button
          type="button"
          class="ib"
          aria-label="Contents, bookmarks and highlights"
          aria-pressed={sheet}
          title="Contents (T)"
          onclick={() => showSheet('contents')}
        >
          <Icon name="list" size={19} stroke={2} />
        </button>
        <button
          type="button"
          class="ib"
          aria-label="Search in the book"
          aria-pressed={searchOpen}
          title="Search ({isMac ? '⌘' : 'Ctrl+'}F)"
          onclick={toggleSearch}
        >
          <Icon name="search" size={19} stroke={2} />
        </button>
        <button
          type="button"
          class="ib mark"
          class:on={bookmarked}
          aria-label={bookmarked ? 'Remove the bookmark from this page' : 'Bookmark this page'}
          aria-pressed={bookmarked}
          title="Bookmark (B)"
          onclick={toggleBookmark}
        >
          <Icon name="bookmark" size={19} stroke={2} fill={bookmarked} />
        </button>
        <button
          type="button"
          class="ib aa"
          aria-label="Reading settings"
          aria-expanded={panel}
          title="Reading settings (A)"
          onclick={toggleSettings}
        >
          Aa
        </button>
        <button type="button" class="ib" aria-label="More" title="More" onclick={moreMenu}>
          <Icon name="more" size={19} stroke={2} />
        </button>
      </div>
    </header>
    <footer class="bar bottom-bar" transition:fade={{ duration: dur(150) }} onpointermove={wake}>
      <div class="nav">
        <button
          type="button"
          class="ib"
          disabled={!open?.previousId}
          aria-label="Previous chapter"
          title="Previous chapter ([)"
          onclick={() => void step(-1)}
        >
          <Icon name="back" size={18} stroke={2.2} />
        </button>
        <Scrubber
          value={scrubValue}
          ticks={bookTicks}
          label={isBook ? 'Position in the book' : 'Position in the chapter'}
          tip={scrubTip}
          oncommit={scrubTo}
        />
        <button
          type="button"
          class="ib"
          disabled={!open?.nextId}
          aria-label="Next chapter"
          title="Next chapter (])"
          onclick={() => void step(1)}
        >
          <Icon name="forward" size={18} stroke={2.2} />
        </button>
      </div>
      {#if autoRun}
        <div class="tools">
          <div class="group" role="group" aria-label="Auto-scroll">
            <button type="button" class="ib wide" aria-label="Stop auto-scroll" onclick={toggleAuto}>
              <Icon name="pause" size={16} stroke={2.2} />
              Auto-{prefs.mode === 'paged' ? 'page' : 'scroll'}
            </button>
            {#if prefs.mode === 'paged'}
              <button
                type="button"
                class="ib"
                aria-label="Turn pages faster"
                onclick={() => set({ autoPageSeconds: prefs.autoPageSeconds - 5 })}
              >
                <Icon name="minus" size={14} stroke={2.4} />
              </button>
              <span class="val tabular" aria-live="polite">{prefs.autoPageSeconds} s</span>
              <button
                type="button"
                class="ib"
                aria-label="Turn pages slower"
                onclick={() => set({ autoPageSeconds: prefs.autoPageSeconds + 5 })}
              >
                <Icon name="plus" size={14} stroke={2.4} />
              </button>
            {:else}
              <button
                type="button"
                class="ib"
                aria-label="Scroll slower"
                onclick={() => set({ autoScroll: Math.max(1, prefs.autoScroll - 1) })}
              >
                <Icon name="minus" size={14} stroke={2.4} />
              </button>
              <span class="val tabular" aria-live="polite">{prefs.autoScroll}</span>
              <button
                type="button"
                class="ib"
                aria-label="Scroll faster"
                onclick={() => set({ autoScroll: prefs.autoScroll + 1 })}
              >
                <Icon name="plus" size={14} stroke={2.4} />
              </button>
            {/if}
          </div>
        </div>
      {/if}
      {#if tts !== 'stopped' && !pdf}{@render aloudPlayer(true)}{/if}
      <p class="left tabular">{positionLine}</p>
    </footer>
  {/if}

  {#if tts !== 'stopped' && !pdf && !chrome}
    {@render aloudPlayer(false)}
  {/if}

  {#if sheet && !pdf && open}
    <ReaderSheet
      bind:tab={sheetTab}
      {chapters}
      tree={contentsTree}
      kind={open.kind}
      currentId={open.chapter.id}
      annotations={annots}
      onopen={openAt}
      ondelete={(id) => void deleteAnnotation(id)}
      onclose={() => (sheet = false)}
    />
  {/if}
  {#if !pdf}
    <BookTranslateBar job={bookTr} />
    <BookPopover
      bind:open={translateOpen}
      active={bookTr.active}
      onstart={() => void startTranslation()}
      onstop={() => void bookTr.off()}
    />
  {/if}
  {#if searchOpen && !pdf}
    <ReaderSearch
      bind:query
      {results}
      {searching}
      done={sDone}
      total={sTotal}
      failed={sFailed}
      scope={searchScope}
      current={matchAt}
      count={matchCount}
      openId={open?.chapter.id ?? null}
      onstep={stepSearch}
      onpick={pickHit}
      onclose={() => (searchOpen = false)}
    />
  {/if}
  {#if panel && !pdf}<ReaderSettingsPanel {voices} onclose={() => (panel = false)} />{/if}

  {#if endOpen && open}
    <ReaderEndCard
      novelId={open.novelId}
      title={open.novelTitle}
      finished={chapters.length > 0 && chapters.every((c) => c.read)}
      onfinish={markFinished}
      onagain={readAgain}
      onback={leave}
      onclose={() => (endOpen = false)}
    />
  {/if}
  <ReaderKeysSheet bind:open={keysOpen} pdf={!!pdf} />
</div>

<ConfirmSheet
  bind:open={linkOpen}
  title="Open this link?"
  message={linkAsk ? `${linkAsk} opens in your browser.` : ''}
  confirm="Open in browser"
  danger={false}
  onconfirm={() => linkAsk && void api.openExternal(linkAsk)}
/>

{#snippet aloudPlayer(inBar: boolean)}
  <div
    class="aloud"
    class:inbar={inBar}
    role="group"
    aria-label="Read aloud"
    transition:fade={{ duration: dur(150) }}
  >
    <button
      type="button"
      class="ib"
      aria-label={tts === 'playing' ? 'Pause reading aloud' : 'Resume reading aloud'}
      onclick={readAloud}
    >
      <Icon name={tts === 'playing' ? 'pause' : 'play'} size={18} stroke={2.2} />
    </button>
    <button type="button" class="ib" aria-label="Stop reading aloud" onclick={stopAloud}>
      <Icon name="square" size={16} stroke={2.2} />
    </button>
    <span class="rate">
      <button
        type="button"
        class="ib sm"
        aria-label="Speak slower"
        disabled={prefs.ttsRate <= novelRanges.ttsRate[0]}
        onclick={() => set({ ttsRate: prefs.ttsRate - 0.1 })}
      >
        <Icon name="minus" size={14} stroke={2.4} />
      </button>
      <output class="tabular" aria-live="polite">{prefs.ttsRate.toFixed(1)}×</output>
      <button
        type="button"
        class="ib sm"
        aria-label="Speak faster"
        disabled={prefs.ttsRate >= novelRanges.ttsRate[1]}
        onclick={() => set({ ttsRate: prefs.ttsRate + 0.1 })}
      >
        <Icon name="plus" size={14} stroke={2.4} />
      </button>
    </span>
    {#if voices.length}
      <select
        aria-label="Voice"
        value={prefs.ttsVoice}
        onchange={(e) => set({ ttsVoice: e.currentTarget.value })}
      >
        <option value="">Default voice</option>
        {#each voices as v (v.id)}<option value={v.id}>{v.name}</option>{/each}
      </select>
    {/if}
  </div>
{/snippet}

<style>
  .reader {
    position: fixed;
    inset: 0;
    background: var(--bg);
    color: var(--ink);
    overflow: hidden;
  }
  .frame {
    position: absolute;
    inset: 0;
    width: 100%;
    height: 100%;
    border: 0;
    background: var(--bg);
  }
  .frame.hidden {
    visibility: hidden;
  }
  .state {
    position: absolute;
    inset: 0;
    display: flex;
    flex-direction: column;
    align-items: center;
    justify-content: center;
    gap: 12px;
    padding: 24px;
    text-align: center;
  }
  .state p {
    max-width: 420px;
    font: 500 17px/1.5 var(--font-sans);
    opacity: 0.8;
  }
  .acts {
    display: flex;
    gap: 8px;
    flex-wrap: wrap;
    justify-content: center;
  }
  .spin {
    display: grid;
    animation: spin 1s linear infinite;
    opacity: 0.6;
  }
  @keyframes spin {
    to {
      transform: rotate(360deg);
    }
  }
  .status {
    position: absolute;
    inset: 0;
    pointer-events: none;
    font-family: var(--font-sans);
  }
  .head {
    position: absolute;
    top: 6px;
    left: 16px;
    right: 16px;
    margin: 0;
    text-align: center;
    font: 600 11px var(--font-sans);
    opacity: 0.6;
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
  }
  .thin {
    position: absolute;
    left: 0;
    right: 0;
    bottom: 0;
    height: 2px;
    background: color-mix(in srgb, var(--ink) 12%, transparent);
  }
  .fill {
    display: block;
    height: 100%;
    background: var(--color-primary);
  }
  .foot {
    position: absolute;
    left: 16px;
    right: 16px;
    bottom: 8px;
    margin: 0;
    display: flex;
    justify-content: space-between;
    gap: 12px;
    font: 600 11px var(--font-sans);
    opacity: 0.6;
  }
  .tools {
    display: flex;
    justify-content: center;
    align-items: center;
    gap: 16px;
    flex-wrap: wrap;
  }
  .group {
    display: flex;
    align-items: center;
    gap: 2px;
  }
  .val {
    min-width: 36px;
    text-align: center;
    font: 600 13px var(--font-sans);
  }
  .ib[aria-pressed='true'] {
    background: color-mix(in srgb, var(--ink) 12%, transparent);
  }
  .aloud {
    position: absolute;
    z-index: 4;
    left: 50%;
    bottom: 28px;
    transform: translateX(-50%);
    display: flex;
    align-items: center;
    gap: 4px;
    padding: 4px 10px 4px 6px;
    border-radius: var(--radius-xl);
    background: var(--color-card);
    color: var(--color-text);
    box-shadow:
      0 0 0 0.5px var(--color-hairline),
      var(--shadow-3);
    font-family: var(--font-sans);
    max-width: calc(100% - 24px);
  }
  /* With the bars shown the player sits in the bottom bar, so it never covers the text. */
  .aloud.inbar {
    position: static;
    transform: none;
    align-self: center;
    box-shadow: none;
    background: color-mix(in srgb, var(--ink) 8%, transparent);
    color: var(--ink);
  }
  .aloud .ib {
    height: 36px;
    min-width: 36px;
  }
  .aloud .ib.sm {
    min-width: 28px;
    height: 28px;
    padding: 0 4px;
  }
  .rate {
    display: flex;
    align-items: center;
    gap: 2px;
    font: 600 13px var(--font-sans);
  }
  .rate output {
    min-width: 40px;
    text-align: center;
  }
  .aloud select {
    max-width: 150px;
    padding: 5px 8px;
    border-radius: var(--radius-sm);
    border: 1px solid var(--color-hairline);
    background: var(--color-fill);
    color: var(--color-text);
    font: 500 12px var(--font-sans);
  }
  .aloud.inbar select {
    color: var(--ink);
    background: transparent;
    border-color: color-mix(in srgb, var(--ink) 28%, transparent);
  }
  .edge {
    position: absolute;
    left: 0;
    right: 0;
    height: 28px;
    z-index: 2;
  }
  .edge.top {
    top: 0;
  }
  .edge.bottom {
    bottom: 0;
  }
  .bar {
    position: absolute;
    left: 0;
    right: 0;
    z-index: 3;
    padding: 10px 16px;
    background: color-mix(in srgb, var(--bg) 92%, transparent);
    backdrop-filter: blur(16px);
    color: var(--ink);
    font-family: var(--font-sans);
  }
  .top-bar {
    top: 0;
    display: flex;
    align-items: center;
    gap: 12px;
    border-bottom: 1px solid color-mix(in srgb, var(--ink) 12%, transparent);
    /* Room for the window's traffic lights / caption buttons. */
    padding-top: 12px;
  }
  /* macOS draws the traffic lights over the window's top-left corner: keep the back button clear of them. */
  .top-bar.mac {
    padding-left: 88px;
  }
  .bottom-bar {
    bottom: 0;
    display: flex;
    flex-direction: column;
    gap: 4px;
    border-top: 1px solid color-mix(in srgb, var(--ink) 12%, transparent);
  }
  .ttl {
    flex: 1;
    margin: 0;
    font: 600 15px var(--font-sans);
    text-align: center;
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
  }
  .ib {
    display: inline-flex;
    align-items: center;
    justify-content: center;
    gap: 4px;
    min-width: 44px;
    height: 44px;
    padding: 0 10px;
    border: none;
    border-radius: var(--radius-md);
    background: transparent;
    color: inherit;
    font: 600 14px var(--font-sans);
  }
  .ib:hover:not(:disabled) {
    background: color-mix(in srgb, var(--ink) 10%, transparent);
  }
  .ib:disabled {
    opacity: 0.35;
  }
  .ib.aa {
    font:
      italic 500 20px Newsreader,
      Georgia,
      serif;
  }
  .icons {
    display: flex;
    align-items: center;
    gap: 2px;
  }
  .ib.mark.on {
    color: var(--color-accent-text);
  }
  .nav {
    display: flex;
    align-items: center;
    gap: 12px;
    max-width: 860px;
    width: 100%;
    margin: 0 auto;
  }
  .left {
    margin: 0;
    text-align: center;
    font: 500 13px var(--font-sans);
    opacity: 0.75;
  }
</style>
