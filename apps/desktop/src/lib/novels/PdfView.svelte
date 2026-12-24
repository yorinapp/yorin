<script lang="ts">
  import { onDestroy, onMount, tick, untrack } from 'svelte';
  import { fade } from 'svelte/transition';
  import { errorText } from '$lib/api';
  import Button from '$lib/ds/components/Button.svelte';
  import Icon from '$lib/ds/components/Icon.svelte';
  import { reducedMotion } from '$lib/ds/components/motion';
  import { isMac } from '$lib/platform';
  import type { NovelChapterOpen } from './api';
  import { novelsApi } from './index';
  import PdfContents from './PdfContents.svelte';
  import PdfLeaf from './PdfLeaf.svelte';
  import {
    DEFAULT_BOOK_PREFS,
    MIN_SEARCH,
    PDF_THEMES,
    clampPage,
    cropRect,
    croppedSize,
    firstHitFrom,
    fitLabel,
    fitScale,
    levelRects,
    loadBookPrefs,
    loadViewPrefs,
    matchItems,
    outlineEntries,
    pageAtOffset,
    pageFilter,
    pageFromLocator,
    pageTops,
    pdfLocator,
    pdfProgress,
    saveBookPrefs,
    saveViewPrefs,
    spreadPages,
    spreadStep,
    statusLine,
    stepHit,
    themeDesk,
    useSpread,
    visibleRect,
    zoomStep,
    type OutlineEntry,
    type PdfBookPrefs,
    type PdfFit,
    type PdfHit,
    type PdfViewPrefs,
    type Rect,
  } from './pdf';
  import { THEMES } from '../../../../../shared/novel-reader/src/settings';
  import { destPage, openPdf, type PdfDocLike, type PdfLoadingTask, type PdfPageLike } from './pdfDoc';

  /**
   * The PDF view of the Novels reader: pages drawn by pdf.js (Apache-2.0, loaded only here) from the file the
   * protocol serves, one page or a two-page spread at a time or a continuous column, with a text layer for
   * selecting and searching, an outline and thumbnails, margin trimming and the reader's themes. The position is a
   * page index saved through `novel_save_position`; the fit and zoom are remembered per book (`pdf.ts` has the
   * rules). No reflow, no scripts, no links. The reader around it (`NovelReader.svelte`) owns the keys and calls
   * the exports below; `chrome` says the bars are shown.
   */
  let {
    open,
    chrome,
    title,
    startPage = null,
    ontoggle,
    onleave,
  }: {
    open: NovelChapterOpen;
    chrome: boolean;
    title: string;
    /** Open at this page (0-based) instead of the saved one, e.g. from the title page's outline. */
    startPage?: number | null;
    ontoggle: () => void;
    onleave: () => void;
  } = $props();

  const GAP = 12;
  const PAD = 16;
  const NONE: number[] = [];
  const store = typeof localStorage === 'undefined' ? undefined : localStorage;

  let doc = $state.raw<PdfDocLike | null>(null);
  let loadTask: PdfLoadingTask | null = null;
  let loading = $state(true);
  let error = $state<string | null>(null);
  let total = $state(0);
  let page = $state(0);
  let book = $state<PdfBookPrefs>({ ...DEFAULT_BOOK_PREFS });
  let view = $state<PdfViewPrefs>(loadViewPrefs(store));
  let bright = $state(Math.round(view.brightness * 100));
  let box = $state<HTMLDivElement>();
  let boxW = $state(0);
  let boxH = $state(0);
  /** Natural page sizes in points, and the trimmed areas found so far. */
  let sizes = $state<Record<number, { w: number; h: number }>>({});
  let crops = $state<Record<number, Rect>>({});
  let outline = $state<OutlineEntry[] | null>(null);
  let contentsOpen = $state(false);
  let contentsTab = $state<'outline' | 'pages'>('outline');
  let settingsOpen = $state(false);

  const dur = (ms: number) => (reducedMotion() ? 0 : ms);
  const paged = $derived(view.layout === 'paged');
  const spreadOn = $derived(paged && useSpread(view.spread, boxW, boxH, total));
  /** The pages on screen: the spread being read, or just the current page in the scroll layout. */
  const shown = $derived(
    paged ? spreadPages(page, total, spreadOn, view.coverAlone) : [clampPage(page, total)],
  );
  const current = $derived(shown[0] ?? 0);
  const status = $derived(statusLine(shown, total));
  const filter = $derived(pageFilter(view.theme, view.brightness));
  const desk = $derived(themeDesk(view.theme));
  const pageList = $derived(Array.from({ length: total }, (_, i) => i));

  // ── Geometry ──────────────────────────────────────────────────────────────────────────────────
  const ready = $derived(shown.length > 0 && shown.every((i) => sizes[i] && (!view.crop || crops[i])));
  const geo = $derived.by(() => {
    if (!ready) return null;
    const rects = levelRects(shown.map((i) => visibleRect(crops[i], view.crop)));
    const dims = shown.map((i, k) => croppedSize(sizes[i]!.w, sizes[i]!.h, rects[k]!));
    const w = dims.reduce((n, d) => n + d.w, 0);
    const h = Math.max(...dims.map((d) => d.h));
    const s = fitScale(book.fit, book.zoom, w, h, boxW - 2 * PAD - (shown.length - 1) * GAP, boxH - 2 * PAD);
    return {
      s,
      items: shown.map((i, k) => ({
        i,
        rect: rects[k]!,
        w: Math.round(dims[k]!.w * s),
        h: Math.round(dims[k]!.h * s),
      })),
    };
  });
  const firstSize = $derived(sizes[0] ?? { w: 612, h: 792 });
  const columnScale = $derived(
    fitScale(book.fit, book.zoom, firstSize.w, firstSize.h, boxW - 2 * PAD, boxH - 2 * PAD),
  );
  const scale = $derived(paged ? (geo?.s ?? columnScale) : columnScale);
  const heights = $derived(pageList.map((i) => Math.round((sizes[i] ?? firstSize).h * columnScale)));
  const tops = $derived(pageTops(heights, GAP));

  /** Sizes (and, with cropping, trimmed areas) of the pages about to be shown. */
  async function ensureMeta(indexes: number[], wantCrop: boolean) {
    const d = doc;
    if (!d) return;
    for (const i of indexes) {
      if (i < 0 || i >= d.numPages) continue;
      if (sizes[i] && (!wantCrop || crops[i])) continue;
      try {
        const p = await d.getPage(i + 1);
        if (d !== doc) return;
        const nat = p.getViewport({ scale: 1 });
        if (!sizes[i]) sizes[i] = { w: nat.width, h: nat.height };
        if (wantCrop && !crops[i]) crops[i] = await probeCrop(p, nat.width);
      } catch (e) {
        if (d !== doc) return;
        error = errorText(e);
        return;
      }
    }
  }

  /** Draws the page small and finds where its ink is. */
  async function probeCrop(p: PdfPageLike, naturalW: number): Promise<Rect> {
    const probe = document.createElement('canvas');
    const s = 420 / Math.max(1, naturalW);
    const vp = p.getViewport({ scale: s });
    probe.width = Math.max(1, Math.floor(vp.width));
    probe.height = Math.max(1, Math.floor(vp.height));
    try {
      await p.render({ canvas: probe, viewport: vp }).promise;
      const ctx = probe.getContext('2d', { willReadFrequently: true });
      if (!ctx) return { x0: 0, y0: 0, x1: 1, y1: 1 };
      const px = ctx.getImageData(0, 0, probe.width, probe.height);
      return cropRect(px.data, probe.width, probe.height);
    } catch {
      return { x0: 0, y0: 0, x1: 1, y1: 1 };
    }
  }

  $effect(() => {
    const want = view.crop && paged;
    const at = shown;
    const next = at.length ? spreadPages((at[at.length - 1] ?? 0) + 1, total, spreadOn, view.coverAlone) : [];
    if (!doc) return;
    untrack(() => void ensureMeta(paged ? [...at, ...next] : at, want));
  });

  let sizesStarted = false;
  /** The scroll layout needs every page's height up front, so the column does not jump as pages arrive. */
  async function loadSizes() {
    const d = doc;
    if (!d || sizesStarted) return;
    sizesStarted = true;
    for (let from = 0; from < d.numPages; from += 40) {
      const batch = await Promise.all(
        Array.from({ length: Math.min(40, d.numPages - from) }, async (_, k) => {
          const p = await d.getPage(from + k + 1);
          const v = p.getViewport({ scale: 1 });
          return { w: v.width, h: v.height };
        }),
      ).catch(() => null);
      if (d !== doc || !batch) return;
      const next = { ...sizes };
      batch.forEach((v, k) => (next[from + k] = v));
      sizes = next;
    }
    await tick();
    if (!paged) scrollToPage(page);
  }
  $effect(() => {
    if (doc && !paged) untrack(() => void loadSizes());
  });

  function scrollToPage(n: number) {
    const top = tops[clampPage(n, total)];
    if (box && top != null) box.scrollTo({ top: Math.max(0, top + PAD - 8) });
  }

  let raf = 0;
  function onscroll() {
    if (paged || raf || !box) return;
    raf = requestAnimationFrame(() => {
      raf = 0;
      if (!box) return;
      const p = pageAtOffset(tops, box.scrollTop + boxH * 0.3 - PAD);
      if (p !== page) {
        page = p;
        changed();
      }
    });
  }

  // ── Saving ────────────────────────────────────────────────────────────────────────────────────
  let saveTimer: ReturnType<typeof setTimeout> | undefined;
  let shownAt = 0;
  let activeMs = 0;
  let reachedEnd = false;
  let dirty = false;

  async function flush() {
    clearTimeout(saveTimer);
    saveTimer = undefined;
    if (!dirty || !total) return;
    dirty = false;
    const now = Date.now();
    // A pause longer than 45 s was not reading.
    if (shownAt && now - shownAt < 45_000) activeMs += now - shownAt;
    shownAt = now;
    const ms = activeMs;
    activeMs = 0;
    try {
      await novelsApi.savePosition(
        open.chapter.id,
        pdfLocator(open.chapterKey, current),
        pdfProgress((shown[shown.length - 1] ?? current) as number, total),
        reachedEnd,
        ms,
      );
    } catch (e) {
      console.warn('pdf position:', errorText(e));
    }
  }

  function changed() {
    dirty = true;
    if ((shown[shown.length - 1] ?? 0) >= total - 1) reachedEnd = true;
    clearTimeout(saveTimer);
    saveTimer = setTimeout(() => void flush(), 800);
  }

  // The slider follows the page however it moved (keys, outline, scrolling), and moves it when dragged.
  let sliderValue = $derived(current + 1);

  // ── Moving ────────────────────────────────────────────────────────────────────────────────────
  function goto(n: number, toEnd = false) {
    const next = clampPage(n, total);
    const target = paged ? (spreadPages(next, total, spreadOn, view.coverAlone)[0] ?? 0) : next;
    if (target === current && paged) return;
    page = target;
    if (paged) void tick().then(() => box?.scrollTo({ top: toEnd ? box.scrollHeight : 0, left: 0 }));
    else scrollToPage(target);
    changed();
  }

  /** One page (or spread) forward or back. */
  export function turn(direction: 'next' | 'prev') {
    if (!paged) return goto(current + (direction === 'next' ? 1 : -1));
    goto(spreadStep(current, total, spreadOn, view.coverAlone, direction), direction === 'prev');
  }

  /** Arrow keys: scroll a zoomed page or the column, and turn the page when it is at its edge. */
  export function scrollOrTurn(direction: 'next' | 'prev') {
    if (!box) return;
    const down = direction === 'next';
    const room = down ? box.scrollHeight - box.clientHeight - box.scrollTop : box.scrollTop;
    if (room > 2) {
      box.scrollBy({ top: (down ? 1 : -1) * Math.max(80, box.clientHeight * 0.2) });
      return;
    }
    if (paged) turn(direction);
  }

  export function first() {
    goto(0);
  }
  export function last() {
    goto(total - 1);
  }

  function saveBook() {
    saveBookPrefs(store, open.novelId, book);
  }

  export function setFit(next: 'width' | 'page') {
    book.fit = next;
    saveBook();
    keepPlace();
  }

  /** Zoom in or out from what is on screen. */
  export function zoomBy(direction: 1 | -1) {
    book.zoom = zoomStep(scale, direction);
    book.fit = 'custom';
    saveBook();
    keepPlace();
  }

  /** The column keeps the page being read at the top when its pages change size. */
  function keepPlace() {
    if (!paged) void tick().then(() => scrollToPage(page));
  }

  function persistView() {
    saveViewPrefs(store, view);
  }
  function changeLayout() {
    persistView();
    if (!paged) void tick().then(() => scrollToPage(page));
  }

  function onclick(e: MouseEvent) {
    // Selecting text is not a click on a page edge.
    if (window.getSelection()?.toString()) return;
    const r = (e.currentTarget as HTMLElement).getBoundingClientRect();
    const x = (e.clientX - r.left) / r.width;
    if (paged && x < 0.25) turn('prev');
    else if (paged && x > 0.75) turn('next');
    else ontoggle();
  }

  // ── Panels ────────────────────────────────────────────────────────────────────────────────────
  export function toggleContents() {
    contentsOpen = !contentsOpen;
    if (contentsOpen) {
      settingsOpen = false;
      if (outline && !outline.length) contentsTab = 'pages';
    }
  }
  export function toggleSettings() {
    settingsOpen = !settingsOpen;
    if (settingsOpen) contentsOpen = false;
  }
  /** Esc: closes the topmost panel; false when there was none (the reader then hides its controls). */
  export function closeTop(): boolean {
    if (settingsOpen) settingsOpen = false;
    else if (findOpen) closeFind();
    else if (contentsOpen) contentsOpen = false;
    else return false;
    return true;
  }
  function pick(n: number) {
    goto(n);
    contentsOpen = false;
  }

  // ── Search ────────────────────────────────────────────────────────────────────────────────────
  let findOpen = $state(false);
  let query = $state('');
  let hits = $state<PdfHit[]>([]);
  let hitAt = $state(-1);
  let finding = $state(false);
  let findDone = $state(0);
  let findInput = $state<HTMLInputElement>();
  let findToken = 0;
  let findTimer: ReturnType<typeof setTimeout> | undefined;
  const texts: string[][] = [];
  const hitItems = $derived.by(() => {
    const m: Record<number, number[]> = {};
    for (const h of hits) (m[h.page] ??= []).push(h.item);
    return m;
  });

  async function itemsOf(i: number): Promise<string[]> {
    const have = texts[i];
    if (have) return have;
    const d = doc;
    if (!d) return [];
    const p = await d.getPage(i + 1);
    const c = await p.getTextContent();
    const items = c.items.filter((x) => typeof x.str === 'string').map((x) => x.str as string);
    texts[i] = items;
    return items;
  }

  async function runFind() {
    const q = query;
    const t = ++findToken;
    hits = [];
    hitAt = -1;
    if (q.trim().length < MIN_SEARCH || !doc) {
      finding = false;
      return;
    }
    finding = true;
    findDone = 0;
    const found: PdfHit[] = [];
    try {
      for (let i = 0; i < total; i++) {
        const items = await itemsOf(i);
        if (t !== findToken) return;
        for (const item of matchItems(items, q)) found.push({ page: i, item });
        if (i % 15 === 14) findDone = i + 1;
      }
    } catch (e) {
      console.warn('pdf search:', errorText(e));
    }
    if (t !== findToken) return;
    finding = false;
    hits = found;
    hitAt = firstHitFrom(found, current);
    showHit();
  }

  function showHit() {
    const h = hits[hitAt];
    if (h) goto(h.page);
  }
  function oninput() {
    clearTimeout(findTimer);
    findTimer = setTimeout(() => void runFind(), 250);
  }
  export function stepFind(dir: 1 | -1) {
    if (!findOpen || !hits.length) return;
    hitAt = stepHit(hits, hitAt, dir);
    showHit();
  }
  export function toggleSearch() {
    if (findOpen && document.activeElement !== findInput) {
      findInput?.select();
      return findInput?.focus();
    }
    if (findOpen) return closeFind();
    findOpen = true;
    settingsOpen = false;
    void tick().then(() => findInput?.focus());
  }
  function closeFind() {
    findOpen = false;
    findToken++;
    clearTimeout(findTimer);
    finding = false;
    hits = [];
    hitAt = -1;
  }
  function findKey(e: KeyboardEvent) {
    if (e.key !== 'Enter') return;
    e.preventDefault();
    if (findTimer) {
      clearTimeout(findTimer);
      findTimer = undefined;
      void runFind();
    } else stepFind(e.shiftKey ? -1 : 1);
  }

  // ── Opening ───────────────────────────────────────────────────────────────────────────────────
  async function load() {
    loading = true;
    error = null;
    try {
      if (!open.pdfUrl) throw new Error('This book has no file to show.');
      const opened = await openPdf(open.pdfUrl);
      loadTask = opened.task;
      doc = opened.doc;
      total = opened.doc.numPages;
      book = loadBookPrefs(store, open.novelId);
      page = startPage != null ? clampPage(startPage, total) : pageFromLocator(open.locator, total);
      reachedEnd = open.chapter.read;
      shownAt = Date.now();
      loading = false;
      void readOutline(opened.doc);
    } catch (e) {
      error = errorText(e);
      loading = false;
    }
  }

  async function readOutline(d: PdfDocLike) {
    try {
      const raw = await d.getOutline();
      const entries = await outlineEntries(raw, (dest) => destPage(d, dest), d.numPages);
      if (d === doc) outline = entries;
    } catch {
      if (d === doc) outline = [];
    }
  }

  onMount(() => {
    void load();
    const watch = new ResizeObserver(() => {
      boxW = box?.clientWidth ?? 0;
      boxH = box?.clientHeight ?? 0;
    });
    if (box) watch.observe(box);
    const hide = () => void flush();
    const vis = () => document.visibilityState === 'hidden' && void flush();
    window.addEventListener('pagehide', hide);
    document.addEventListener('visibilitychange', vis);
    return () => {
      watch.disconnect();
      window.removeEventListener('pagehide', hide);
      document.removeEventListener('visibilitychange', vis);
    };
  });

  onDestroy(() => {
    void flush();
    clearTimeout(findTimer);
    cancelAnimationFrame(raf);
    findToken++;
    // The loading task owns the document: destroying it frees the worker's copy (a document has no `destroy`).
    const t = loadTask;
    loadTask = null;
    doc = null;
    void t?.destroy().catch(() => {});
  });
</script>

<div
  class="pdf"
  style:--bg={desk?.bg}
  style:--ink={desk?.fg}
  style:--pdf-top={isMac ? '48px' : undefined}
  data-pdf-theme={view.theme}
>
  <!-- svelte-ignore a11y_click_events_have_key_events, a11y_no_noninteractive_element_interactions -->
  <div
    bind:this={box}
    class="box"
    class:column={!paged}
    class:hidden={loading || !!error}
    role="document"
    aria-label="PDF page {current + 1}"
    tabindex="-1"
    {onclick}
    {onscroll}
  >
    {#if doc && paged && geo}
      <div class="spread" style:gap="{GAP}px">
        {#each geo.items as it (it.i)}
          <PdfLeaf
            {doc}
            index={it.i}
            scale={geo.s}
            rect={it.rect}
            width={it.w}
            height={it.h}
            {filter}
            hits={hitItems[it.i] ?? NONE}
            current={hits[hitAt]?.page === it.i ? hits[hitAt]!.item : -1}
          />
        {/each}
      </div>
    {:else if doc && !paged}
      <div class="stack" style:gap="{GAP}px">
        {#each pageList as i (i)}
          <PdfLeaf
            {doc}
            index={i}
            scale={columnScale}
            rect={{ x0: 0, y0: 0, x1: 1, y1: 1 }}
            width={Math.round((sizes[i] ?? firstSize).w * columnScale)}
            height={heights[i] ?? 0}
            {filter}
            lazy
            root={box}
            hits={hitItems[i] ?? NONE}
            current={hits[hitAt]?.page === i ? hits[hitAt]!.item : -1}
          />
        {/each}
      </div>
    {/if}
  </div>

  {#if loading && !error}
    <div class="state" aria-live="polite">
      <span class="spin"><Icon name="refresh" size={22} /></span>
      <p>Opening the PDF…</p>
    </div>
  {/if}
  {#if error}
    <div class="state" role="alert">
      <Icon name="alert" size={26} />
      <p>{error}</p>
      <div class="acts">
        <Button variant="mode" onclick={() => void load()}>Retry</Button>
        <Button variant="ghost" onclick={onleave}>Back</Button>
      </div>
    </div>
  {/if}

  {#if !chrome && total && !error}
    <div class="thin" aria-hidden="true" transition:fade={{ duration: dur(150) }}>
      <span class="fill" style:width="{pdfProgress(shown[shown.length - 1] ?? 0, total) * 100}%"></span>
      <span class="pct tabular">{status}</span>
    </div>
  {/if}

  {#if contentsOpen && doc}
    <PdfContents
      {doc}
      {total}
      {outline}
      {current}
      size={firstSize}
      bind:tab={contentsTab}
      onpick={pick}
      onclose={() => (contentsOpen = false)}
    />
  {/if}

  {#if findOpen}
    <div class="find" class:under={chrome} role="search" transition:fade={{ duration: dur(120) }}>
      <Icon name="search" size={16} stroke={2} />
      <input
        bind:this={findInput}
        bind:value={query}
        {oninput}
        onkeydown={findKey}
        type="search"
        placeholder="Search in this PDF"
        aria-label="Search in this PDF"
        autocomplete="off"
        spellcheck="false"
      />
      <span class="count tabular" aria-live="polite">
        {#if finding}
          {findDone} / {total}
        {:else if query.trim().length >= MIN_SEARCH}
          {hits.length ? `${hitAt + 1} of ${hits.length}` : 'No matches'}
        {/if}
      </span>
      <button
        type="button"
        class="ib sm"
        aria-label="Previous match"
        disabled={!hits.length}
        onclick={() => stepFind(-1)}
      >
        <Icon name="arrow-up" size={16} stroke={2.2} />
      </button>
      <button
        type="button"
        class="ib sm"
        aria-label="Next match"
        disabled={!hits.length}
        onclick={() => stepFind(1)}
      >
        <Icon name="arrow-down" size={16} stroke={2.2} />
      </button>
      <button type="button" class="ib sm" aria-label="Close search" onclick={closeFind}>
        <Icon name="close" size={16} stroke={2.2} />
      </button>
    </div>
  {/if}

  {#if settingsOpen}
    <div
      class="pop"
      class:under={chrome}
      role="dialog"
      aria-label="Display"
      transition:fade={{ duration: dur(120) }}
    >
      <div class="row">
        <span>Layout</span>
        <div class="seg" role="radiogroup" aria-label="Layout">
          {#each [['paged', 'Pages'], ['scroll', 'Scroll']] as const as [v, name] (v)}
            <button
              type="button"
              role="radio"
              aria-checked={view.layout === v}
              onclick={() => {
                view.layout = v;
                changeLayout();
              }}
            >
              {name}
            </button>
          {/each}
        </div>
      </div>
      <div class="row" class:dim={!paged} inert={!paged}>
        <span>Two pages</span>
        <div class="seg" role="radiogroup" aria-label="Two pages">
          {#each [['auto', 'Auto'], ['off', 'Off'], ['on', 'On']] as const as [v, name] (v)}
            <button
              type="button"
              role="radio"
              aria-checked={view.spread === v}
              onclick={() => {
                view.spread = v;
                persistView();
              }}
            >
              {name}
            </button>
          {/each}
        </div>
      </div>
      <div class="row" class:dim={!paged || view.spread === 'off'} inert={!paged || view.spread === 'off'}>
        <span>Cover on its own</span>
        <button
          type="button"
          role="switch"
          class="tg"
          aria-checked={view.coverAlone}
          aria-label="Cover on its own"
          onclick={() => {
            view.coverAlone = !view.coverAlone;
            persistView();
          }}
        ></button>
      </div>
      <div class="row" class:dim={!paged} inert={!paged}>
        <span>Crop margins</span>
        <button
          type="button"
          role="switch"
          class="tg"
          aria-checked={view.crop}
          aria-label="Crop margins"
          onclick={() => {
            view.crop = !view.crop;
            persistView();
          }}
        ></button>
      </div>
      <div class="row">
        <span>Theme</span>
        <div class="swatches" role="radiogroup" aria-label="Theme">
          {#each PDF_THEMES as t (t)}
            <button
              type="button"
              role="radio"
              aria-checked={view.theme === t}
              class="sw"
              style:background={THEMES[t].bg}
              style:color={THEMES[t].fg}
              onclick={() => {
                view.theme = t;
                persistView();
              }}
            >
              {t === 'paper' ? 'Paper' : t === 'sepia' ? 'Sepia' : t === 'night' ? 'Night' : 'Black'}
            </button>
          {/each}
        </div>
      </div>
      <div class="row">
        <span>Brightness</span>
        <div class="grow">
          <input
            type="range"
            min="50"
            max="120"
            step="5"
            bind:value={bright}
            aria-label="Brightness"
            oninput={() => {
              view.brightness = bright / 100;
              persistView();
            }}
          />
          <span class="tabular pctv">{bright}%</span>
        </div>
      </div>
    </div>
  {/if}

  {#if chrome}
    <header
      class="bar top-bar"
      class:mac={isMac}
      data-tauri-drag-region
      transition:fade={{ duration: dur(150) }}
    >
      <button type="button" class="ib" aria-label="Back to the book" onclick={onleave}>
        <Icon name="back" size={20} stroke={2} />
      </button>
      <h1 class="ttl" data-tauri-drag-region>{title}</h1>
      <div class="tools-r" role="toolbar" aria-label="PDF tools">
        <button
          type="button"
          class="ib"
          class:on={contentsOpen}
          aria-label="Contents"
          aria-pressed={contentsOpen}
          onclick={toggleContents}
        >
          <Icon name="list" size={19} stroke={2} />
        </button>
        <button
          type="button"
          class="ib"
          class:on={findOpen}
          aria-label="Search in the PDF"
          aria-pressed={findOpen}
          onclick={toggleSearch}
        >
          <Icon name="search" size={19} stroke={2} />
        </button>
        <button
          type="button"
          class="ib"
          class:on={settingsOpen}
          aria-label="Display"
          aria-pressed={settingsOpen}
          onclick={toggleSettings}
        >
          <Icon name="sliders" size={19} stroke={2} />
        </button>
      </div>
    </header>
    <footer class="bar bottom-bar" transition:fade={{ duration: dur(150) }}>
      <div class="nav">
        <button
          type="button"
          class="ib wide"
          disabled={current <= 0}
          aria-label="Previous page"
          onclick={() => turn('prev')}
        >
          <Icon name="back" size={16} stroke={2.2} /> Prev
        </button>
        <div class="slide">
          {#if total > 1}
            <input
              type="range"
              min="1"
              max={total}
              step="1"
              bind:value={sliderValue}
              aria-label="Page"
              oninput={() => goto(Math.round(sliderValue) - 1)}
            />
          {/if}
        </div>
        <button
          type="button"
          class="ib wide"
          disabled={(shown[shown.length - 1] ?? 0) >= total - 1}
          aria-label="Next page"
          onclick={() => turn('next')}
        >
          Next <Icon name="forward" size={16} stroke={2.2} />
        </button>
      </div>
      <div class="tools">
        <p class="left tabular">{status}</p>
        <div class="zoom" role="group" aria-label="Zoom">
          <button type="button" class="ib sm" class:on={book.fit === 'width'} onclick={() => setFit('width')}>
            Fit width
          </button>
          <button type="button" class="ib sm" class:on={book.fit === 'page'} onclick={() => setFit('page')}>
            Fit page
          </button>
          <button type="button" class="ib sm" aria-label="Zoom out" onclick={() => zoomBy(-1)}>
            <Icon name="minus" size={16} stroke={2.2} />
          </button>
          {#if book.fit !== 'width' && book.fit !== 'page'}
            <span class="level tabular" aria-live="polite">{fitLabel(book.fit as PdfFit, scale)}</span>
          {/if}
          <button type="button" class="ib sm" aria-label="Zoom in" onclick={() => zoomBy(1)}>
            <Icon name="plus" size={16} stroke={2.2} />
          </button>
        </div>
      </div>
    </footer>
  {/if}
</div>

<style>
  .pdf {
    position: absolute;
    inset: 0;
    background: var(--bg);
    color: var(--ink);
  }
  .box {
    position: absolute;
    inset: 0;
    overflow: auto;
    display: grid;
    /* `safe` keeps a page wider than the window scrollable from its left edge. */
    justify-items: safe center;
    align-items: safe center;
    padding: 16px;
    outline: none;
    cursor: default;
  }
  .box.column {
    display: block;
  }
  .box.hidden {
    visibility: hidden;
  }
  .spread {
    display: flex;
    align-items: flex-start;
  }
  .stack {
    display: flex;
    flex-direction: column;
    align-items: safe center;
    width: max-content;
    min-width: 100%;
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
  .thin {
    position: absolute;
    left: 0;
    right: 0;
    bottom: 0;
    height: 2px;
    background: color-mix(in srgb, var(--ink) 12%, transparent);
    pointer-events: none;
  }
  .fill {
    display: block;
    height: 100%;
    background: var(--color-primary);
  }
  .pct {
    position: absolute;
    right: 16px;
    bottom: 8px;
    font: 600 11px var(--font-sans);
    opacity: 0.55;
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
  .tools-r {
    display: flex;
    gap: 2px;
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
  .ib.sm {
    height: 32px;
    min-width: 32px;
    font-size: 13px;
  }
  .ib.on {
    background: color-mix(in srgb, var(--ink) 12%, transparent);
  }
  .ib:hover:not(:disabled) {
    background: color-mix(in srgb, var(--ink) 10%, transparent);
  }
  .ib:disabled {
    opacity: 0.35;
  }
  .nav {
    display: flex;
    align-items: center;
    gap: 12px;
    max-width: 860px;
    width: 100%;
    margin: 0 auto;
  }
  .slide {
    flex: 1;
  }
  .tools {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 12px;
    max-width: 860px;
    width: 100%;
    margin: 0 auto;
  }
  .left {
    margin: 0;
    font: 500 13px var(--font-sans);
    opacity: 0.75;
  }
  .zoom {
    display: flex;
    align-items: center;
    gap: 2px;
  }
  .level {
    min-width: 64px;
    text-align: center;
    font: 600 12px var(--font-sans);
    opacity: 0.75;
  }
  .find,
  .pop {
    position: absolute;
    right: 16px;
    top: 12px;
    z-index: 5;
    border-radius: var(--radius-lg, 14px);
    border: 1px solid color-mix(in srgb, var(--ink) 14%, transparent);
    background: color-mix(in srgb, var(--bg) 96%, var(--ink));
    color: var(--ink);
    font-family: var(--font-sans);
    box-shadow: 0 8px 28px rgba(0, 0, 0, 0.2);
  }
  .find.under,
  .pop.under {
    top: 72px;
  }
  .find {
    display: flex;
    align-items: center;
    gap: 4px;
    padding: 4px 6px 4px 12px;
    width: min(440px, calc(100% - 32px));
  }
  .find input {
    flex: 1;
    min-width: 0;
    height: 32px;
    border: none;
    outline: none;
    background: transparent;
    color: inherit;
    font: 500 14px var(--font-sans);
  }
  .count {
    min-width: 54px;
    text-align: right;
    font: 600 12px var(--font-sans);
    opacity: 0.65;
    white-space: nowrap;
  }
  .pop {
    width: min(360px, calc(100% - 32px));
    padding: 8px 14px;
  }
  .row {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 14px;
    min-height: 44px;
    font: 500 14px var(--font-sans);
  }
  .row.dim {
    opacity: 0.4;
  }
  .grow {
    flex: 1;
    max-width: 210px;
    display: flex;
    align-items: center;
    gap: 10px;
  }
  .pctv {
    min-width: 40px;
    text-align: right;
    font: 600 12px var(--font-sans);
    opacity: 0.7;
  }
  input[type='range'] {
    flex: 1;
    width: 100%;
    accent-color: var(--color-primary);
  }
  .seg {
    display: inline-flex;
    padding: 2px;
    border-radius: var(--radius-md);
    background: color-mix(in srgb, var(--ink) 10%, transparent);
  }
  .seg button {
    padding: 5px 11px;
    border: none;
    border-radius: calc(var(--radius-md) - 2px);
    background: transparent;
    color: inherit;
    font: 600 12px var(--font-sans);
    opacity: 0.75;
  }
  .seg button[aria-checked='true'] {
    background: var(--ink);
    color: var(--bg);
    opacity: 1;
  }
  .tg {
    position: relative;
    flex: none;
    width: 40px;
    height: 24px;
    border: none;
    border-radius: 12px;
    background: color-mix(in srgb, var(--ink) 22%, transparent);
    transition: background var(--dur-fast);
  }
  .tg::after {
    content: '';
    position: absolute;
    top: 2px;
    left: 2px;
    width: 20px;
    height: 20px;
    border-radius: 50%;
    background: var(--bg);
    box-shadow: 0 1px 3px rgba(0, 0, 0, 0.3);
    transition: transform var(--dur-fast);
  }
  .tg[aria-checked='true'] {
    background: var(--color-primary);
  }
  .tg[aria-checked='true']::after {
    transform: translateX(16px);
  }
  .find input::-webkit-search-cancel-button {
    display: none;
  }
  .swatches {
    display: flex;
    gap: 6px;
  }
  .sw {
    padding: 6px 9px;
    border-radius: var(--radius-md);
    border: 1px solid color-mix(in srgb, var(--ink) 22%, transparent);
    font: 600 12px var(--font-sans);
  }
  .sw[aria-checked='true'] {
    outline: 2px solid var(--color-primary);
    outline-offset: 1px;
  }
</style>
