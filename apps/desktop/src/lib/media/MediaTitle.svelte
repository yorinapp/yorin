<script lang="ts">
  import { page as navPage } from '$app/state';
  import { navMemory } from '$lib/shell/navMemory.svelte';
  import { cardHref, interceptOpen } from './open';
  import { downloads } from '$lib/downloads/store.svelte';
  import ContinueHint from '$lib/downloads/ContinueHint.svelte';
  import TrackingChips from '$lib/tracking/TrackingChips.svelte';
  import { goto } from '$app/navigation';
  import { api, errorText } from '$lib/api';
  import Button from '$lib/ds/components/Button.svelte';
  import EmptyState from '$lib/ds/components/EmptyState.svelte';
  import Icon from '$lib/ds/components/Icon.svelte';
  import IconButton from '$lib/ds/components/IconButton.svelte';
  import Skeleton from '$lib/ds/components/Skeleton.svelte';
  import Toggle from '$lib/ds/components/Toggle.svelte';
  import { contextMenu, menuState, type MenuItem } from '$lib/ds/components/contextmenu.svelte';
  import RecommendSheet from '$lib/account/RecommendSheet.svelte';
  import { account } from '$lib/account/store.svelte';
  import { keys } from '$lib/keys/scopes.svelte';
  import Cover from '$lib/manga/Cover.svelte';
  import CoverBackdrop from '$lib/manga/CoverBackdrop.svelte';
  import MangaCard from '$lib/manga/MangaCard.svelte';
  import { openMenu } from '$lib/manga/menu';
  import { ui } from '$lib/stores/ui.svelte';
  import EpisodeList from './EpisodeList.svelte';
  import MediaCategoryPicker from './MediaCategoryPicker.svelte';
  import MediaQuickCategories from './MediaQuickCategories.svelte';
  import { explicitStatus } from './library-view';
  import { saveCategoryChange } from './status';
  import SourcePicker from './SourcePicker.svelte';
  import DownloadChooser from './DownloadChooser.svelte';
  import MovieDownload from './MovieDownload.svelte';
  import AniListMatchSheet from './AniListMatchSheet.svelte';
  import { shortLang } from './languages';
  import { streamMemory } from './stream-memory.svelte';
  import { settings } from '$lib/settings/settings.svelte';
  import {
    accentStyle,
    episodeCode,
    formatLeft,
    formatRuntime,
    kindStyle,
    nextUp,
    plural,
    watchHref,
  } from './format';
  import { mediaApi } from './index';
  import { TitleLoader } from './title-loader.svelte';
  import { infoRows, nextEpisodeText, otherTitles, ratingsOf, siteMark } from './title-info';
  import { ago } from '$lib/account/format';
  import { libraryOtherTitle, libraryTitle } from '$lib/tracking/titles';
  import TitleBar from '$lib/titlepage/TitleBar.svelte';
  import TitlePageEditor from '$lib/titlepage/TitlePageEditor.svelte';
  import {
    layoutFor,
    menuItems as titleMenuItems,
    otherTitle,
    pinned,
    shownButtons,
    visibleMenu,
    type TitleAction,
    type TitleButton,
  } from '$lib/titlepage/layout';
  import Suggestions from '$lib/suggestions/Suggestions.svelte';
  import { seeAllHref } from '$lib/suggestions/logic';
  import { visibleRows } from '$lib/suggestions/prefs';
  import SourceMark from './SourceMark.svelte';
  import { kindForChoiceKey, lineSource, sourceOfChoice } from './watch-source';
  import type { Episode, MediaCard, MediaCategory, StreamOption, WatchChoice, WatchChoices } from './types';

  /**
   * The anime, TV and movie pages: a tall backdrop (the poster's colours when there is none) fading into the page,
   * the poster and the title's logo (else its name) over it, one compact meta line, an expandable description and
   * one row of actions (Play, Where to watch, Download, Library, Trailer, More). Below: secondary actions and
   * trackers, then seasons and episodes, cast and crew, More like this and the details.
   */
  let { id }: { id: number } = $props();
  /** Images that failed to load: their placeholder shows instead (never a broken-image icon). */
  let failedImg = $state<Record<string, true>>({});

  const loader = new TitleLoader(mediaApi, errorText);
  const d = $derived(loader.details);
  const episodes = $derived(loader.episodes);
  const loadError = $derived(loader.loadError);
  const refreshing = $derived(loader.refreshing);
  let similar = $state<MediaCard[] | null>(null);
  let expanded = $state(false);
  let descEl = $state<HTMLParagraphElement>();
  let descClamped = $state(false);
  // "See more" only when the clamp actually hides text (re-measured on resize).
  $effect(() => {
    const el = descEl;
    if (!el) return;
    const measure = () => (descClamped = el.scrollHeight > el.clientHeight + 1);
    measure();
    const ro = new ResizeObserver(measure);
    ro.observe(el);
    return () => ro.disconnect();
  });
  /** The logo failed to load: the text title shows instead. */
  let logoFailed = $state(false);
  let category = $state<'sub' | 'dub'>('sub');
  let pickerOpen = $state(false);
  let pickerEpisode = $state<Episode | null>(null);
  /** The picker was opened by Play (a single stream plays at once) rather than by Sources. */
  let pickerAuto = $state(false);
  let categoriesOpen = $state(false);
  let editorOpen = $state(false);
  let episodeList = $state<ReturnType<typeof EpisodeList>>();
  /** The quick status and categories popover beside "In library", and the categories it names the status from. */
  let quickOpen = $state(false);
  let quickAt = $state({ x: 0, y: 0 });
  let allCats = $state<MediaCategory[]>([]);
  $effect(() => {
    if (d?.favorite)
      void mediaApi
        .categories()
        .then((c) => (allCats = c))
        .catch(() => {});
  });
  const titleStatus = $derived(d ? explicitStatus(d.categoryIds, allCats) : null);
  function openQuick(e: MouseEvent) {
    const r = (e.currentTarget as HTMLElement).getBoundingClientRect();
    quickAt = { x: r.left, y: r.bottom + 6 };
    quickOpen = !quickOpen;
  }
  /** "Watching from" (anime): the choices and the current one; reloaded after a switch. */
  let watch = $state<WatchChoices | null>(null);
  let switching = $state(false);
  let matchOpen = $state(false);
  const watchChoice = $derived(watch?.choices.find((c) => c.key === watch?.current) ?? null);
  const watchName = $derived(watchChoice?.name ?? 'All sources');

  /** A Stremio title found to be anime while it is in the library as TV or a movie: "Move to Anime". */
  let offerAnime = $state(false);
  let moving = $state(false);
  let checkedFor = -1;
  $effect(() => {
    const current = id;
    if (!d || d.id !== current || d.provider !== 'stremio' || d.kind === 'anime' || checkedFor === current)
      return;
    checkedFor = current;
    offerAnime = false;
    void mediaApi
      .detectAnime(current)
      .then((c) => current === id && (offerAnime = c.offerMove))
      .catch(() => {});
  });

  async function moveToAnime() {
    moving = true;
    try {
      await mediaApi.moveToAnime(id);
      offerAnime = false;
      await load(true);
      ui.toast({ title: 'Moved to Anime', detail: d?.title });
    } catch (e) {
      ui.toast({ title: "Couldn't move it to Anime", detail: errorText(e), tone: 'danger' });
    } finally {
      moving = false;
    }
  }

  $effect(() => {
    const current = id;
    watch = null;
    void mediaApi
      .watchChoices(current)
      .then((w) => current === id && (watch = w))
      .catch(() => {});
  });

  /** Moves the title to the picked source; a source without it says so and leaves it where it was. */
  async function switchTo(c: WatchChoice) {
    if (switching || c.key === watch?.current) return;
    switching = true;
    const before = watchName;
    try {
      await mediaApi.switchSource(id, c.key);
      watch = await mediaApi.watchChoices(id);
      await load(true);
      ui.toast({ title: `Watching from ${c.name}`, detail: d?.title });
    } catch (e) {
      ui.toast({ title: `${errorText(e)}. Still watching from ${before}.`, tone: 'danger' });
    } finally {
      switching = false;
    }
  }
  let trackingOpen = $state(false);
  let trackedOn = $state(0);
  let recommendOpen = $state(false);
  let allCast = $state(false);
  let similarFor = -1;

  const load = (quiet = false) => loader.load(quiet);

  async function refresh() {
    try {
      const n = await loader.refresh();
      if (n !== null) ui.toast({ title: n ? plural(n, 'new episode') : 'Up to date', detail: d?.title });
    } catch (e) {
      ui.toast({ title: 'Could not refresh', detail: errorText(e), tone: 'danger' });
    }
  }

  $effect(() => {
    const current = id;
    similar = null;
    similarFor = -1;
    logoFailed = false;
    allCast = false;
    expanded = false;
    void loader.show(current);
    let off: (() => void) | undefined;
    let gone = false;
    void mediaApi
      .onLibraryChanged(() => current === loader.id && void load(true))
      .then((u) => (gone ? u() : (off = u)));
    return () => {
      gone = true;
      off?.();
    };
  });

  const kind = $derived(d?.kind ?? 'anime');
  const style = $derived(kindStyle[kind]);
  const isMovie = $derived(kind === 'movie');
  // More like this (movies, TV): asked once the title has loaded.
  $effect(() => {
    if (!d || d.id !== id || d.kind === 'anime' || similar !== null || similarFor === id) return;
    const current = id;
    similarFor = current;
    void mediaApi
      .similar(current)
      .then((s) => current === id && (similar = s))
      .catch(() => current === id && (similar = []));
  });
  const wideHero = $derived(isMovie && !!d?.backgroundUrl);
  const showLogo = $derived(!!d?.logoUrl && !logoFailed);
  const directors = $derived(d ? (d.directors.length ? d.directors : d.director ? [d.director] : []) : []);
  const writers = $derived(d?.writers ?? []);

  const up = $derived(nextUp(episodes));
  const movieEp = $derived(isMovie ? (episodes[0] ?? null) : null);
  /** What Play plays: the movie, or the next episode up. The header's actions work on it for every kind. */
  const mainEp = $derived(isMovie ? movieEp : (up?.episode ?? null));
  const playLabel = $derived.by(() => {
    if (isMovie) {
      if (!movieEp) return 'Play';
      if (movieEp.seen) return 'Play · Watched';
      if (movieEp.positionMs > 30_000 && movieEp.durationMs)
        return `Resume · ${formatLeft(movieEp.durationMs - movieEp.positionMs)}`;
      return 'Play';
    }
    if (!up) return 'Play';
    const code = episodeCode(kind, up.episode);
    return up.resume ? `Resume ${code}` : `Play ${code}`;
  });

  /** year · runtime or seasons · certification: the compact line under the title. */
  const metaLine = $derived.by(() => {
    if (!d) return [] as string[];
    const out: (string | null | undefined)[] = [];
    const seasons = new Set(episodes.map((e) => e.season).filter((s) => s > 0)).size;
    if (kind === 'tv') out.push(d.yearRange ?? (d.year ? String(d.year) : null));
    else out.push(d.year ? String(d.year) : null);
    if (kind === 'movie') out.push(formatRuntime(d.runtimeMinutes));
    else if (kind === 'tv') {
      out.push(
        seasons > 1 ? plural(seasons, 'season') : episodes.length ? plural(episodes.length, 'episode') : null,
      );
      out.push(formatRuntime(d.runtimeMinutes));
    } else {
      out.push(episodes.length ? plural(episodes.length, 'episode') : null);
      out.push(d.studio);
    }
    out.push(d.certification);
    return out.filter((x): x is string => !!x);
  });
  const statusBadge = $derived(
    d && !isMovie && (d.status === 'Airing' || d.status === 'Upcoming') ? d.status : null,
  );

  function autoMenu(e: MouseEvent) {
    const own = downloads.prefs.auto.rollingTitles?.[String(id)];
    const auto = downloads.prefs.auto;
    const r = (e.currentTarget as HTMLElement).getBoundingClientRect();
    const set = (v: number | null) =>
      void downloads.setPrefs((p) => {
        const titles = { ...(p.auto.rollingTitles ?? {}) };
        if (v == null) delete titles[String(id)];
        else titles[String(id)] = v;
        p.auto.rollingTitles = titles;
      });
    const def = auto.rollingEpisodes ? `next ${auto.rollingCount ?? 2}` : 'off';
    menuState.show(
      [
        { label: `Default (${def})`, icon: own == null ? 'check' : undefined, run: () => set(null) },
        { label: 'Off for this show', icon: own === 0 ? 'check' : undefined, run: () => set(0) },
        { separator: true },
        ...[1, 2, 3, 5].map((k) => ({
          label: `Keep the next ${k} downloaded`,
          icon: own === k ? 'check' : undefined,
          run: () => set(k),
        })),
      ],
      r.left,
      r.bottom + 4,
    );
  }
  const autoCount = $derived.by(() => {
    const own = downloads.prefs.auto.rollingTitles?.[String(id)];
    const auto = downloads.prefs.auto;
    return own ?? (auto.rollingEpisodes ? (auto.rollingCount ?? 2) : 0);
  });

  /** Straight to the player: on `stream`, or on the one Play picks (language, remembered source, quality). */
  function go(e: Episode | null, stream: StreamOption | null = null) {
    if (!e) {
      ui.toast({ title: 'Nothing to play yet', detail: 'Refresh to load the episodes.' });
      return;
    }
    void goto(watchHref(e.id, { stream: stream?.id, category: d?.hasDub ? category : null }));
  }

  /**
   * Play (Settings › When I press Play): "Always ask" opens Where to watch here; "Continue with last source" goes to
   * the player, which starts the title's last source (or opens Where to watch with a note when it can't); "Play the
   * best stream" goes straight to the player.
   */
  function play(e: Episode | null) {
    // A source picked in "Watching from" is the choice: Play goes straight to it (Sources still lists all).
    const chosenSource = watch?.current?.startsWith('source:') ?? false;
    const behavior = settings.value.player.playPress;
    if (!e || chosenSource || behavior === 'best') return go(e);
    if (behavior === 'continue') {
      void goto(watchHref(e.id, { category: d?.hasDub ? category : null, press: 'play', media: id }));
      return;
    }
    pickerEpisode = e;
    pickerAuto = true;
    pickerOpen = true;
  }

  /** Sources: always the list. */
  function pick(e: Episode | null) {
    if (!e) return;
    pickerEpisode = e;
    pickerAuto = false;
    pickerOpen = true;
  }

  const titleLangs = $derived(streamMemory.title(id));
  /** The stream that played last for this title (movie Streams panel). */
  const lastTrait = $derived(streamMemory.lastTrait(id));
  const qualityOf = (r: number | null) => (!r ? null : r >= 2160 ? '4K' : `${r}p`);
  /**
   * The side column (Streams, About, Also known as, Your library, Links): beside the page on wide windows, under it
   * otherwise. "Your library" always has something, so every loaded title has one.
   */
  const hasSide = $derived(!!d);
  const aboutRows = $derived(d ? infoRows(d, episodes.length) : []);
  const ratings = $derived(d ? ratingsOf(d) : []);
  const altTitles = $derived(d ? otherTitles(d) : []);
  const nextEp = $derived(d?.info.nextEpisode && !isMovie ? nextEpisodeText(d.info.nextEpisode) : null);
  const seenCount = $derived(episodes.filter((e) => e.seen).length);
  /** `Oct 27, 2026` for an epoch ms, in local time. */
  const dayText = (ms: number) =>
    new Date(ms).toLocaleDateString('en-US', { month: 'short', day: 'numeric', year: 'numeric' });

  async function toggleLibrary() {
    if (!d) return;
    const on = !d.favorite;
    await mediaApi.setFavorite(id, on, on ? d.categoryIds : []);
    await load(true);
    // A Stremio show that is anime goes into the Anime library (the core checks before adding).
    const asAnime = on && d?.kind === 'anime' && kind !== 'anime';
    ui.toast({
      title: on ? (asAnime ? 'Added to Anime' : 'Added to your library') : 'Removed from your library',
      detail: d ? libraryTitle(d.title, d.kind) : undefined,
      tone: on ? 'success' : 'default',
      action: on ? { label: 'Categories', run: () => (categoriesOpen = true) } : undefined,
    });
  }

  async function setSeen(ids: number[], seen: boolean) {
    await mediaApi.setEpisodesSeen(ids, seen);
    await load(true);
  }

  // ── Title page layout (Settings › Appearance › Title pages) ──
  const pageKind = $derived(kind === 'anime' ? 'anime' : 'movies');
  const layout = $derived(layoutFor(settings.value.titlePages, pageKind));

  function share() {
    const url = d?.webUrl;
    if (url) void navigator.clipboard?.writeText(url).then(() => ui.toast({ title: 'Link copied' }));
  }

  /** What each action does for this title; an action without a button here isn't offered. */
  const actionButtons = $derived.by(() => {
    const out: Partial<Record<TitleAction, TitleButton>> = {};
    if (!d) return out;
    const m = d;
    out.library = {
      label: m.favorite ? 'In library' : 'Library',
      icon: m.favorite ? 'check' : 'heart',
      active: m.favorite,
      onclick: () => void toggleLibrary(),
    };
    out.tracking = {
      label: trackedOn > 0 ? `Tracking · ${trackedOn}` : 'Track',
      icon: 'list-checks',
      active: trackedOn > 0,
      title: 'Sync your progress with AniList, Trakt, Simkl and other trackers',
      onclick: () => (trackingOpen = true),
    };
    if (m.trailerUrl)
      out.trailer = { label: 'Trailer', icon: 'film', onclick: () => void api.openExternal(m.trailerUrl!) };
    if (m.webUrl) {
      out.webView = {
        label: 'WebView',
        icon: 'globe',
        title: 'Open in browser',
        onclick: () => void api.openExternal(m.webUrl!),
      };
      out.share = { label: 'Share', icon: 'share', title: 'Copy the link', onclick: share };
    }
    // Shows and anime download in bulk and select episodes; a movie's Download is the pill beside Play.
    if (!isMovie && episodeList) {
      out.download = {
        label: 'Download',
        icon: 'download',
        onclick: (e) => episodeList?.openDownloadMenu(e),
      };
      out.selectChapters = {
        label: 'Select',
        icon: 'check-circle',
        onclick: () => episodeList?.toggleSelecting(),
      };
    }
    return out;
  });
  const offered = $derived(new Set(Object.keys(actionButtons) as TitleAction[]));
  const inBar = $derived(shownButtons(layout, offered));
  const topShare = $derived(layout.topShare && !!actionButtons.share);
  const otherName = $derived(
    d
      ? otherTitle(libraryTitle(d.title, kind), libraryOtherTitle(d.title, kind), layout.showOtherTitle)
      : null,
  );

  function moreMenu(e: MouseEvent) {
    if (!d) return;
    const m = d;
    const entries: Record<string, MenuItem | undefined> = {
      refresh: { label: 'Refresh', icon: 'refresh', run: () => void refresh() },
      markWatched: isMovie
        ? {
            label: movieEp?.seen ? 'Mark as unwatched' : 'Mark as watched',
            icon: movieEp?.seen ? 'circle-x' : 'check-circle',
            run: () => movieEp && void setSeen([movieEp.id], !movieEp.seen),
          }
        : {
            label: episodes.every((x) => x.seen) ? 'Mark all as unwatched' : 'Mark all as watched',
            icon: 'check-circle',
            run: () =>
              void setSeen(
                episodes.map((x) => x.id),
                !episodes.every((x) => x.seen),
              ),
          },
      recommendations:
        kind === 'anime' && visibleRows(settings.value.suggestions, false).recommended
          ? {
              label: 'Recommendations',
              icon: 'star',
              run: () =>
                void goto(
                  seeAllHref({
                    row: 'recommended',
                    kind: 'anime',
                    title: m.title,
                    mangaId: null,
                    source: null,
                    altTitles: [],
                  }),
                ),
            }
          : undefined,
      editCategories: m.favorite
        ? { label: 'Edit categories…', icon: 'tag', run: () => (categoriesOpen = true) }
        : undefined,
      tracking: { label: 'Tracking', icon: 'refresh', run: () => (trackingOpen = true) },
      recommend: account.active
        ? { label: 'Recommend to a friend…', icon: 'send', run: () => (recommendOpen = true) }
        : undefined,
      share: m.webUrl ? { label: 'Share', icon: 'share', run: share } : undefined,
      openBrowser: m.webUrl
        ? { label: 'Open in browser', icon: 'external', run: () => void api.openExternal(m.webUrl!) }
        : undefined,
    };
    const first = pinned(inBar, layout.topShare)
      .map((a): MenuItem | undefined => {
        const b = actionButtons[a];
        return b ? { label: b.title ?? b.label ?? a, icon: b.icon, run: () => b.onclick(e) } : undefined;
      })
      .filter((x): x is MenuItem => !!x);
    // An entry that is also a pinned action (Tracking, Share) isn't listed twice.
    const have = new Set(first.map((x) => ('label' in x ? x.label : '')));
    const rest = visibleMenu(
      layout,
      titleMenuItems(pageKind).map((x) => x.id),
    )
      .filter(
        (x) =>
          !(x === 'tracking' || x === 'share') || !pinned(inBar, layout.topShare).includes(x as TitleAction),
      )
      .map((x) => entries[x])
      .filter((x): x is MenuItem => !!x && !('label' in x && have.has(x.label)));
    openMenu(e, [
      ...first,
      ...rest,
      { separator: true },
      { label: 'Customize page…', icon: 'sliders', run: () => (editorOpen = true) },
    ]);
  }

  $effect(() =>
    keys.push('media-title', [
      { combo: 'Mod+R', run: () => void refresh(), label: 'Refresh' },
      { combo: 'P', run: () => play(isMovie ? movieEp : (up?.episode ?? null)), label: 'Play' },
    ]),
  );
  // Opened from Home and in the library: the sidebar shows it under Library.
  $effect(() => {
    if (d?.favorite) navMemory.claimForLibrary(navPage.url, settings.value.mode);
  });
</script>

{#if loadError}
  <div class="missing">
    <EmptyState icon="search" title="This title isn't here" message={loadError}>
      {#snippet actions()}<Button variant="primary" onclick={() => history.back()}>Go back</Button>{/snippet}
    </EmptyState>
  </div>
{:else}
  <div class="page" class:movie={isMovie} style={accentStyle(kind)}>
    <header class="hero" class:art={!!d?.backgroundUrl}>
      {#if d}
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
      <div class="backdrop" aria-hidden="true">
        {#if d?.backgroundUrl && !failedImg[d.backgroundUrl]}
          <img
            src={d.backgroundUrl}
            alt=""
            onerror={() => d?.backgroundUrl && (failedImg[d.backgroundUrl] = true)}
          />
        {:else}
          <div class="wash"><CoverBackdrop src={d?.thumbnailUrl ?? null} /></div>
        {/if}
      </div>
      <div class="inner" class:solo={wideHero}>
        <!-- A movie with a backdrop is all hero (logo, tags, Play); everything else shows its poster. -->
        {#if !wideHero}
          <div class="poster">
            {#if d}<Cover
                src={d.thumbnailUrl}
                seed={String(id)}
                title={libraryTitle(d.title, kind)}
                {kind}
              />{:else}<Skeleton ratio="2 / 3" radius="var(--radius-md)" />{/if}
          </div>
        {/if}
        <div class="info">
          {#if d}
            <span class="kind">{style.label}</span>
            {#if showLogo}
              <h1 class="logo-title">
                <img
                  class="logo"
                  src={d.logoUrl}
                  alt={libraryTitle(d.title, kind)}
                  onerror={() => (logoFailed = true)}
                />
              </h1>
            {:else}
              <h1 class="title">{libraryTitle(d.title, kind)}</h1>
            {/if}
            {#if otherName}
              <p class="alt-title">{otherName}</p>
            {/if}
            <!-- One row of glass pills: rating, year, length, studio, status, genres. -->
            <p class="tags">
              {#if d.rating}
                <span class="tag rating">
                  <Icon name="star" size={13} fill />
                  <b>{d.rating.value.toFixed(1)}</b>
                  <span class="src">{d.rating.source}</span>
                </span>
              {/if}
              {#each metaLine as m (m)}<span class="tag">{m}</span>{/each}
              {#if statusBadge}<span class="tag badge">{statusBadge}</span>{/if}
              {#if d.genres.length}<span class="tag">{d.genres.slice(0, 3).join(' · ')}</span>{/if}
            </p>
            {#if d.description}
              <p class="desc" class:clamp-3={!expanded} bind:this={descEl}>{d.description}</p>
              {#if descClamped || expanded}
                <button type="button" class="more" onclick={() => (expanded = !expanded)}>
                  {expanded ? 'Less' : 'More'}
                </button>
              {/if}
            {/if}

            <div class="actions">
              <button
                type="button"
                class="bigplay"
                onclick={() => play(mainEp)}
                use:contextMenu={[
                  { label: 'Choose source…', icon: 'layers', run: () => pick(mainEp) },
                  ...(mainEp
                    ? [
                        {
                          label: mainEp.seen ? 'Mark as unwatched' : 'Mark as watched',
                          icon: mainEp.seen ? 'circle-x' : 'check-circle',
                          run: () => void setSeen([mainEp.id], !mainEp.seen),
                        },
                      ]
                    : []),
                ]}
              >
                <Icon name="play" size={19} fill />
                <span>{playLabel}</span>
                {#if mainEp && !mainEp.seen && mainEp.positionMs > 0 && mainEp.durationMs > 0}
                  <span class="line" style:width="{(mainEp.positionMs / mainEp.durationMs) * 100}%"></span>
                {/if}
              </button>
              {#if mainEp}
                <button
                  type="button"
                  class="act"
                  onclick={() => pick(mainEp)}
                  title={titleLangs.length
                    ? `Available in ${titleLangs.map(shortLang).join(' · ')}`
                    : undefined}
                >
                  <Icon name="layers" size={17} />
                  <span>Where to watch</span>
                </button>
              {/if}
              {#if mainEp && isMovie}
                <MovieDownload mediaId={id} {kind} episodeId={mainEp.id} title={d.title} />
              {/if}
              {#if d.favorite}
                <button
                  type="button"
                  class="act quick"
                  class:on={quickOpen}
                  data-quick-anchor
                  aria-haspopup="dialog"
                  aria-expanded={quickOpen}
                  title="Status and categories"
                  onclick={openQuick}
                >
                  <Icon name="tag" size={16} />
                  <span class="st">{titleStatus ?? 'Status'}</span>
                  <Icon name="chevron-down" size={14} stroke={2.2} />
                </button>
              {/if}
            </div>
            <div class="titlebar"><TitleBar {layout} buttons={actionButtons} /></div>
          {:else}
            <Skeleton width="20%" />
            <Skeleton width="60%" height="44px" />
            <Skeleton width="40%" />
            <Skeleton width="70%" height="54px" />
          {/if}
        </div>
      </div>
    </header>

    <div class="body">
      {#if d}
        <div class="cols" class:has-side={hasSide}>
          <div class="main">
            {#if watch?.choices.length || offerAnime}
              <div class="notes">
                {#if watch?.choices.length}
                  <button
                    type="button"
                    class="watchfrom"
                    disabled={switching}
                    title="The source this show plays from"
                    onclick={(e) => {
                      const r = e.currentTarget.getBoundingClientRect();
                      menuState.show(
                        (watch?.choices ?? []).map((c) => ({
                          label: lineSource(c.name, kindForChoiceKey(c.key)),
                          icon: c.key === watch?.current ? 'check' : undefined,
                          run: () => void switchTo(c),
                        })),
                        r.left,
                        r.bottom + 4,
                      );
                    }}
                  >
                    <span class="wf-label">Watching from</span>
                    <span class="wf-name">
                      {#if switching}
                        Switching…
                      {:else if watchChoice}
                        <SourceMark {...sourceOfChoice(watchChoice)} />
                      {:else}
                        <Icon name="layers" size={17} />
                        <span class="wf-all">All sources</span>
                      {/if}
                    </span>
                    <Icon name="chevron-down" size={15} />
                  </button>
                {/if}
                {#if offerAnime && d?.kind !== 'anime'}
                  <div class="animeline">
                    <Icon name="anime" size={17} />
                    <span>This is an anime. Move it to Anime to watch it with your anime sources too.</span>
                    <button
                      type="button"
                      class="animemove"
                      disabled={moving}
                      onclick={() => void moveToAnime()}
                    >
                      {moving ? 'Moving…' : 'Move to Anime'}
                    </button>
                  </div>
                {/if}
              </div>
            {/if}

            <ContinueHint
              kind="media"
              {id}
              onopen={(eid) => {
                const e = episodes.find((x) => x.id === eid);
                if (e) go(e);
              }}
            />

            <div class="chips">
              {#if kind === 'anime' && watch && !watch.anilistLinked && d.provider !== 'anilist'}
                <button type="button" class="chip" onclick={() => (matchOpen = true)}>
                  <Icon name="link" size={15} /> Match with AniList
                </button>
              {/if}
              {#if !isMovie && d.favorite}
                <button
                  type="button"
                  class="chip"
                  class:on={autoCount > 0}
                  title="Keep the next unwatched episodes downloaded"
                  onclick={autoMenu}
                >
                  <Icon name="downloads" size={15} />
                  {autoCount > 0 ? `Auto-download · next ${autoCount}` : 'Auto-download'}
                </button>
              {/if}
              {#if d.webUrl}
                <button
                  type="button"
                  class="chip"
                  onclick={() => d?.webUrl && void api.openExternal(d.webUrl)}
                >
                  <Icon name="globe" size={15} /> Open in browser
                </button>
              {/if}
            </div>
            <div class="tracking-chips">
              <TrackingChips
                owner="media"
                localId={id}
                hideAdd
                bind:sheet={trackingOpen}
                bind:linked={trackedOn}
                oncaughtup={() => load(true)}
              />
            </div>

            {#if !isMovie}
              <section class="sec">
                {#if loader.fetchError && !refreshing}
                  <div class="fetch-error" role="alert">
                    <Icon name="alert" size={16} />
                    <span>Couldn't load the episodes from {d.sourceName}: {loader.fetchError}</span>
                    <Button size="sm" onclick={() => void refresh()}>Try again</Button>
                  </div>
                {/if}
                <EpisodeList
                  bind:this={episodeList}
                  mediaId={id}
                  {kind}
                  {episodes}
                  fallbackArt={d.backgroundUrl ?? d.thumbnailUrl}
                  seasonArt={d.seasons}
                  poster={d.thumbnailUrl}
                  hasDub={d.hasDub}
                  bind:category
                  loading={refreshing}
                  onplay={(e) => play(e)}
                  onpick={pick}
                  episodeLangs={(e) => streamMemory.episode(e.id)}
                  onseen={(ids, seen) => void setSeen(ids, seen)}
                  onprevious={(e) => void mediaApi.markPreviousSeen(e.id).then(() => load(true))}
                />
              </section>
            {/if}

            {#if d.cast.length || directors.length || writers.length}
              <section class="sec">
                <div class="sec-head">
                  <h2>Cast &amp; crew</h2>
                  {#if d.cast.length > 12}
                    <button type="button" class="link" onclick={() => (allCast = !allCast)}>
                      {allCast ? 'Show less' : `Show all ${d.cast.length}`}
                    </button>
                  {/if}
                </div>
                {#if directors.length || writers.length}
                  <dl class="crew">
                    {#if directors.length}
                      <div>
                        <dt>{directors.length > 1 ? 'Directors' : 'Director'}</dt>
                        <dd>{directors.join(', ')}</dd>
                      </div>
                    {/if}
                    {#if writers.length}
                      <div>
                        <dt>{kind === 'anime' ? 'Story' : writers.length > 1 ? 'Writers' : 'Writer'}</dt>
                        <dd>{writers.join(', ')}</dd>
                      </div>
                    {/if}
                  </dl>
                {/if}
                {#if d.cast.length}
                  <div class="cast" class:wrap={allCast}>
                    {#each allCast ? d.cast : d.cast.slice(0, 12) as c, i (i)}
                      <div class="person">
                        <span class="avatar" style:--h={(c.name.length * 37) % 360}>
                          {#if c.photoUrl && !failedImg[c.photoUrl]}<img
                              src={c.photoUrl}
                              alt=""
                              loading="lazy"
                              onerror={() => (failedImg[c.photoUrl!] = true)}
                            />{:else}{c.name
                              .split(' ')
                              .map((w) => w[0])
                              .slice(0, 2)
                              .join('')}{/if}
                        </span>
                        <span class="pn">{c.name}</span>
                        {#if c.role}<span class="pr">{c.role}</span>{/if}
                      </div>
                    {/each}
                  </div>
                {/if}
              </section>
            {/if}

            {#if kind !== 'anime'}
              <section class="sec">
                <div class="sec-head"><h2>More like this</h2></div>
                {#if similar === null}
                  <div class="similar-row">
                    {#each Array.from({ length: 7 }, (_, k) => k) as k (k)}
                      <Skeleton ratio="2 / 3" radius="var(--radius-md)" />
                    {/each}
                  </div>
                {:else if similar.length === 0}
                  <p class="none">Nothing similar found yet</p>
                {:else}
                  <div class="similar-row">
                    {#each similar as c (c.url)}
                      <!-- Not stored yet: open stores the row first (open.ts), so every card opens. -->
                      <div onclickcapture={interceptOpen(c)} role="presentation">
                        <MangaCard
                          id={c.url}
                          title={c.title}
                          thumbnailUrl={c.thumbnailUrl}
                          href={cardHref(c)}
                          subtitle={c.caption ?? (c.year ? String(c.year) : undefined)}
                          inLibrary={c.inLibrary}
                        />
                      </div>
                    {/each}
                  </div>
                {/if}
              </section>
            {:else if d}
              <!-- Anime: Recommended from AniList (ANIME), MangaUpdates is manga-only, MyAnimeList through Jikan. -->
              <section class="sec"><Suggestions kind="anime" title={d.title} /></section>
            {/if}
          </div>

          {#if hasSide}
            <aside class="side" aria-label="About this title">
              {#if isMovie && movieEp}
                <!-- Streams: what played last (remembered per title), every stream one click away, and the
                   "When I press Play" choice as "remember this source". The list itself loads only on demand. -->
                <section class="panel streams">
                  <div class="panel-head">
                    <h2>Streams</h2>
                    {#if titleLangs.length}<span class="hint">
                        {titleLangs.map(shortLang).join(' · ')}
                      </span>{/if}
                  </div>
                  {#if lastTrait}
                    <button type="button" class="stream on" onclick={() => play(movieEp)}>
                      <span class="s-ic mode-tile">{lastTrait.provider.slice(0, 2).toUpperCase()}</span>
                      <span class="s-main">
                        <b>{lastTrait.provider}</b>
                        <small>Played last{lastTrait.p2p ? ' · P2P' : ''}</small>
                      </span>
                      {#if qualityOf(lastTrait.resolution)}
                        <span class="q" class:hi={(lastTrait.resolution ?? 0) >= 2160}>
                          {qualityOf(lastTrait.resolution)}
                        </span>
                      {/if}
                    </button>
                  {/if}
                  <button type="button" class="stream" onclick={() => pick(movieEp)}>
                    <span class="s-ic"><Icon name="layers" size={16} /></span>
                    <span class="s-main">
                      <b>All streams</b>
                      <small>Sources, add-ons and plugins, best first</small>
                    </span>
                    <Icon name="forward" size={15} />
                  </button>
                  <div class="remember">
                    <span>Remember this source for next time</span>
                    <Toggle
                      label="Remember this source for next time"
                      checked={settings.value.player.playPress === 'continue'}
                      onchange={(v) =>
                        settings.set('player', {
                          ...settings.value.player,
                          playPress: v ? 'continue' : 'ask',
                        })}
                    />
                  </div>
                </section>
              {/if}
              <!-- About: scores, next episode, the facts as label/value rows, genres. Only what has data shows. -->
              {#if ratings.length || nextEp || aboutRows.length || d.genres.length || d.info.tagline}
                <section class="panel about">
                  <div class="panel-head">
                    <h2>About</h2>
                    {#if d.status}
                      <span
                        class="state"
                        class:live={d.status === 'Airing'}
                        class:soon={d.status === 'Upcoming'}
                      >
                        <i></i>{d.status}
                      </span>
                    {/if}
                  </div>
                  {#if ratings.length}
                    <div class="scores">
                      {#each ratings as r (r.source)}
                        <div class="score">
                          <span class="sv"><Icon name="star" size={13} fill />{r.value.toFixed(1)}</span>
                          <span class="ss">{r.source}</span>
                        </div>
                      {/each}
                    </div>
                  {/if}
                  {#if nextEp}
                    <div class="next">
                      <span class="next-ic"><Icon name="calendar" size={16} /></span>
                      <span class="next-main">
                        <small>Next · {nextEp.title}</small>
                        <b>{nextEp.when ?? 'Date to be announced'}</b>
                      </span>
                      {#if nextEp.relative}<span class="next-rel">{nextEp.relative}</span>{/if}
                    </div>
                  {/if}
                  {#if d.info.tagline}<p class="tagline">{d.info.tagline}</p>{/if}
                  {#if aboutRows.length}
                    <dl class="facts">
                      {#each aboutRows as r (r.label)}
                        <div>
                          <dt><Icon name={r.icon} size={14} />{r.label}</dt>
                          <dd>{r.value}</dd>
                        </div>
                      {/each}
                    </dl>
                  {/if}
                  {#if d.genres.length}
                    <div class="genres">
                      {#each d.genres as g (g)}<span class="genre">{g}</span>{/each}
                    </div>
                  {/if}
                </section>
              {/if}
              {#if altTitles.length}
                <section class="panel">
                  <div class="panel-head"><h2>Also known as</h2></div>
                  <ul class="alts">
                    {#each altTitles as t (t.value)}
                      <li><span class="al">{t.label}</span><span class="av">{t.value}</span></li>
                    {/each}
                  </ul>
                </section>
              {/if}
              <!-- Yours: library, progress, last watched, where it plays from, trackers. -->
              <section class="panel mine">
                <div class="panel-head"><h2>Your library</h2></div>
                <dl class="facts">
                  <div>
                    <dt><Icon name="heart" size={14} />Library</dt>
                    <dd>
                      {#if d.favorite}
                        {d.dateAdded ? `Since ${dayText(d.dateAdded)}` : 'In library'}
                      {:else}
                        <button type="button" class="inline" onclick={toggleLibrary}>Add to library</button>
                      {/if}
                    </dd>
                  </div>
                  {#if d.favorite && titleStatus}
                    <div>
                      <dt><Icon name="tag" size={14} />Status</dt>
                      <dd>
                        <button type="button" class="pill" data-quick-anchor onclick={openQuick}>
                          {titleStatus}
                        </button>
                      </dd>
                    </div>
                  {/if}
                  {#if !isMovie && episodes.length}
                    <div>
                      <dt><Icon name="check-circle" size={14} />Watched</dt>
                      <dd>
                        {seenCount} of {episodes.length}
                        <span class="bar">
                          <span style:width="{(seenCount / episodes.length) * 100}%"></span>
                        </span>
                      </dd>
                    </div>
                  {:else if isMovie && movieEp}
                    <div>
                      <dt><Icon name="check-circle" size={14} />Watched</dt>
                      <dd>{movieEp.seen ? 'Yes' : movieEp.positionMs > 30_000 ? 'Started' : 'Not yet'}</dd>
                    </div>
                  {/if}
                  {#if d.lastWatchedAt}
                    <div>
                      <dt><Icon name="history" size={14} />Last watched</dt>
                      <dd>{ago(d.lastWatchedAt)}</dd>
                    </div>
                  {/if}
                  <div>
                    <dt><Icon name="layers" size={14} />Plays from</dt>
                    <dd>
                      {#if !watch?.choices.length && d.sourceAddon}
                        <SourceMark
                          name={d.sourceAddon.name}
                          kind={d.sourceAddon.kind}
                          iconUrl={d.sourceAddon.iconUrl}
                        />
                      {:else}
                        {watch?.choices.length ? watchName : d.sourceName}
                      {/if}
                    </dd>
                  </div>
                  <div>
                    <dt><Icon name="list-checks" size={14} />Tracking</dt>
                    <dd>
                      <button type="button" class="inline" onclick={() => (trackingOpen = true)}>
                        {trackedOn > 0 ? plural(trackedOn, 'tracker') : 'Not tracked'}
                      </button>
                    </dd>
                  </div>
                </dl>
              </section>
              {#if d.links.length}
                <section class="panel">
                  <div class="panel-head"><h2>Links</h2></div>
                  <div class="sites">
                    {#each d.links as l (l.url)}
                      {@const m = siteMark(l.label)}
                      <button
                        type="button"
                        class="site"
                        title={l.url}
                        onclick={() => void api.openExternal(l.url)}
                      >
                        <span class="mark" style:--site={m.color} style:--ink={m.ink}>{m.mark}</span>
                        <span>{l.label}</span>
                        <Icon name="external" size={12} />
                      </button>
                    {/each}
                  </div>
                </section>
              {/if}
            </aside>
          {/if}
        </div>
      {/if}
    </div>
  </div>

  {#if d}
    <div style={accentStyle(kind)}>
      <AniListMatchSheet
        bind:open={matchOpen}
        mediaId={id}
        title={d.title}
        onlinked={() => {
          void mediaApi.watchChoices(id).then((w) => (watch = w));
          void load(true);
        }}
      />
      <SourcePicker
        bind:open={pickerOpen}
        mediaId={id}
        episodeId={pickerEpisode?.id ?? null}
        heading={isMovie
          ? `Where to watch ${d.title}`
          : `Where to watch ${pickerEpisode ? episodeCode(kind, pickerEpisode) : ''}`}
        category={d.hasDub ? category : null}
        autoplay={pickerAuto}
        onchoose={(s, picked) => {
          if (picked) streamMemory.markPicked(id);
          go(pickerEpisode, s);
        }}
      />
      <DownloadChooser category={d.hasDub ? category : null} />
      <TitlePageEditor bind:open={editorOpen} kind={pageKind} />
      <MediaCategoryPicker
        bind:open={categoriesOpen}
        title={libraryTitle(d.title, kind)}
        current={[d.categoryIds]}
        section={kind === 'anime' ? 'anime' : 'movies'}
        onsave={(change) =>
          void saveCategoryChange([{ id, categoryIds: d!.categoryIds }], change)
            .then(() => load(true))
            .catch((e) =>
              ui.toast({ title: 'Could not change the categories', detail: errorText(e), tone: 'danger' }),
            )}
      />
      <MediaQuickCategories
        bind:open={quickOpen}
        x={quickAt.x}
        y={quickAt.y}
        titles={[{ id, categoryIds: d.categoryIds }]}
        section={kind === 'anime' ? 'anime' : 'movies'}
        onchange={() => void load(true)}
      />
      {#if account.active}
        <RecommendSheet bind:open={recommendOpen} owner="media" {id} title={libraryTitle(d.title, kind)} />
      {/if}
    </div>
  {/if}
{/if}

<style>
  .missing {
    padding: calc(var(--layout-titlebar) + 48px) var(--page-x);
  }
  .page {
    position: relative;
    min-height: 100%;
  }

  /* ── Hero: the backdrop under a dark frosted scrim (dark in every theme), poster and title over its lower part ── */
  .hero {
    --hero-base: var(--color-bg);
    /* Text and controls over art are always light. */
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
    display: flex;
    align-items: flex-end;
    min-height: clamp(460px, 64vh, 680px);
    padding: calc(var(--layout-titlebar) + 40px) var(--page-x) 36px;
    box-sizing: border-box;
    overflow: hidden;
    background: #0b0a1c;
    color: var(--color-text);
  }
  /* A bit shorter than before so the title sits higher; the backdrop still fills it. */
  .page.movie .hero {
    min-height: clamp(460px, 62vh, 660px);
  }
  /* Light theme: the dark hero ends in a rounded edge above the light page. */
  :global([data-theme='light']) .hero {
    --hero-base: #0b0a1c;
    border-radius: 0 0 var(--radius-xl) var(--radius-xl);
  }
  .backdrop {
    position: absolute;
    inset: 0;
    z-index: -2;
  }
  .backdrop img {
    width: 100%;
    height: 100%;
    object-fit: cover;
    object-position: center 22%;
    display: block;
    animation: yorin-fade-in 0.7s var(--ease-out) both;
    /* Settings › Appearance › Backdrop blur (0 = sharp); scaled up a little so blurred edges stay filled. */
    filter: blur(var(--backdrop-blur, 0px));
    transform: scale(calc(1 + var(--backdrop-blur-n, 0) / 400));
  }
  .wash {
    position: absolute;
    inset: 0;
    opacity: 0.6;
  }
  .hero::after {
    content: '';
    position: absolute;
    inset: 0;
    z-index: -1;
    background:
      radial-gradient(
        900px 500px at 78% 20%,
        color-mix(in srgb, var(--mode-accent) 22%, transparent),
        transparent 62%
      ),
      linear-gradient(0deg, var(--hero-base) 0%, transparent 46%),
      linear-gradient(90deg, rgb(11 10 28 / 0.94) 0%, rgb(11 10 28 / 0.58) 44%, rgb(11 10 28 / 0.1) 76%),
      linear-gradient(180deg, rgb(11 10 28 / 0.5) 0%, transparent 22%);
  }
  .inner {
    position: relative;
    display: grid;
    grid-template-columns: clamp(150px, 14vw, 210px) minmax(0, 1fr);
    gap: clamp(20px, 2.6vw, 36px);
    align-items: end;
    width: 100%;
    max-width: var(--layout-contentMax);
    margin: 0 auto;
    box-sizing: border-box;
  }
  .inner.solo {
    grid-template-columns: minmax(0, 920px);
  }
  .poster {
    min-width: 0;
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
    align-items: flex-start;
    gap: 12px;
    min-width: 0;
    max-width: 900px;
    animation: yorin-fade-up 0.6s 60ms var(--ease-out) both;
  }
  .kind {
    font-size: 12px;
    font-weight: 800;
    letter-spacing: 0.14em;
    text-transform: uppercase;
    color: var(--mode-accent);
    line-height: 1;
  }
  .title {
    font-size: clamp(34px, 4vw, 58px);
    font-weight: 900;
    line-height: 0.98;
    letter-spacing: -0.025em;
    display: -webkit-box;
    -webkit-line-clamp: 3;
    line-clamp: 3;
    -webkit-box-orient: vertical;
    overflow: hidden;
    margin: 0;
    text-shadow: 0 2px 30px rgb(0 0 0 / 0.3);
  }
  .page.movie .title {
    font-size: clamp(40px, 5vw, 72px);
    letter-spacing: -0.03em;
  }
  .logo-title {
    margin: 4px 0 2px;
    line-height: 0;
  }
  .logo {
    display: block;
    max-width: min(460px, 100%);
    max-height: clamp(70px, 9vw, 130px);
    width: auto;
    height: auto;
    object-fit: contain;
    object-position: left bottom;
    filter: drop-shadow(0 2px 14px rgb(0 0 0 / 0.45));
  }
  .alt-title {
    margin: -4px 0 0;
    font-size: 15px;
    color: var(--color-text-2);
  }
  .tags {
    display: flex;
    flex-wrap: wrap;
    align-items: center;
    gap: 6px;
    margin: 0;
  }
  .tag {
    display: inline-flex;
    align-items: center;
    gap: 5px;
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
  .tag.badge {
    background: color-mix(in srgb, var(--mode-accent) 30%, transparent);
    color: #fff;
  }
  .rating b {
    color: #fff;
  }
  .rating :global(svg) {
    color: #ffcc00;
  }
  .rating .src {
    color: var(--color-text-2);
    font-weight: 500;
  }
  .desc {
    margin: 0;
    font-size: 15px;
    line-height: 1.6;
    max-width: 68ch;
    color: rgb(255 255 255 / 0.82);
  }
  .more {
    margin-top: -8px;
    border: none;
    background: none;
    padding: 0;
    color: var(--mode-accent);
    font-weight: 700;
    font-size: 13px;
  }

  /* ── One row of actions: the accent pill, then glass pills and round glass buttons ── */
  .titlebar {
    margin-top: 4px;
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
  .actions {
    display: flex;
    flex-wrap: wrap;
    align-items: center;
    gap: 10px;
    margin-top: 6px;
  }
  .bigplay {
    position: relative;
    display: flex;
    align-items: center;
    justify-content: center;
    gap: 10px;
    min-width: 170px;
    height: 48px;
    padding: 0 26px;
    border: none;
    border-radius: var(--radius-pill);
    background: var(--mode-accent);
    color: var(--mode-on);
    font-size: 15px;
    font-weight: 800;
    overflow: hidden;
    box-shadow: 0 14px 30px -12px var(--mode-accent);
    transition:
      transform var(--dur-lift) var(--ease-lift),
      box-shadow var(--dur-slow) var(--ease-out);
  }
  .bigplay:hover {
    transform: translateY(-2px);
    box-shadow: 0 18px 36px -12px var(--mode-accent);
  }
  .bigplay:active {
    transform: scale(0.98);
  }
  /* How far into the episode or movie: an inner line along the pill's bottom. */
  .bigplay .line {
    position: absolute;
    left: 0;
    bottom: 0;
    height: 3px;
    background: var(--mode-on);
    opacity: 0.75;
    border-radius: 0 3px 3px 0;
  }
  .act {
    display: flex;
    align-items: center;
    gap: 8px;
    height: 48px;
    padding: 0 18px;
    border-radius: var(--radius-pill);
    border: none;
    background: rgb(255 255 255 / 0.16);
    backdrop-filter: var(--glass-blur);
    -webkit-backdrop-filter: var(--glass-blur);
    box-shadow:
      inset 0 0 0 1px rgb(255 255 255 / 0.28),
      0 6px 18px -8px rgb(0 0 0 / 0.6);
    color: #fff;
    font-size: 14px;
    font-weight: 700;
    white-space: nowrap;
    transition:
      background var(--dur-fast),
      transform var(--dur-lift) var(--ease-lift);
  }
  .act:hover {
    background: rgb(255 255 255 / 0.2);
  }
  .act:active {
    transform: scale(0.97);
  }
  .act.on :global(svg) {
    color: var(--mode-accent);
  }
  .act.quick {
    gap: 6px;
    padding: 0 14px 0 12px;
    border-top-left-radius: 0;
    border-bottom-left-radius: 0;
    box-shadow:
      inset 1px 0 0 rgb(255 255 255 / 0.14),
      inset 0 0 0 1px rgb(255 255 255 / 0.08);
    font-weight: 600;
    color: var(--color-text-2);
  }
  .act.quick.on,
  .act.quick:hover {
    color: #fff;
  }
  .actions :global(.pill) {
    height: 48px;
    padding: 0 18px;
    border: none;
    border-radius: var(--radius-pill);
    background: rgb(255 255 255 / 0.12);
    backdrop-filter: var(--glass-blur);
    -webkit-backdrop-filter: var(--glass-blur);
    box-shadow: inset 0 0 0 1px rgb(255 255 255 / 0.08);
    font-size: 14px;
    font-weight: 700;
  }
  .actions :global(.pill:hover) {
    background: rgb(255 255 255 / 0.2);
  }
  .actions :global(.ib) {
    width: 48px;
    height: 48px;
    background: rgb(255 255 255 / 0.12);
    backdrop-filter: var(--glass-blur);
    -webkit-backdrop-filter: var(--glass-blur);
    box-shadow: inset 0 0 0 1px rgb(255 255 255 / 0.08);
  }
  .actions :global(.ib:hover:not(:disabled)) {
    background: rgb(255 255 255 / 0.2);
  }

  /* ── Body: the page column and, on wide windows, a side column ── */
  .body {
    padding: 22px var(--page-x) 110px;
    max-width: calc(var(--layout-contentMax) + 2 * var(--page-x));
    box-sizing: border-box;
    margin: 0 auto;
    container-type: inline-size;
  }
  .cols {
    display: flex;
    flex-direction: column;
    gap: 28px;
  }
  @container (min-width: 1080px) {
    .cols.has-side {
      display: grid;
      grid-template-columns: minmax(0, 1fr) 320px;
      align-items: start;
      gap: 36px;
    }
    .page.movie .cols.has-side {
      grid-template-columns: minmax(0, 1fr) 360px;
    }
    /* Not sticky: the panels are taller than a window, and a stuck column hid its lower half. */
  }
  .main {
    display: flex;
    flex-direction: column;
    gap: 18px;
    min-width: 0;
  }
  .side {
    display: flex;
    flex-direction: column;
    gap: 14px;
    min-width: 0;
  }
  .panel {
    display: flex;
    flex-direction: column;
    gap: 12px;
    padding: 18px;
    border-radius: var(--radius-lg);
    background: var(--color-card);
    box-shadow: inset 0 0 0 1px var(--color-hairline);
  }
  .panel-head {
    display: flex;
    align-items: baseline;
    gap: 8px;
  }
  .panel-head h2 {
    flex: 1;
    font-size: 16px;
    font-weight: 800;
    letter-spacing: -0.005em;
  }
  .hint {
    font-size: 12px;
    font-weight: 600;
    color: var(--color-text-3);
  }
  .streams {
    background:
      radial-gradient(
        120% 90% at 100% 0%,
        color-mix(in srgb, var(--mode-accent) 14%, transparent),
        transparent 70%
      ),
      var(--color-card);
  }
  .stream {
    display: flex;
    align-items: center;
    gap: 12px;
    width: 100%;
    padding: 10px 12px;
    border: none;
    border-radius: 16px;
    background: var(--color-fill);
    box-shadow: inset 0 0 0 1px var(--color-hairline);
    color: var(--color-text);
    text-align: left;
    transition:
      background var(--dur-fast),
      transform var(--dur-lift) var(--ease-lift);
  }
  .stream:hover {
    background: var(--color-fill-2);
  }
  .stream:active {
    transform: scale(0.985);
  }
  .stream.on {
    box-shadow: inset 0 0 0 1.5px var(--mode-accent);
    background: color-mix(in srgb, var(--mode-accent) 10%, transparent);
  }
  .s-ic {
    --tile: var(--mode-accent);
    display: grid;
    place-items: center;
    width: 34px;
    height: 34px;
    flex: none;
    border-radius: 10px;
    background: var(--color-fill-2);
    font-size: 12px;
    font-weight: 900;
  }
  .s-main {
    flex: 1;
    min-width: 0;
    display: flex;
    flex-direction: column;
    gap: 2px;
  }
  .s-main b {
    font-size: 14px;
    font-weight: 700;
    white-space: nowrap;
    overflow: hidden;
    text-overflow: ellipsis;
  }
  .s-main small {
    font-size: 12px;
    color: var(--color-text-2);
  }
  .q {
    flex: none;
    padding: 2px 7px;
    border-radius: 6px;
    background: var(--color-fill-2);
    font-size: 11px;
    font-weight: 800;
  }
  .q.hi {
    background: #ffc27a;
    color: #0b0a1c;
  }
  .remember {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 12px;
    padding: 2px 2px 0;
    font-size: 13px;
    font-weight: 600;
    color: var(--color-text-2);
  }
  .notes {
    display: flex;
    flex-wrap: wrap;
    gap: 10px;
  }
  .chips {
    display: flex;
    flex-wrap: wrap;
    gap: 8px;
  }
  .chips:empty {
    display: none;
  }
  .chip {
    display: inline-flex;
    align-items: center;
    gap: 7px;
    height: 34px;
    padding: 0 14px;
    border: none;
    border-radius: var(--radius-pill);
    background: var(--color-fill);
    box-shadow: inset 0 0 0 1px var(--color-hairline);
    color: var(--color-text);
    font-size: 13px;
    font-weight: 600;
    transition: background var(--dur-fast);
  }
  .chip:hover {
    background: var(--color-fill-2, var(--color-hover));
  }
  .chip.on {
    background: color-mix(in srgb, var(--mode-accent) 16%, transparent);
    color: var(--mode-accent);
  }
  .tracking-chips:empty {
    display: none;
  }
  .sec {
    display: flex;
    flex-direction: column;
    gap: 14px;
    margin-top: 14px;
  }
  .sec-head {
    display: flex;
    align-items: baseline;
    justify-content: space-between;
    gap: 12px;
  }
  .sec-head h2 {
    font-size: 22px;
    font-weight: 700;
    letter-spacing: -0.01em;
  }
  .link {
    border: none;
    background: none;
    padding: 0;
    color: var(--mode-accent);
    font-weight: 650;
    font-size: 13px;
  }
  :global([data-theme='light']) .page[style*='E5B045'] .genre,
  :global([data-theme='light']) .page[style*='E5B045'] .link {
    color: var(--color-text);
  }
  .fetch-error {
    display: flex;
    align-items: center;
    gap: 10px;
    padding: 10px 12px;
    border-radius: var(--radius-md);
    background: var(--color-fill);
    color: var(--color-text-2);
  }
  .fetch-error span {
    flex: 1;
  }
  .none {
    padding: 8px 0 20px;
    color: var(--color-text-2);
  }

  /* Cast: round photos with names and roles; "Show all" wraps it into a grid. */
  .crew {
    display: flex;
    flex-wrap: wrap;
    gap: 6px 36px;
    margin: 0;
  }
  .crew div {
    display: flex;
    flex-direction: column;
    gap: 2px;
  }
  .crew dt {
    font-size: 11px;
    font-weight: 800;
    text-transform: uppercase;
    letter-spacing: 0.12em;
    color: var(--color-text-3, var(--color-text-2));
  }
  .crew dd {
    margin: 0;
    font-size: 14.5px;
    font-weight: 600;
  }
  .cast {
    display: grid;
    grid-auto-flow: column;
    grid-auto-columns: 104px;
    gap: 16px;
    overflow-x: auto;
    padding: 6px 2px 10px;
    scrollbar-width: thin;
  }
  .cast.wrap {
    grid-auto-flow: row;
    grid-template-columns: repeat(auto-fill, minmax(104px, 1fr));
    overflow: visible;
  }
  .person {
    display: flex;
    flex-direction: column;
    align-items: center;
    text-align: center;
    gap: 3px;
    min-width: 0;
  }
  .avatar {
    display: grid;
    place-items: center;
    width: 80px;
    height: 80px;
    margin-bottom: 6px;
    border-radius: 50%;
    overflow: hidden;
    background: linear-gradient(140deg, hsl(var(--h) 45% 60%), hsl(calc(var(--h) + 40) 50% 36%));
    color: #fff;
    font-weight: 800;
    font-size: 22px;
    box-shadow: 0 0 0 2px var(--color-hairline);
    transition: transform var(--dur-lift) var(--ease-lift);
  }
  .person:hover .avatar {
    transform: var(--lift);
  }
  .avatar img {
    width: 100%;
    height: 100%;
    object-fit: cover;
  }
  .pn {
    max-width: 100%;
    font-weight: 700;
    font-size: 13px;
    line-height: 1.25;
    display: -webkit-box;
    -webkit-line-clamp: 2;
    line-clamp: 2;
    -webkit-box-orient: vertical;
    overflow: hidden;
  }
  .pr {
    max-width: 100%;
    font-size: 11.5px;
    color: var(--color-text-2);
    white-space: nowrap;
    overflow: hidden;
    text-overflow: ellipsis;
  }

  .similar-row {
    display: grid;
    grid-auto-flow: column;
    grid-auto-columns: 150px;
    gap: 18px;
    overflow-x: auto;
    padding: 8px 2px 14px;
    scrollbar-width: thin;
  }

  /* ── Side panels: About, Also known as, Your library, Links ── */
  /* Under the page on mid-size windows the panels sit two by two instead of one long column. */
  @container (min-width: 640px) and (max-width: 1079px) {
    .side {
      display: grid;
      grid-template-columns: repeat(2, minmax(0, 1fr));
      align-items: start;
    }
    .side > .streams,
    .side > .about {
      grid-row: span 2;
    }
  }
  .state {
    display: inline-flex;
    align-items: center;
    gap: 6px;
    height: 24px;
    padding: 0 10px;
    border-radius: var(--radius-pill);
    background: var(--color-fill);
    color: var(--color-text-2);
    font-size: 12px;
    font-weight: 700;
  }
  .state i {
    width: 7px;
    height: 7px;
    border-radius: 50%;
    background: var(--color-text-3);
  }
  .state.live {
    background: color-mix(in srgb, #34c759 16%, transparent);
    color: #34c759;
  }
  .state.live i {
    background: #34c759;
    box-shadow: 0 0 0 3px color-mix(in srgb, #34c759 25%, transparent);
  }
  .state.soon {
    background: color-mix(in srgb, var(--mode-accent) 14%, transparent);
    color: var(--mode-accent);
  }
  .state.soon i {
    background: var(--mode-accent);
  }
  .scores {
    display: grid;
    grid-template-columns: repeat(auto-fill, minmax(84px, 1fr));
    gap: 8px;
  }
  .score {
    display: flex;
    flex-direction: column;
    gap: 2px;
    padding: 10px 12px;
    border-radius: var(--radius-md);
    background: var(--color-fill);
    box-shadow: inset 0 0 0 1px var(--color-hairline);
  }
  .sv {
    display: inline-flex;
    align-items: center;
    gap: 5px;
    font-size: 18px;
    font-weight: 800;
    letter-spacing: -0.01em;
    font-variant-numeric: tabular-nums;
  }
  .sv :global(svg) {
    color: #ffc83d;
  }
  .ss {
    font-size: 11.5px;
    font-weight: 600;
    color: var(--color-text-3);
  }
  .next {
    display: flex;
    align-items: center;
    gap: 12px;
    padding: 10px 12px;
    border-radius: var(--radius-md);
    background:
      radial-gradient(
        120% 140% at 0% 0%,
        color-mix(in srgb, var(--mode-accent) 18%, transparent),
        transparent 70%
      ),
      var(--color-fill);
    box-shadow: inset 0 0 0 1px color-mix(in srgb, var(--mode-accent) 30%, transparent);
  }
  .next-ic {
    display: grid;
    place-items: center;
    width: 32px;
    height: 32px;
    flex: none;
    border-radius: 10px;
    background: color-mix(in srgb, var(--mode-accent) 22%, transparent);
    color: var(--mode-accent);
  }
  .next-main {
    flex: 1;
    min-width: 0;
    display: flex;
    flex-direction: column;
    gap: 1px;
  }
  .next-main small {
    font-size: 11.5px;
    font-weight: 600;
    color: var(--color-text-3);
  }
  .next-main b {
    font-size: 13.5px;
    font-weight: 700;
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
  }
  .next-rel {
    flex: none;
    padding: 3px 9px;
    border-radius: var(--radius-pill);
    background: var(--mode-accent);
    color: #fff;
    font-size: 11.5px;
    font-weight: 800;
  }
  .tagline {
    margin: 0;
    font-size: 13px;
    font-style: italic;
    color: var(--color-text-2);
  }
  .facts {
    display: grid;
    grid-template-columns: auto minmax(0, 1fr);
    gap: 10px 16px;
    margin: 0;
    font-size: 13px;
  }
  .facts div {
    display: contents;
  }
  .facts dt {
    display: inline-flex;
    align-items: center;
    gap: 7px;
    color: var(--color-text-3);
    font-weight: 600;
    white-space: nowrap;
  }
  .facts dt :global(svg) {
    opacity: 0.8;
  }
  .facts dd {
    margin: 0;
    font-weight: 600;
    min-width: 0;
    overflow-wrap: anywhere;
    display: flex;
    align-items: center;
    flex-wrap: wrap;
    gap: 6px;
  }
  .pill {
    height: 24px;
    padding: 0 10px;
    border: none;
    border-radius: var(--radius-pill);
    background: color-mix(in srgb, var(--mode-accent) 14%, transparent);
    color: var(--mode-accent);
    font: inherit;
    font-size: 12px;
    font-weight: 700;
    display: inline-flex;
    align-items: center;
    transition: background var(--dur-fast);
  }
  .pill:hover {
    background: color-mix(in srgb, var(--mode-accent) 24%, transparent);
  }
  .bar {
    flex: 1;
    min-width: 60px;
    max-width: 120px;
    height: 5px;
    border-radius: 3px;
    background: var(--color-fill-2);
    overflow: hidden;
  }
  .bar span {
    display: block;
    height: 100%;
    border-radius: inherit;
    background: var(--mode-accent);
  }
  .inline {
    padding: 0;
    border: none;
    background: none;
    color: var(--mode-accent);
    font: inherit;
    font-weight: 700;
  }
  .inline:hover {
    text-decoration: underline;
  }
  .genres {
    display: flex;
    gap: 6px;
    flex-wrap: wrap;
  }
  .genre {
    height: 28px;
    padding: 0 12px;
    border: none;
    border-radius: var(--radius-pill);
    background: color-mix(in srgb, var(--mode-accent) 12%, transparent);
    color: var(--mode-accent);
    font-size: 12.5px;
    font-weight: 600;
    display: inline-flex;
    align-items: center;
    gap: 5px;
  }
  .alts {
    display: flex;
    flex-direction: column;
    gap: 8px;
    margin: 0;
    padding: 0;
    list-style: none;
  }
  .alts li {
    display: flex;
    flex-direction: column;
    gap: 1px;
    min-width: 0;
  }
  .al {
    font-size: 11px;
    font-weight: 700;
    letter-spacing: 0.04em;
    text-transform: uppercase;
    color: var(--color-text-3);
  }
  .av {
    font-size: 13.5px;
    font-weight: 600;
    overflow-wrap: anywhere;
  }
  .sites {
    display: flex;
    flex-wrap: wrap;
    gap: 6px;
  }
  .site {
    display: inline-flex;
    align-items: center;
    gap: 7px;
    height: 32px;
    padding: 0 11px 0 4px;
    border: none;
    border-radius: var(--radius-pill);
    background: var(--color-fill);
    box-shadow: inset 0 0 0 1px var(--color-hairline);
    color: var(--color-text);
    font-size: 12.5px;
    font-weight: 600;
    transition:
      background var(--dur-fast),
      transform var(--dur-lift) var(--ease-lift);
  }
  .site:hover {
    background: var(--color-fill-2);
  }
  .site:active {
    transform: scale(0.97);
  }
  .site :global(svg) {
    color: var(--color-text-3);
  }
  .mark {
    display: grid;
    place-items: center;
    min-width: 24px;
    height: 24px;
    padding: 0 5px;
    box-sizing: border-box;
    border-radius: var(--radius-pill);
    background: var(--site);
    color: var(--ink, #fff);
    font-size: 9.5px;
    font-weight: 900;
    letter-spacing: 0.02em;
  }

  .watchfrom {
    display: flex;
    align-items: center;
    gap: 10px;
    padding: 10px 16px;
    border-radius: var(--radius-pill);
    border: none;
    background: var(--color-card);
    box-shadow: inset 0 0 0 1px var(--color-hairline);
    color: var(--color-text);
    transition: background var(--dur-fast);
  }
  .watchfrom:hover:not(:disabled) {
    background: var(--color-fill);
  }
  .watchfrom .wf-label {
    color: var(--color-text-2);
    font-weight: 500;
  }
  .watchfrom .wf-name {
    display: inline-flex;
    align-items: center;
    gap: 6px;
    min-width: 0;
    max-width: 360px;
    font-weight: 700;
  }
  .watchfrom .wf-all {
    white-space: nowrap;
  }
  .animeline {
    display: flex;
    align-items: center;
    gap: 10px;
    max-width: 760px;
    padding: 8px 10px 8px 14px;
    border-radius: var(--radius-md);
    box-shadow: inset 0 0 0 1px var(--color-hairline);
    background: var(--color-fill);
    color: var(--color-text-2);
    font-size: 13.5px;
  }
  .animeline > span {
    flex: 1;
    min-width: 0;
  }
  .animeline :global(svg) {
    flex: none;
    color: #ff2d55;
  }
  .animemove {
    flex: none;
    height: 30px;
    padding: 0 14px;
    border: none;
    border-radius: var(--radius-pill);
    background: #ff2d55;
    color: #fff;
    font: inherit;
    font-weight: 700;
  }
  .animemove:disabled {
    opacity: 0.6;
  }

  @media (max-width: 760px) {
    .inner {
      grid-template-columns: 1fr;
    }
    .poster {
      width: 140px;
    }
  }
</style>
