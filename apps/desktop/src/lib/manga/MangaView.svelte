<script lang="ts">
  import { page as navPage } from '$app/state';
  import { navMemory } from '$lib/shell/navMemory.svelte';
  import { settings } from '$lib/settings/settings.svelte';
  import TrackingChips from '$lib/tracking/TrackingChips.svelte';
  import { goto } from '$app/navigation';
  import { api, challengeOf, errorText } from '$lib/api';
  import type { Chapter, MangaDetails, UpdateSchedule } from '$lib/api/types';
  import Button from '$lib/ds/components/Button.svelte';
  import EmptyState from '$lib/ds/components/EmptyState.svelte';
  import Icon from '$lib/ds/components/Icon.svelte';
  import IconButton from '$lib/ds/components/IconButton.svelte';
  import SearchField from '$lib/ds/components/SearchField.svelte';
  import Skeleton from '$lib/ds/components/Skeleton.svelte';
  import Tabs from '$lib/ds/components/Tabs.svelte';
  import { contextMenu, menuState, type MenuItem } from '$lib/ds/components/contextmenu.svelte';
  import RecommendSheet from '$lib/account/RecommendSheet.svelte';
  import { account } from '$lib/account/store.svelte';
  import { gridNav } from '$lib/ds/components/gridnav';
  import { keys } from '$lib/keys/scopes.svelte';
  import { ui } from '$lib/stores/ui.svelte';
  import CategoryPicker from './CategoryPicker.svelte';
  import EditMangaSheet from './EditMangaSheet.svelte';
  import TitleBar from '$lib/titlepage/TitleBar.svelte';
  import TitlePageEditor from '$lib/titlepage/TitlePageEditor.svelte';
  import {
    layoutFor,
    otherTitle,
    pinned,
    shownButtons,
    visibleMenu,
    menuItems as titleMenuItems,
    type TitleAction,
    type TitleButton,
  } from '$lib/titlepage/layout';
  import ChallengeBanner from './ChallengeBanner.svelte';
  import CatchUpBanner from '$lib/stats/CatchUpBanner.svelte';
  import SeriesStats from '$lib/stats/SeriesStats.svelte';
  import Cover from './Cover.svelte';
  import CoverBackdrop from './CoverBackdrop.svelte';
  import MangaCard from './MangaCard.svelte';
  import SelectionBar from './SelectionBar.svelte';
  import DownloadButton from '$lib/downloads/DownloadButton.svelte';
  import ContinueHint from '$lib/downloads/ContinueHint.svelte';
  import { downloads } from '$lib/downloads/store.svelte';
  import VirtualGrid from './VirtualGrid.svelte';
  import {
    filterChapters,
    nextToRead,
    progressLabel,
    scanlatorsOf,
    sortChapters,
    type ChapterFilter,
    type ChapterSort,
  } from './chapters';
  import { chapterNumber, plural, shortDate, statusLabel } from './format';
  import { readingPace } from './pace.svelte';
  import { chapterEstimates } from './readingPace';
  import { range } from './library';
  import { checkItem, openMenu } from './menu';
  import { seeAllHref } from '$lib/suggestions/logic';
  import { visibleRows } from '$lib/suggestions/prefs';
  import { libraryOtherTitle, libraryTitle } from '$lib/tracking/titles';
  import { migrateHref } from '$lib/migrate/store.svelte';
  import { library, libraryPrefs, mangaHref, readerHref } from './stores.svelte';
  import { findDuplicates } from './duplicates';
  import DuplicateSheet from './extras/DuplicateSheet.svelte';
  import MangaExtras from './extras/MangaExtras.svelte';
  import type { LibraryEntry } from '$lib/api/types';

  /** The manga page: cover-forward header, then Chapters / Details / Relations (iOS details page). */
  let { id }: { id: number } = $props();

  let manga = $state<MangaDetails | null>(null);
  let recommendOpen = $state(false);
  let chapters = $state<Chapter[]>([]);
  let loadError = $state<string | null>(null);
  let refreshError = $state<unknown>(null);
  let refreshing = $state(false);
  let tab = $state<'chapters' | 'details' | 'relations'>('chapters');
  let expanded = $state(false);
  let pickerOpen = $state(false);
  let editOpen = $state(false);
  let editorOpen = $state(false);

  let find = $state('');
  let sort = $state<ChapterSort>('source');
  let descending = $state(true);
  let filter = $state<ChapterFilter>({ unread: false, bookmarked: false, hiddenScanlators: [] });
  let selected = $state<number[]>([]);
  let anchor = $state<number | null>(null);

  /** When the library update next checks this title (the phone's fetch interval); `null` until loaded. */
  let schedule = $state<UpdateSchedule | null>(null);

  async function load(quiet = false) {
    try {
      const [m, chs] = await Promise.all([api.manga(id), api.chapters(id)]);
      manga = m;
      chapters = chs;
      loadError = null;
      void readingPace.refresh();
      if (m.inLibrary)
        void api.updateSchedule(id).then(
          (s) => (schedule = s),
          () => {},
        );
      if (!quiet && (!m.initialized || chs.length === 0)) void refresh(true);
    } catch (e) {
      if (!quiet) loadError = errorText(e);
    }
  }

  async function refresh(first = false) {
    if (refreshing) return;
    refreshing = true;
    refreshError = null;
    try {
      const n = await api.refreshManga(id);
      await load(true);
      if (!first) {
        ui.toast({
          title: n ? `${plural(n, 'new chapter')}` : 'Up to date',
          detail: manga ? libraryTitle(manga.title, 'manga') : undefined,
          tone: n ? 'success' : 'default',
        });
      }
    } catch (e) {
      refreshError = e;
      if (!challengeOf(e)) ui.toast({ title: 'Could not refresh', detail: errorText(e), tone: 'danger' });
    } finally {
      refreshing = false;
    }
  }

  $effect(() => {
    void load();
    let off: (() => void) | undefined;
    let gone = false;
    void api.onLibraryChanged(() => void load(true)).then((u) => (gone ? u() : (off = u)));
    return () => {
      gone = true;
      off?.();
    };
  });

  const shown = $derived.by(() => {
    const q = find.trim().toLowerCase();
    const base = filterChapters(chapters, activeFilter).filter(
      (c) => !q || c.name.toLowerCase().includes(q) || chapterNumber(c.chapterNumber) === q,
    );
    return sortChapters(base, sort, descending);
  });
  /** Hidden scanlators are kept on the title (and synced); the other filters last for this visit. */
  const hiddenScanlators = $derived(manga?.excludedScanlators ?? []);
  const activeFilter = $derived<ChapterFilter>({ ...filter, hiddenScanlators });
  const scanlators = $derived(scanlatorsOf(chapters));
  const next = $derived(nextToRead(chapters));
  /** How long each unread chapter should take at the reader's own pace ("~6 min"). */
  const estimates = $derived(chapterEstimates(chapters, readingPace.pace));
  const selectedSet = $derived(new Set(selected));
  const filterOn = $derived(filter.unread || filter.bookmarked || hiddenScanlators.length > 0);
  const readCount = $derived(chapters.filter((c) => c.read).length);

  const primaryLabel = $derived.by(() => {
    if (!next) return 'Start reading';
    const num = chapterNumber(next.chapter.chapterNumber);
    if (next.kind === 'again') return 'Read again';
    if (next.kind === 'start') return 'Start reading';
    return num ? `Continue ch. ${num}` : 'Continue';
  });

  const byAuthor = $derived(
    manga?.author
      ? library.entries.filter(
          (e) => e.id !== id && e.author && e.author.toLowerCase() === manga!.author!.toLowerCase(),
        )
      : [],
  );
  const sameSource = $derived(
    manga
      ? library.entries
          .filter((e) => e.id !== id && e.sourceId === manga!.sourceId && !byAuthor.includes(e))
          .slice(0, 12)
      : [],
  );

  function open(c: Chapter) {
    void goto(readerHref(id, c.id));
  }

  // ── Read state and bookmarks (optimistic, with Undo) ──
  function patch(ids: number[], fn: (c: Chapter) => Partial<Chapter>) {
    const set = new Set(ids);
    chapters = chapters.map((c) => (set.has(c.id) ? { ...c, ...fn(c) } : c));
  }

  async function setRead(ids: number[], read: boolean, undo = true) {
    if (!ids.length) return;
    const before = chapters.filter((c) => ids.includes(c.id)).map((c) => [c.id, c.read] as const);
    patch(ids, () => (read ? { read } : { read, lastPageRead: 0 }));
    try {
      await api.setChaptersRead(ids, read);
      if (undo) {
        ui.toast({
          title: read
            ? `Marked ${plural(ids.length, 'chapter')} read`
            : `Marked ${plural(ids.length, 'chapter')} unread`,
          tone: 'success',
          action: {
            label: 'Undo',
            run: () => {
              const back = before.filter(([, r]) => r !== read).map(([cid]) => cid);
              void setRead(back, !read, false);
            },
          },
        });
      }
    } catch (e) {
      ui.toast({ title: 'Could not save', detail: errorText(e), tone: 'danger' });
      void load(true);
    }
  }

  async function setBookmark(ids: number[], bookmark: boolean) {
    patch(ids, () => ({ bookmark }));
    try {
      await api.setChaptersBookmark(ids, bookmark);
    } catch (e) {
      ui.toast({ title: 'Could not save', detail: errorText(e), tone: 'danger' });
      void load(true);
    }
  }

  async function markPrevious(c: Chapter) {
    const ids = chapters.filter((x) => x.sourceOrder > c.sourceOrder && !x.read).map((x) => x.id);
    patch(ids, () => ({ read: true }));
    try {
      await api.markPreviousRead(c.id);
      ui.toast({
        title: `Marked ${plural(ids.length, 'earlier chapter')} read`,
        tone: 'success',
        action: { label: 'Undo', run: () => void setRead(ids, false, false) },
      });
    } catch (e) {
      ui.toast({ title: 'Could not save', detail: errorText(e), tone: 'danger' });
      void load(true);
    }
  }

  // ── Library ──
  async function setFavorite(fav: boolean, cats: number[] = []) {
    if (!manga) return;
    const title = libraryTitle(manga.title, 'manga');
    manga = { ...manga, inLibrary: fav, categoryIds: cats };
    try {
      await api.setFavorite(id, fav, cats);
      ui.toast({
        title: fav ? 'Added to library' : 'Removed from library',
        detail: title,
        action: { label: 'Undo', run: () => void setFavorite(!fav, cats) },
      });
      void library.load();
    } catch (e) {
      ui.toast({ title: 'Could not save', detail: errorText(e), tone: 'danger' });
      void load(true);
    }
  }

  function proceedAdd() {
    if (library.categories.some((c) => c.id !== 0)) pickerOpen = true;
    else void setFavorite(true, []);
  }

  /** The same title already in the library (Settings › Library › Warn about duplicates): ask before adding. */
  let duplicates = $state<LibraryEntry[]>([]);
  let duplicatesOpen = $state(false);
  async function addToLibrary() {
    if (manga && libraryPrefs().warnDuplicates) {
      const found = findDuplicates(manga, await api.library().catch(() => []));
      if (found.length) {
        duplicates = found;
        duplicatesOpen = true;
        return;
      }
    }
    proceedAdd();
  }

  // ── Selection ──
  function click(e: MouseEvent, c: Chapter, index: number) {
    if (e.shiftKey && anchor !== null) {
      e.preventDefault();
      const ids = range(anchor, index)
        .map((i) => shown[i]?.id)
        .filter((x): x is number => x !== undefined);
      selected = [...new Set([...selected, ...ids])];
      return;
    }
    if (e.metaKey || e.ctrlKey || selected.length) {
      e.preventDefault();
      selected = selectedSet.has(c.id) ? selected.filter((s) => s !== c.id) : [...selected, c.id];
      anchor = index;
      return;
    }
    open(c);
  }

  const clear = () => {
    selected = [];
    anchor = null;
  };

  $effect(() =>
    keys.push('manga', [
      ...(selected.length ? [{ combo: 'Escape', run: clear, label: 'Clear selection' }] : []),
      {
        combo: 'Mod+A',
        run: () => (selected = shown.map((c) => c.id)),
        label: 'Select all chapters',
      },
      { combo: 'Mod+R', run: () => void refresh(), label: 'Refresh this title' },
      ...(next ? [{ combo: 'Mod+Enter', run: () => open(next!.chapter), label: primaryLabel }] : []),
    ]),
  );

  function chapterMenu(c: Chapter): MenuItem[] {
    return [
      { label: 'Open', icon: 'manga', run: () => open(c) },
      { separator: true },
      {
        label: c.read ? 'Mark unread' : 'Mark read',
        icon: 'check-circle',
        run: () => void setRead([c.id], !c.read),
      },
      { label: 'Mark previous as read', icon: 'list-checks', run: () => void markPrevious(c) },
      ...(canDownload
        ? [
            downloads.of('chapter', c.id)?.state === 'done'
              ? {
                  label: 'Delete download',
                  icon: 'trash',
                  run: () => void downloads.remove([downloads.of('chapter', c.id)!.id]),
                }
              : { label: 'Download', icon: 'download', run: () => void downloads.enqueue('chapter', [c.id]) },
          ]
        : []),
      {
        label: c.bookmark ? 'Remove bookmark' : 'Bookmark',
        icon: 'bookmark',
        run: () => void setBookmark([c.id], !c.bookmark),
      },
      { separator: true },
      {
        label: 'Select',
        icon: 'square-check',
        run: () => {
          selected = [...selected, c.id];
          anchor = shown.indexOf(c);
        },
      },
    ];
  }

  function sortMenu(e: MouseEvent) {
    const pick = (s: ChapterSort) => () => {
      if (sort === s) descending = !descending;
      else {
        sort = s;
        descending = true;
      }
    };
    openMenu(e, [
      checkItem('Source order', sort === 'source', pick('source')),
      checkItem('Chapter number', sort === 'number', pick('number')),
      checkItem('Upload date', sort === 'upload', pick('upload')),
      { separator: true },
      {
        label: descending ? 'Newest first' : 'Oldest first',
        icon: 'sort',
        run: () => (descending = !descending),
      },
    ]);
  }

  async function setHiddenScanlators(names: string[]) {
    if (manga) manga = { ...manga, excludedScanlators: names };
    try {
      await api.setExcludedScanlators(id, names);
    } catch (e) {
      ui.toast({ title: "Couldn't save the filter", detail: errorText(e), tone: 'danger' });
      void load(true);
    }
  }

  function filterMenu(e: MouseEvent) {
    const items: MenuItem[] = [
      checkItem('Unread only', filter.unread, () => (filter = { ...filter, unread: !filter.unread })),
      checkItem(
        'Bookmarked only',
        filter.bookmarked,
        () => (filter = { ...filter, bookmarked: !filter.bookmarked }),
      ),
    ];
    if (scanlators.length > 1 || hiddenScanlators.length) {
      items.push({ separator: true });
      for (const s of [...new Set([...scanlators, ...hiddenScanlators])].sort()) {
        const on = !hiddenScanlators.includes(s);
        items.push(
          checkItem(
            s,
            on,
            () =>
              void setHiddenScanlators(
                on ? [...hiddenScanlators, s] : hiddenScanlators.filter((x) => x !== s),
              ),
          ),
        );
      }
    }
    if (filterOn) {
      items.push(
        { separator: true },
        {
          label: 'Show everything',
          icon: 'eye',
          run: () => {
            filter = { unread: false, bookmarked: false, hiddenScanlators: [] };
            if (hiddenScanlators.length) void setHiddenScanlators([]);
          },
        },
      );
    }
    openMenu(e, items);
  }

  const DAYS = [1, 2, 3, 4, 5, 6, 7, 14, 21, 28];

  /** "Update frequency" (the phone's "Custom update frequency"): automatic, from past releases, or every N days. */
  function frequencyMenu(x: number, y: number) {
    const s = schedule;
    const fi = s?.fetchInterval ?? 0;
    const items: MenuItem[] = [];
    if (s?.nextUpdate) {
      const every = Math.abs(fi);
      items.push(
        {
          label: `Next check around ${shortDate(s.nextUpdate)}${every ? `, about every ${plural(every, 'day')}` : ''}`,
          icon: 'calendar',
          disabled: true,
          run: () => {},
        },
        { separator: true },
      );
    }
    items.push(checkItem('Automatic', fi >= 0, () => void setFrequency(0)));
    for (const d of DAYS)
      items.push(checkItem(`Every ${plural(d, 'day')}`, fi === -d, () => void setFrequency(d)));
    requestAnimationFrame(() => menuState.show(items, x, y));
  }

  async function setFrequency(days: number) {
    try {
      schedule = await api.setFetchInterval(id, days);
    } catch (e) {
      ui.toast({ title: "Couldn't change the update frequency", detail: errorText(e), tone: 'danger' });
    }
  }

  // ── Title page layout (Settings › Appearance › Title pages) ──
  const layout = $derived(layoutFor(settings.value.titlePages, 'manga'));

  function share() {
    const url = manga?.webUrl;
    if (!url) return;
    void navigator.clipboard?.writeText(url);
    ui.toast({ title: 'Link copied', detail: manga ? libraryTitle(manga.title, 'manga') : undefined });
  }

  function selectChapters() {
    selected = selected.length ? [] : shown.map((c) => c.id);
    anchor = null;
  }

  function downloadMenu(e: MouseEvent) {
    const unread = shown.filter((c) => !c.read);
    const queue = (list: Chapter[]) =>
      void downloads.enqueue(
        'chapter',
        list.map((c) => c.id),
      );
    openMenu(e, [
      {
        label: 'Next 5 unread',
        icon: 'download',
        disabled: !unread.length,
        run: () => queue(unread.slice(0, 5)),
      },
      {
        label: 'Next 10 unread',
        icon: 'download',
        disabled: !unread.length,
        run: () => queue(unread.slice(0, 10)),
      },
      { label: 'All unread', icon: 'download', disabled: !unread.length, run: () => queue(unread) },
      { label: 'All chapters', icon: 'download', disabled: !shown.length, run: () => queue(shown) },
    ]);
  }

  /** What each action does for this title; an action without a button here isn't offered. */
  const actionButtons = $derived.by(() => {
    const out: Partial<Record<TitleAction, TitleButton>> = {};
    if (!manga) return out;
    const m = manga;
    out.library = m.inLibrary
      ? { label: 'In library', icon: 'check', active: true, onclick: (e) => libraryMenu(e) }
      : { label: 'Add', icon: 'plus', onclick: () => addToLibrary() };
    out.tracking = {
      label: trackedOn > 0 ? `Tracking · ${trackedOn}` : 'Track',
      icon: 'list-checks',
      active: trackedOn > 0,
      title: 'Sync your progress with AniList, MyAnimeList, MangaUpdates and other trackers',
      onclick: () => (trackingOpen = true),
    };
    if (m.webUrl) {
      out.webView = {
        label: 'WebView',
        icon: 'globe',
        title: 'Open in browser',
        onclick: () => void api.openExternal(m.webUrl!),
      };
      out.share = { label: 'Share', icon: 'share', title: 'Copy the link', onclick: share };
    }
    if (canDownload) out.download = { label: 'Download', icon: 'download', onclick: (e) => downloadMenu(e) };
    out.selectChapters = {
      label: 'Select',
      icon: 'check-circle',
      active: selected.length > 0,
      onclick: selectChapters,
    };
    out.edit = { label: 'Edit', icon: 'pencil', onclick: () => (editOpen = true) };
    return out;
  });
  const offered = $derived(new Set(Object.keys(actionButtons) as TitleAction[]));
  const inBar = $derived(shownButtons(layout, offered));
  const otherName = $derived(
    manga
      ? otherTitle(
          libraryTitle(manga.title, 'manga'),
          libraryOtherTitle(manga.title, 'manga'),
          layout.showOtherTitle,
        )
      : null,
  );
  const topShare = $derived(layout.topShare && !!actionButtons.share);

  /** The Library button when the title is in the library: its categories, or take it out. */
  function libraryMenu(e: MouseEvent) {
    openMenu(e, [
      { label: 'Edit categories…', icon: 'tag', run: () => (pickerOpen = true) },
      { separator: true },
      { label: 'Remove from library', icon: 'trash', danger: true, run: () => void setFavorite(false) },
    ]);
  }

  /** Which full pages the menu offers; Local has no From <source>. */
  function suggestionRows(m: MangaDetails) {
    return visibleRows(settings.value.suggestions, m.sourceId !== '0');
  }
  function openSuggestions(m: MangaDetails, row: 'source' | 'recommended') {
    void goto(
      seeAllHref({
        row,
        kind: 'manga',
        title: m.title,
        mangaId: m.id,
        source: { id: m.sourceId, name: m.sourceName },
        altTitles: [],
      }),
    );
  }

  function moreMenu(e: MouseEvent) {
    if (!manga) return;
    const m = manga;
    const r = (e.currentTarget as HTMLElement).getBoundingClientRect();
    const fi = schedule?.fetchInterval ?? 0;
    const entries: Record<string, MenuItem | undefined> = {
      selectChapters: {
        label: selected.length ? 'Clear selection' : 'Select chapters',
        icon: 'check-circle',
        run: selectChapters,
      },
      suggestions: suggestionRows(m).source
        ? { label: 'Suggestions', icon: 'sparkles', run: () => openSuggestions(m, 'source') }
        : undefined,
      recommendations: suggestionRows(m).recommended
        ? { label: 'Recommendations', icon: 'star', run: () => openSuggestions(m, 'recommended') }
        : undefined,
      editCategories: m.inLibrary
        ? { label: 'Edit categories…', icon: 'tag', run: () => (pickerOpen = true) }
        : undefined,
      edit: { label: 'Edit…', icon: 'pencil', run: () => (editOpen = true) },
      updateFrequency: m.inLibrary
        ? {
            label: `Update frequency: ${fi < 0 ? `every ${plural(-fi, 'day')}` : 'automatic'}…`,
            icon: 'calendar',
            run: () => frequencyMenu(r.left, r.bottom + 6),
          }
        : undefined,
      migrate: m.inLibrary
        ? { label: 'Migrate…', icon: 'retry', run: () => void goto(migrateHref(id, true)) }
        : undefined,
      recommend: account.active
        ? { label: 'Recommend to a friend…', icon: 'send', run: () => (recommendOpen = true) }
        : undefined,
      markAllRead: {
        label: readCount === chapters.length ? 'Mark all unread' : 'Mark all read',
        icon: 'check-circle',
        disabled: chapters.length === 0,
        run: () =>
          readCount === chapters.length
            ? void setRead(
                chapters.map((c) => c.id),
                false,
              )
            : void setRead(
                chapters.filter((c) => !c.read).map((c) => c.id),
                true,
              ),
      },
      download: canDownload
        ? { label: 'Download…', icon: 'download', run: () => downloadMenu(e) }
        : undefined,
    };
    // Actions that aren't in the bar come first, so none vanishes (removed, cut by the style, or Share).
    const first: (MenuItem | undefined)[] = pinned(inBar, layout.topShare).map((a): MenuItem | undefined => {
      const b = actionButtons[a];
      if (!b) return undefined;
      if (a === 'library')
        return m.inLibrary
          ? { label: 'Remove from library', icon: 'trash', danger: true, run: () => void setFavorite(false) }
          : { label: 'Add to library', icon: 'plus', run: () => addToLibrary() };
      if (a === 'selectChapters' || a === 'edit' || a === 'download')
        return entries[a === 'selectChapters' ? 'selectChapters' : a];
      return { label: b.title ?? b.label ?? a, icon: b.icon, run: () => b.onclick(e) };
    });
    const ids = visibleMenu(
      layout,
      titleMenuItems('manga').map((x) => x.id),
    );
    const rest = ids.map((x) => entries[x]);
    const items = [...first, ...rest].filter((x): x is MenuItem => !!x);
    openMenu(e, [
      ...items,
      { separator: true },
      { label: 'Customize page…', icon: 'sliders', run: () => (editorOpen = true) },
    ]);
  }

  const selChapters = $derived(chapters.filter((c) => selectedSet.has(c.id)));
  /** The Local source is already on disk. */
  const canDownload = $derived(!!manga && manga.sourceId !== '0');
  $effect(() => downloads.start());
  const allBookmarked = $derived(selChapters.length > 0 && selChapters.every((c) => c.bookmark));
  // Opened from Home and in the library: the sidebar shows it under Library.
  $effect(() => {
    if (manga?.inLibrary) navMemory.claimForLibrary(navPage.url, settings.value.mode);
  });
  // The Track button by Read opens the same sheet as the tracker chips.
  let trackingOpen = $state(false);
  let trackedOn = $state(0);
</script>

{#if loadError}
  <div class="missing">
    <EmptyState icon="search" title="This title isn't here" message={loadError}>
      {#snippet actions()}<Button variant="primary" onclick={() => history.back()}>Go back</Button>{/snippet}
    </EmptyState>
  </div>
{:else}
  <div class="manga">
    <header class="head">
      <div class="backdrop" aria-hidden="true"><CoverBackdrop src={manga?.thumbnailUrl ?? null} /></div>
      {#if manga}
        <div class="topright" class:white={layout.iconColor === 'white'}>
          {#if topShare}
            <IconButton
              icon="share"
              label="Share (copy the link)"
              variant="glass"
              size="lg"
              onclick={share}
            />
          {/if}
          <IconButton icon="more" label="More" variant="glass" size="lg" onclick={moreMenu} />
        </div>
      {/if}
      <div class="inner">
        <div class="cover">
          {#if manga}<Cover
              src={manga.thumbnailUrl}
              seed={String(id)}
              title={libraryTitle(manga.title, 'manga')}
            />{:else}<Skeleton ratio="2 / 3" radius="var(--radius-md)" />{/if}
        </div>
        <div class="info">
          {#if manga}
            <span class="eyebrow">
              <Icon name="manga" size={14} stroke={2.2} /> Manga · {manga.sourceName}
            </span>
            <h1 class="t-title1">{libraryTitle(manga.title, 'manga')}</h1>
            {#if otherName}
              <p class="alt-title">{otherName}</p>
            {/if}
            <!-- Glass pills over the art: author, status, chapters, how far, then the genres. -->
            <p class="tags">
              {#each [manga.author, manga.initialized ? statusLabel(manga.status) : null, chapters.length ? plural(chapters.length, 'chapter') : null, readCount && readCount < chapters.length ? `${readCount} read` : null].filter((x): x is string => !!x) as t (t)}
                <span class="tag">{t}</span>
              {/each}
              {#each manga.genres as g (g)}<span class="tag genre">{g}</span>{/each}
            </p>
            {#if manga.description}
              <p class="synopsis" class:clamp-3={!expanded}>{manga.description}</p>
              {#if manga.description.length > 180}
                <button type="button" class="more" onclick={() => (expanded = !expanded)}>
                  {expanded ? 'Less' : 'More'}
                </button>
              {/if}
            {:else if refreshing}
              <Skeleton width="70%" />
              <Skeleton width="50%" />
            {/if}
            <div class="actions">
              <Button
                variant="mode"
                size="lg"
                icon="manga"
                disabled={!next}
                onclick={() => next && open(next.chapter)}
              >
                {primaryLabel}
              </Button>
              <IconButton
                icon="refresh"
                label={refreshing ? 'Refreshing…' : 'Refresh details and chapters'}
                shortcut="Mod+R"
                size="lg"
                variant="glass"
                class={refreshing ? 'spinning' : ''}
                disabled={refreshing}
                onclick={() => refresh()}
              />
            </div>
            <div class="titlebar"><TitleBar {layout} buttons={actionButtons} /></div>
            <ContinueHint
              kind="manga"
              {id}
              onopen={(cid) => {
                const c = chapters.find((x) => x.id === cid);
                if (c) open(c);
              }}
            />
            <div class="tracking-chips">
              <TrackingChips
                owner="manga"
                localId={id}
                hideAdd
                bind:sheet={trackingOpen}
                bind:linked={trackedOn}
                oncaughtup={() => load(true)}
              />
            </div>
          {:else}
            <Skeleton width="30%" />
            <Skeleton width="60%" height="34px" />
            <Skeleton width="45%" />
          {/if}
        </div>
      </div>
    </header>

    <div class="body">
      {#if challengeOf(refreshError)}
        {@const ch = challengeOf(refreshError)!}
        <ChallengeBanner host={ch.host} url={ch.url} onresolved={() => refresh(true)} />
      {/if}
      {#if manga}<MangaExtras {manga} {chapters} />{/if}
      {#if manga?.inLibrary}<CatchUpBanner mangaId={id} {chapters} />{/if}
      <div class="bar">
        <Tabs
          label="Sections"
          bind:value={tab}
          tabs={[
            { value: 'chapters', label: 'Chapters', count: chapters.length || undefined },
            { value: 'details', label: 'Details' },
            { value: 'relations', label: 'Relations' },
          ]}
        />
        {#if tab === 'chapters'}
          <div class="tools">
            <div class="filter"><SearchField bind:value={find} placeholder="Find a chapter" /></div>
            <IconButton icon="sort" label="Sort" onclick={sortMenu} />
            <IconButton icon="filter" label="Filter" active={filterOn} onclick={filterMenu} />
          </div>
        {/if}
      </div>

      {#if tab === 'chapters'}
        {#if !chapters.length}
          {#if refreshing || !manga}
            <div class="sk">
              {#each [0, 1, 2, 3, 4, 5] as i (i)}<Skeleton height="46px" radius="12px" />{/each}
            </div>
          {:else}
            <EmptyState
              icon="manga"
              title="No chapters yet"
              message="The source hasn't listed any chapters for this title. Refresh to check again."
            >
              {#snippet actions()}<Button variant="primary" icon="refresh" onclick={() => refresh()}>
                  Refresh
                </Button>{/snippet}
            </EmptyState>
          {/if}
        {:else if !shown.length}
          <p class="t-2 none">
            No chapters match. <button
              type="button"
              class="link"
              onclick={() => {
                find = '';
                filter = { unread: false, bookmarked: false, hiddenScanlators: [] };
                if (hiddenScanlators.length) void setHiddenScanlators([]);
              }}
            >
              Show all
            </button>
          </p>
        {:else}
          <div use:gridNav>
            <VirtualGrid
              items={shown}
              key={(c) => c.id}
              minWidth={420}
              rowHeight={() => 58}
              gap={[2, 24]}
              overscan={6}
            >
              {#snippet item(c, i)}
                {@const prog = progressLabel(c)}
                {@const eta = c.read ? undefined : estimates.get(String(c.id))}
                {@const sel = selectedSet.has(c.id)}
                <div class="chwrap">
                  <button
                    type="button"
                    class="ch"
                    class:read={c.read}
                    class:sel
                    data-grid-item
                    aria-pressed={selected.length ? sel : undefined}
                    onclick={(e) => click(e, c, i)}
                    use:contextMenu={() => chapterMenu(c)}
                  >
                    {#if selected.length}
                      <span class="tick" class:on={sel}><Icon name="check" size={12} stroke={3} /></span>
                    {:else}
                      <span class="num tabular">{chapterNumber(c.chapterNumber) || '–'}</span>
                    {/if}
                    <span class="ch-main">
                      <span class="ch-name">{c.name}</span>
                      <span class="ch-sub">
                        {shortDate(c.dateUpload)}{#if c.scanlator}<span class="dot">
                            ·
                          </span>{c.scanlator}{/if}{#if prog}<span class="dot">·</span><span class="prog">
                            {prog}
                          </span>{/if}{#if eta}<span class="dot">·</span>{eta}{/if}
                      </span>
                    </span>
                    {#if c.bookmark}<span class="bm" title="Bookmarked">
                        <Icon name="bookmark" size={15} fill />
                      </span>{/if}
                    {#if next && next.kind !== 'again' && next.chapter.id === c.id}<span class="next">
                        Next
                      </span>{/if}
                  </button>
                  {#if canDownload && !selected.length}
                    <DownloadButton
                      kind="chapter"
                      targetId={c.id}
                      label={c.name}
                      accent="var(--mode-manga)"
                    />
                  {/if}
                </div>
              {/snippet}
            </VirtualGrid>
          </div>
        {/if}
      {:else if tab === 'details' && manga}
        <dl class="details">
          <div>
            <dt>Author</dt>
            <dd>{manga.author ?? 'Unknown'}</dd>
          </div>
          {#if manga.artist && manga.artist !== manga.author}<div>
              <dt>Artist</dt>
              <dd>{manga.artist}</dd>
            </div>{/if}
          <div>
            <dt>Status</dt>
            <dd>{statusLabel(manga.status)}</dd>
          </div>
          <div>
            <dt>Source</dt>
            <dd>{manga.sourceName}</dd>
          </div>
          <div>
            <dt>Chapters</dt>
            <dd>{chapters.length}</dd>
          </div>
          <div>
            <dt>Read</dt>
            <dd>{readCount} of {chapters.length}</dd>
          </div>
          {#if manga.dateAdded}<div>
              <dt>Added</dt>
              <dd>{shortDate(manga.dateAdded)}</dd>
            </div>{/if}
          {#if manga.lastUpdate}<div>
              <dt>Last update</dt>
              <dd>{shortDate(manga.lastUpdate)}</dd>
            </div>{/if}
        </dl>
        <SeriesStats mangaId={id} unread={chapters.filter((c) => !c.read).length} />
        {#if manga.description}
          <section class="desc">
            <h2 class="t-overline">About</h2>
            <p>{manga.description}</p>
          </section>
        {/if}
      {:else if tab === 'relations'}
        <div class="rel">
          {#if byAuthor.length}
            <section>
              <h2 class="t-headline">More from {manga?.author} in your library</h2>
              <div class="grid" use:gridNav>
                {#each byAuthor as e (e.id)}
                  <MangaCard
                    id={e.id}
                    title={e.title}
                    thumbnailUrl={e.thumbnailUrl}
                    href={mangaHref(e.id)}
                    unread={e.unread}
                    subtitle={e.sourceName}
                  />
                {/each}
              </div>
            </section>
          {/if}
          {#if sameSource.length}
            <section>
              <h2 class="t-headline">Also from {manga?.sourceName}</h2>
              <div class="grid" use:gridNav>
                {#each sameSource as e (e.id)}
                  <MangaCard
                    id={e.id}
                    title={e.title}
                    thumbnailUrl={e.thumbnailUrl}
                    href={mangaHref(e.id)}
                    unread={e.unread}
                    subtitle={e.author ?? undefined}
                  />
                {/each}
              </div>
            </section>
          {/if}
          {#if !byAuthor.length && !sameSource.length}
            <EmptyState
              icon="layers"
              title="Nothing related yet"
              message="Titles by the same author or from the same source show up here once they're in your library."
            />
          {/if}
        </div>
      {/if}
    </div>
  </div>

  <SelectionBar count={selected.length} onclear={clear}>
    <Button size="sm" variant="ghost" icon="check-circle" onclick={() => (setRead(selected, true), clear())}>
      Read
    </Button>
    {#if canDownload}
      <Button
        size="sm"
        variant="ghost"
        icon="download"
        onclick={() => (void downloads.enqueue('chapter', [...selected]), clear())}
      >
        Download
      </Button>
    {/if}
    <Button size="sm" variant="ghost" icon="circle-x" onclick={() => (setRead(selected, false), clear())}>
      Unread
    </Button>
    <Button
      size="sm"
      variant="ghost"
      icon="bookmark"
      onclick={() => (setBookmark(selected, !allBookmarked), clear())}
    >
      {allBookmarked ? 'Unbookmark' : 'Bookmark'}
    </Button>
    {#if selected.length === 1}
      <Button
        size="sm"
        variant="ghost"
        icon="list-checks"
        onclick={() => {
          const c = selChapters[0];
          if (c) void markPrevious(c);
          clear();
        }}
      >
        Mark previous read
      </Button>
    {/if}
  </SelectionBar>

  <CategoryPicker
    bind:open={pickerOpen}
    title={manga?.inLibrary ? 'Edit categories' : 'Add to library'}
    action={manga?.inLibrary ? 'Save' : 'Add'}
    initial={manga?.categoryIds ?? []}
    onsave={(cats) => {
      if (manga?.inLibrary) {
        manga = { ...manga, categoryIds: cats };
        void api.setMangaCategories([id], cats).then(() => library.load());
      } else void setFavorite(true, cats);
    }}
  />
  {#if manga}
    <DuplicateSheet
      bind:open={duplicatesOpen}
      title={libraryTitle(manga.title, 'manga')}
      matches={duplicates}
      onproceed={proceedAdd}
    />
    <EditMangaSheet bind:open={editOpen} {manga} onsaved={() => void load(true)} />
  {/if}
  <TitlePageEditor bind:open={editorOpen} kind="manga" />
  {#if account.active && manga}
    <RecommendSheet bind:open={recommendOpen} owner="manga" {id} title={libraryTitle(manga.title, 'manga')} />
  {/if}
{/if}

<style>
  .tracking-chips {
    margin-top: 12px;
  }
  .titlebar {
    margin-top: 4px;
  }
  /* Share and ⋯ at the top right of the hero, in one capsule. */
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
    color: var(--mode-accent);
  }
  .topright.white {
    color: var(--color-text);
  }
  .topright :global(.ib) {
    background: none;
    box-shadow: none;
    color: inherit;
  }
  .missing {
    padding: calc(var(--layout-titlebar) + 48px) var(--page-x);
  }
  /* Hero: the cover's colours under a dark frosted scrim (dark in every theme), cover and title over it. */
  .head {
    --hero-base: var(--color-bg);
    --color-text: #fff;
    --color-text-2: rgb(255 255 255 / 0.8);
    --color-text-3: rgb(255 255 255 / 0.6);
    --color-hairline: rgb(255 255 255 / 0.14);
    --color-separator: rgb(255 255 255 / 0.16);
    --color-hover: rgb(255 255 255 / 0.14);
    --color-fill: rgb(255 255 255 / 0.12);
    --color-fill-2: rgb(255 255 255 / 0.2);
    --color-accent-text: var(--mode-accent);
    position: relative;
    padding: calc(var(--layout-titlebar) + 40px) var(--page-x) 36px;
    overflow: hidden;
    isolation: isolate;
    background: #0b0a1c;
    color: var(--color-text);
  }
  :global([data-theme='light']) .head {
    --hero-base: #0b0a1c;
    border-radius: 0 0 var(--radius-xl) var(--radius-xl);
    margin-bottom: 18px;
  }
  .backdrop {
    position: absolute;
    inset: 0;
    z-index: -2;
    opacity: 0.7;
  }
  .head::after {
    content: '';
    position: absolute;
    inset: 0;
    z-index: -1;
    background:
      radial-gradient(
        900px 500px at 78% 20%,
        color-mix(in srgb, var(--mode-accent) 20%, transparent),
        transparent 62%
      ),
      linear-gradient(0deg, var(--hero-base) 0%, transparent 46%),
      linear-gradient(90deg, rgb(11 10 28 / 0.9) 0%, rgb(11 10 28 / 0.55) 44%, rgb(11 10 28 / 0.15) 76%),
      linear-gradient(180deg, rgb(11 10 28 / 0.5) 0%, transparent 22%);
  }
  .inner {
    display: grid;
    grid-template-columns: clamp(160px, 15vw, 220px) 1fr;
    gap: clamp(24px, 3vw, 40px);
    align-items: end;
    max-width: var(--layout-contentMax);
    margin: 0 auto;
  }
  .cover {
    border-radius: var(--radius-lg);
    --art-radius: var(--radius-lg);
    overflow: hidden;
    box-shadow:
      0 30px 60px -20px rgb(0 0 0 / 0.8),
      0 0 0 1px rgb(255 255 255 / 0.1);
    transform: rotate(-1deg);
    animation: yorin-fade-up 0.6s var(--ease-spring) both;
  }
  .info {
    display: flex;
    flex-direction: column;
    gap: 12px;
    max-width: 820px;
    animation: yorin-fade-up 0.6s 60ms var(--ease-out) both;
  }
  .info h1 {
    font-size: clamp(34px, 4vw, 56px);
    font-weight: 900;
    line-height: 0.98;
    letter-spacing: -0.025em;
    text-shadow: 0 2px 30px rgb(0 0 0 / 0.3);
  }
  .eyebrow {
    display: flex;
    align-items: center;
    gap: 6px;
    font-size: 12px;
    font-weight: 800;
    letter-spacing: 0.14em;
    text-transform: uppercase;
    color: var(--mode-accent, var(--color-accent-text));
  }
  /* The other name (the original while English titles are on). */
  .alt-title {
    margin: -4px 0 0;
    font-size: 15px;
    color: var(--color-text-2);
  }
  .tags {
    display: flex;
    flex-wrap: wrap;
    gap: 6px;
    margin: 0;
  }
  .tag {
    display: inline-flex;
    align-items: center;
    height: 26px;
    padding: 0 11px;
    border-radius: var(--radius-pill);
    background: rgb(255 255 255 / 0.1);
    backdrop-filter: var(--glass-blur);
    -webkit-backdrop-filter: var(--glass-blur);
    box-shadow: inset 0 0 0 1px rgb(255 255 255 / 0.06);
    font-size: 12.5px;
    font-weight: 600;
    color: rgb(237 234 255);
    white-space: nowrap;
  }
  .tag.genre {
    background: color-mix(in srgb, var(--mode-accent) 18%, rgb(255 255 255 / 0.06));
  }
  .synopsis {
    font-size: 15px;
    line-height: 1.6;
    max-width: 640px;
    color: rgb(255 255 255 / 0.82);
  }
  .more,
  .link {
    align-self: flex-start;
    border: none;
    background: none;
    padding: 0;
    color: var(--color-accent-text);
    font-weight: 700;
    font-size: 13px;
  }
  .more {
    margin-top: -8px;
  }
  .actions {
    display: flex;
    align-items: center;
    gap: 10px;
    flex-wrap: wrap;
    margin-top: 6px;
  }
  .actions :global(.btn.lg) {
    --h: 48px;
  }
  /* The glass buttons beside Read: a light frosted fill and a clear edge, so they stand out over dark and busy
     covers in every theme (a dark tint vanished on dark art). */
  .actions :global(.glass) {
    background: rgb(255 255 255 / 0.16);
    box-shadow:
      0 0 0 1px rgb(255 255 255 / 0.3) inset,
      0 6px 18px -8px rgb(0 0 0 / 0.6);
    font-weight: 700;
  }
  .actions :global(.glass:hover:not(:disabled)) {
    background: rgb(255 255 255 / 0.26);
  }
  .actions :global(.btn.mode) {
    padding: 0 26px;
    font-weight: 800;
    transition:
      transform var(--dur-lift) var(--ease-lift),
      box-shadow var(--dur-slow) var(--ease-out);
  }
  .actions :global(.btn.mode:hover:not(:disabled)) {
    transform: translateY(-2px);
  }
  .actions :global(.ib) {
    width: 48px;
    height: 48px;
  }
  .actions :global(.spinning .yorin-icon) {
    animation: spin 0.9s linear infinite;
  }
  @keyframes spin {
    to {
      transform: rotate(360deg);
    }
  }
  .body {
    padding: 22px var(--page-x) 96px;
    max-width: var(--layout-contentMax);
    margin: 0 auto;
    display: flex;
    flex-direction: column;
    gap: 18px;
  }
  .bar {
    position: relative;
  }
  .tools {
    position: absolute;
    right: 0;
    top: -4px;
    display: flex;
    align-items: center;
    gap: 4px;
  }
  .filter {
    width: 220px;
  }
  .sk {
    display: grid;
    grid-template-columns: repeat(auto-fill, minmax(420px, 1fr));
    gap: 8px 24px;
  }
  .none {
    padding: 24px 0;
  }
  .ch {
    display: flex;
    align-items: center;
    gap: 16px;
    height: 58px;
    padding: 0 14px;
    border: none;
    border-radius: 16px;
    background: none;
    text-align: left;
    min-width: 0;
    transition: background var(--dur-fast);
  }
  .ch:hover {
    background: var(--color-hover);
  }
  .ch.sel {
    background: color-mix(in srgb, var(--mode-accent, var(--color-primary)) 14%, transparent);
  }
  .num {
    width: 36px;
    flex: none;
    font-size: 15px;
    font-weight: 700;
    color: var(--color-text-2);
    text-align: right;
  }
  .tick {
    width: 22px;
    height: 22px;
    margin: 0 7px;
    flex: none;
    border-radius: 50%;
    display: grid;
    place-items: center;
    color: transparent;
    box-shadow: inset 0 0 0 1.5px var(--color-text-3);
  }
  .tick.on {
    background: var(--mode-accent, var(--color-primary));
    color: var(--mode-on, #fff);
    box-shadow: none;
  }
  .ch-main {
    flex: 1;
    min-width: 0;
    display: flex;
    flex-direction: column;
  }
  .ch-name {
    font-weight: 600;
    font-size: 14px;
    white-space: nowrap;
    overflow: hidden;
    text-overflow: ellipsis;
  }
  .ch-sub {
    font-size: 12px;
    color: var(--color-text-2);
    white-space: nowrap;
    overflow: hidden;
    text-overflow: ellipsis;
  }
  .dot {
    margin: 0 5px;
    opacity: 0.6;
  }
  .prog {
    color: var(--mode-accent, var(--color-accent-text));
    font-weight: 600;
  }
  .read .ch-name,
  .read .num {
    color: var(--color-text-3);
    font-weight: 500;
  }
  .bm {
    color: var(--mode-accent, var(--color-accent-text));
    display: grid;
  }
  .next {
    height: 22px;
    padding: 0 9px;
    border-radius: 11px;
    background: color-mix(in srgb, var(--mode-accent, var(--color-primary)) 18%, transparent);
    color: var(--mode-accent, var(--color-accent-text));
    font-size: 11.5px;
    font-weight: 700;
    line-height: 22px;
  }
  .details {
    display: grid;
    grid-template-columns: repeat(auto-fill, minmax(220px, 1fr));
    gap: 12px;
    margin: 0;
  }
  .details div {
    padding: 14px 16px;
    border-radius: var(--radius-lg);
    background: var(--color-card);
  }
  dt {
    font-size: 12px;
    color: var(--color-text-2);
  }
  dd {
    margin: 2px 0 0;
    font-weight: 600;
  }
  .desc {
    display: flex;
    flex-direction: column;
    gap: 8px;
    max-width: 760px;
  }
  .desc p {
    font-size: 15px;
    line-height: 1.6;
    user-select: text;
  }
  .rel {
    display: flex;
    flex-direction: column;
    gap: 32px;
  }
  .rel section {
    display: flex;
    flex-direction: column;
    gap: 14px;
  }
  .grid {
    display: grid;
    grid-template-columns: repeat(auto-fill, minmax(150px, 1fr));
    gap: 24px 20px;
  }
  .chwrap {
    display: flex;
    align-items: center;
    gap: 2px;
    min-width: 0;
  }
  .chwrap .ch {
    flex: 1;
    min-width: 0;
  }
</style>
