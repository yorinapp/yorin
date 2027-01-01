<script lang="ts">
  import { goto } from '$app/navigation';
  import { api } from '$lib/api';
  import type { HistoryEntry } from '$lib/api/types';
  import Poster from '$lib/ds/components/Poster.svelte';
  import Button from '$lib/ds/components/Button.svelte';
  import Icon from '$lib/ds/components/Icon.svelte';
  import { contextMenu, type MenuItem } from '$lib/ds/components/contextmenu.svelte';
  import { reducedMotion } from '$lib/ds/components/motion';
  import Shelf from '$lib/components/Shelf.svelte';
  import RecentlyAdded from '$lib/library/RecentlyAdded.svelte';
  import HabitHome from '$lib/stats/HabitHome.svelte';
  import ContinueOn from '$lib/continueOn/ContinueOn.svelte';
  import { continueOn } from '$lib/continueOn/store.svelte';
  import { readerHref, mangaHref } from '$lib/manga/stores.svelte';
  import { mediaApi } from '$lib/media';
  import { removeFromContinue } from '$lib/media/continue';
  import { formatLeft, mediaHref, pressHref, watchHref } from '$lib/media/format';
  import type { ContinueItem } from '$lib/media/types';
  import { modeInfo } from '$lib/nav';
  import { settings } from '$lib/settings/settings.svelte';
  import { isShown, shownIds } from '$lib/settings/layout';
  import { tooltip } from '$lib/ds/components/tooltip.svelte';
  import DiscoverPoster from '$lib/tracking/DiscoverPoster.svelte';
  import { openDiscover, startOfToday } from '$lib/tracking/open';
  import { seeAllHref } from '$lib/tracking/see-all';
  import { displayTitle, libraryTitle } from '$lib/tracking/titles';
  import { trackingApi, type AiringSlot, type DiscoverCard } from '$lib/tracking';

  /**
   * Home: a hero carousel of what's trending in the current section (auto-advancing, crossfading), quick links,
   * Continue across every enabled section (manga chapters, episodes and movies by recency), airing today for anime,
   * "Because you…" and the rest of trending. Without trending data the hero shows the most recent Continue item.
   */
  type Item =
    { type: 'manga'; at: number; entry: HistoryEntry } | { type: 'media'; at: number; entry: ContinueItem };

  const mode = $derived(settings.value.mode);
  /** Settings › Library › Customize: which rows show and their order. The hero always leads. */
  const rows = $derived(settings.value.layout.homeRows);
  const showHero = $derived(isShown(rows, 'hero'));
  const showLinks = $derived(isShown(rows, 'quickLinks'));
  const order = $derived(shownIds(rows).filter((r) => r !== 'hero' && !(r === 'quickLinks' && showHero)));
  const info = $derived(modeInfo(mode));
  const enabled = $derived(settings.value.enabledModes);

  let manga = $state<HistoryEntry[]>([]);
  let anime = $state<ContinueItem[]>([]);
  let video = $state<ContinueItem[]>([]);
  let airing = $state<AiringSlot[]>([]);
  let because = $state<DiscoverCard[]>([]);
  let trending = $state<DiscoverCard[]>([]);
  /** The Discover row `trending` came from (its See all page). */
  let trendingRow = $state('');

  const load = async () => {
    const [h, a, v] = await Promise.all([
      api.history(30, 0, '').catch(() => [] as HistoryEntry[]),
      mediaApi.continueWatching('anime', 20).catch(() => [] as ContinueItem[]),
      mediaApi.continueWatching('movies', 20).catch(() => [] as ContinueItem[]),
    ]);
    // One entry per manga: the history is per chapter.
    manga = h.filter((e, i) => h.findIndex((x) => x.mangaId === e.mangaId) === i);
    anime = a;
    video = v;
  };

  $effect(() => {
    continueOn.start();
  });

  $effect(() => {
    void load();
    const offs = [api.onLibraryChanged(() => void load()), mediaApi.onLibraryChanged(() => void load())];
    return () => offs.forEach((o) => void o.then((f) => f()));
  });

  $effect(() => {
    const m = mode;
    let alive = true;
    because = [];
    trending = [];
    airing = [];
    slide = 0;
    void trackingApi
      .because(m)
      .then((b) => alive && (because = b))
      .catch(() => {});
    void trackingApi
      .discoverRows(m)
      .then((r) => {
        if (!alive) return;
        trending = r[0]?.items ?? [];
        trendingRow = r[0]?.id ?? '';
      })
      .catch(() => {});
    if (m === 'anime') {
      void trackingApi
        .schedule(startOfToday(), 1)
        .then((s) => alive && (airing = s))
        .catch(() => {});
    }
    return () => {
      alive = false;
    };
  });

  const items = $derived<Item[]>(
    [
      ...(enabled.manga ? manga.map((e): Item => ({ type: 'manga', at: e.lastRead, entry: e })) : []),
      ...(enabled.anime ? anime.map((e): Item => ({ type: 'media', at: e.lastSeenAt, entry: e })) : []),
      ...(enabled.movies ? video.map((e): Item => ({ type: 'media', at: e.lastSeenAt, entry: e })) : []),
    ]
      .sort((a, b) => b.at - a.at)
      .slice(0, 16),
  );
  const modeOf = (i: Item) => (i.type === 'manga' ? 'manga' : i.entry.kind === 'anime' ? 'anime' : 'movies');
  const featured = $derived(items.find((i) => modeOf(i) === mode) ?? items[0] ?? null);

  // ── The hero carousel ─────────────────────────────────────────────────────────────────────────
  const slides = $derived(trending.filter((c) => c.cover).slice(0, 5));
  let slide = $state(0);
  let paused = $state(false);
  const current = $derived(slides.length ? slides[slide % slides.length]! : null);
  $effect(() => {
    if (paused || slides.length < 2 || reducedMotion()) return;
    const id = setInterval(() => (slide = (slide + 1) % slides.length), 7000);
    return () => clearInterval(id);
  });
  const kindLabel: Record<string, string> = { manga: 'Manga', anime: 'Anime', tv: 'Series', movie: 'Movie' };
  /** Tags under the title: the kind, then the caption's parts ("TV · 2024 · 12 eps"), without repeats. */
  function tags(c: DiscoverCard): string[] {
    const parts = (c.caption ?? '').split('·').map((s) => s.trim());
    const all = [kindLabel[c.kind] ?? '', c.year ? String(c.year) : '', ...parts].filter(Boolean);
    return all.filter((t, i) => all.findIndex((x) => x.toLowerCase() === t.toLowerCase()) === i).slice(0, 5);
  }
  const reads = $derived(mode === 'manga');
  /** "Continue watching" when every card is this section's; just "Continue" when sections mix. */
  const contTitle = $derived(
    items.slice(0, 6).every((i) => modeOf(i) === mode)
      ? `Continue ${reads ? 'reading' : 'watching'}`
      : 'Continue',
  );

  // Quick links over the hero: real places in this section.
  const chips = $derived([
    { label: 'Discover', href: '/discover', icon: 'discover' },
    { label: 'Library', href: '/library', icon: 'library' },
    { label: 'Updates', href: '/updates', icon: 'updates' },
    { label: 'Sources', href: `/sources?kind=${mode}`, icon: 'puzzle' },
  ]);

  const hour = new Date().getHours();
  const greeting =
    hour < 5 ? 'Good night' : hour < 12 ? 'Good morning' : hour < 18 ? 'Good afternoon' : 'Good evening';
  const time = (ms: number) => new Date(ms).toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' });

  function resume(i: Item) {
    if (i.type === 'manga') void goto(readerHref(i.entry.mangaId, i.entry.chapterId));
    else void goto(pressHref(i.entry.episodeId, i.entry.mediaId));
  }
  function details(i: Item) {
    if (i.type === 'manga') void goto(mangaHref(i.entry.mangaId));
    else void goto(mediaHref(i.entry.kind, i.entry.mediaId));
  }
  const heroImage = (i: Item) =>
    i.type === 'manga' ? i.entry.thumbnailUrl : (i.entry.stillUrl ?? i.entry.thumbnailUrl);
  const itemTitle = (i: Item) =>
    i.type === 'manga'
      ? libraryTitle(i.entry.mangaTitle, 'manga')
      : libraryTitle(i.entry.title, i.entry.kind);
  const heroLine = (i: Item) =>
    i.type === 'manga'
      ? i.entry.chapterName
      : (i.entry.episodeLabel ?? (i.entry.kind === 'movie' ? 'Movie' : ''));
  const progress = (i: Item) =>
    i.type === 'media' && i.entry.durationMs > 0
      ? Math.min(1, i.entry.positionMs / i.entry.durationMs)
      : null;
  const metaLine = (i: Item) =>
    i.type === 'manga'
      ? i.entry.chapterName
      : `${i.entry.episodeLabel ? `${i.entry.episodeLabel.split(' · ')[0]} · ` : ''}${formatLeft(
          i.entry.durationMs - i.entry.positionMs,
        )}`;
  const itemKey = (i: Item) => i.type + (i.type === 'manga' ? i.entry.chapterId : i.entry.episodeId);
  /** The same right-click menu the Continue cards had: title page, where to watch, remove from Continue. */
  function menu(i: Item): MenuItem[] {
    if (i.type === 'manga') {
      return [
        { label: 'Open title page', icon: 'info', run: () => details(i) },
        { label: 'Continue reading', icon: 'manga', run: () => resume(i) },
      ];
    }
    const e = i.entry;
    return [
      { label: 'Open title page', icon: 'info', run: () => details(i) },
      {
        label: 'Where to watch…',
        icon: 'layers',
        run: () => void goto(watchHref(e.episodeId, { press: 'ask', media: e.mediaId })),
      },
      { separator: true },
      { label: 'Remove from Continue watching', icon: 'close', run: () => void removeFromContinue(e) },
    ];
  }
</script>

{#if !showHero}
  <div class="nohero" aria-hidden="true"></div>
{:else if current}
  <section
    class="hero"
    aria-roledescription="carousel"
    aria-label="Trending in {info.label}"
    onmouseenter={() => (paused = true)}
    onmouseleave={() => (paused = false)}
    onfocusin={() => (paused = true)}
    onfocusout={() => (paused = false)}
  >
    {#each slides as s, i (s.title + i)}
      <div class="bg" class:on={i === slide % slides.length} aria-hidden="true">
        <Poster src={s.cover} ratio={null} rounded={false} bare />
      </div>
    {/each}
    <div class="glow" aria-hidden="true"></div>
    <div class="scrim" aria-hidden="true"></div>
    {#each slides as s, i (s.title + i)}
      <div class="art" class:on={i === slide % slides.length} aria-hidden="true">
        <Poster src={s.cover} title={displayTitle(s)} kind={s.kind} rounded={false} />
      </div>
    {/each}

    <div class="inner">
      {#if showLinks}
        <nav class="chips" aria-label="Quick links">
          {#each chips as c (c.label)}
            <a class="chip" href={c.href}><Icon name={c.icon} size={15} stroke={2} />{c.label}</a>
          {/each}
        </nav>
      {:else}
        <span></span>
      {/if}

      {#key current}
        <div class="text">
          <span class="eyebrow">
            <span class="pip"></span>#{(slide % slides.length) + 1} trending in {info.label}
          </span>
          <h1 class="title">{displayTitle(current)}</h1>
          {#if tags(current).length}
            <div class="tags">
              {#each tags(current) as t, i (t + i)}<span class="tag">{t}</span>{/each}
            </div>
          {/if}
          {#if current.summary}<p class="blurb clamp-3">{current.summary}</p>{/if}
          <div class="actions">
            <button type="button" class="cta" onclick={() => openDiscover(current)}>
              <Icon name={current.card ? 'play' : 'search'} size={15} fill={!!current.card} />
              {current.card ? (reads ? 'Read now' : 'Watch now') : 'Find a source'}
            </button>
            {#if current.card?.inLibrary}
              <span class="soft"><Icon name="bookmark-check" size={15} stroke={2} />In your library</span>
            {/if}
          </div>
        </div>
      {/key}

      {#if slides.length > 1}
        <div class="dots" role="group" aria-label="Slides">
          {#each slides as s, i (s.title + i)}
            <button
              type="button"
              class:on={i === slide % slides.length}
              aria-label="Slide {i + 1}: {displayTitle(s)}"
              aria-current={i === slide % slides.length ? 'true' : undefined}
              onclick={() => (slide = i)}
            ></button>
          {/each}
        </div>
      {/if}
    </div>
  </section>
{:else}
  <section class="hero plain {featured ? modeOf(featured) : mode}">
    {#if featured && heroImage(featured)}
      {#key heroImage(featured)}
        <div class="bg on" aria-hidden="true">
          <Poster src={heroImage(featured)} ratio={null} rounded={false} bare />
        </div>
      {/key}
    {/if}
    <div class="glow" aria-hidden="true"></div>
    <div class="scrim" aria-hidden="true"></div>
    <div class="inner">
      {#if showLinks}
        <nav class="chips" aria-label="Quick links">
          {#each chips as c (c.label)}
            <a class="chip" href={c.href}><Icon name={c.icon} size={15} stroke={2} />{c.label}</a>
          {/each}
        </nav>
      {:else}
        <span></span>
      {/if}
      <div class="text">
        {#if featured}
          <span class="eyebrow">
            <span class="pip"></span>{greeting} · Continue {featured.type === 'manga'
              ? 'reading'
              : 'watching'}
          </span>
          <h1 class="title">{itemTitle(featured)}</h1>
          {#if heroLine(featured)}<p class="blurb">{heroLine(featured)}</p>{/if}
          <div class="actions">
            <button type="button" class="cta" onclick={() => resume(featured)}>
              <Icon
                name={featured.type === 'manga' ? 'manga' : 'play'}
                size={15}
                fill={featured.type !== 'manga'}
              />
              {featured.type === 'manga' ? 'Read' : 'Resume'}
            </button>
            <Button variant="glass" size="lg" icon="info" onclick={() => details(featured)}>Details</Button>
          </div>
        {:else}
          <span class="eyebrow"><span class="pip"></span>{greeting}</span>
          <h1 class="title">Find something to start</h1>
          <p class="blurb">What you read and watch shows up here, across manga, anime, movies and TV.</p>
          <div class="actions">
            <button type="button" class="cta" onclick={() => goto('/discover')}>
              <Icon name="discover" size={15} stroke={2.2} />Discover {info.label}
            </button>
          </div>
        {/if}
      </div>
    </div>
  </section>
{/if}

<div class="sections">
  <ContinueOn />
  <HabitHome />
  {#each order as row (row)}
    {#if row === 'quickLinks'}
      <nav class="chips flat" aria-label="Quick links">
        {#each chips as c (c.label)}
          <a class="chip" href={c.href}><Icon name={c.icon} size={15} stroke={2} />{c.label}</a>
        {/each}
      </nav>
    {:else if row === 'continue'}
      {#if items.length}
        <section class="block">
          <header>
            <h2>{contTitle}</h2>
            <span class="t-footnote t-2">Across all sections</span>
            <span class="grow"></span>
            {#if enabled.manga}<a class="ghost" href="/history">History</a>{/if}
          </header>
          <div class="cont">
            {#each items.slice(0, 6) as i (itemKey(i))}
              <div class="cc-wrap">
                <a
                  class="cc"
                  href={i.type === 'manga'
                    ? readerHref(i.entry.mangaId, i.entry.chapterId)
                    : pressHref(i.entry.episodeId, i.entry.mediaId)}
                  style:--tile="var(--mode-{modeOf(i)})"
                  use:contextMenu={() => menu(i)}
                >
                  <span class="thumb">
                    <Poster
                      src={i.type === 'manga' ? i.entry.thumbnailUrl : i.entry.thumbnailUrl}
                      title={itemTitle(i)}
                      kind={i.type === 'manga' ? 'manga' : i.entry.kind}
                      rounded={false}
                    />
                  </span>
                  <span class="cmain">
                    <span class="ckind"><span class="kdot"></span>{modeInfo(modeOf(i)).label}</span>
                    <strong class="cname">{itemTitle(i)}</strong>
                    <span class="cmeta">{metaLine(i)}</span>
                    {#if progress(i) !== null}
                      <span class="cbar"><span style:transform="scaleX({progress(i)})"></span></span>
                    {/if}
                  </span>
                  <span class="cplay" aria-hidden="true">
                    <Icon name={i.type === 'manga' ? 'manga' : 'play'} size={13} fill={i.type !== 'manga'} />
                  </span>
                </a>
                <a
                  class="ci"
                  class:shift={i.type === 'media'}
                  href={i.type === 'manga'
                    ? mangaHref(i.entry.mangaId)
                    : mediaHref(i.entry.kind, i.entry.mediaId)}
                  aria-label="Open {itemTitle(i)}"
                  use:tooltip={{ text: 'Open title page' }}
                >
                  <Icon name="info" size={12} stroke={2.6} />
                </a>
                {#if i.type === 'media'}
                  {@const e = i.entry}
                  <button
                    type="button"
                    class="cx"
                    aria-label="Remove {itemTitle(i)} from Continue watching"
                    onclick={() => void removeFromContinue(e)}
                  >
                    <Icon name="close" size={12} stroke={2.6} />
                  </button>
                {/if}
              </div>
            {/each}
          </div>
        </section>
      {/if}
    {:else if row === 'recent'}
      <RecentlyAdded {mode} />
    {:else if row === 'airing'}
      {#if mode === 'anime' && airing.length}
        <Shelf title="Airing today" href="/discover" linkLabel="Full schedule">
          {#each airing as a, i (a.at + a.item.title + i)}
            <DiscoverPoster item={a.item} badge={time(a.at)} meta="Episode {a.episode}" width={168} />
          {/each}
        </Shelf>
      {/if}
    {:else if row === 'because'}
      {#if because.length}
        <Shelf title="Because you liked {because[0]?.because}" href={seeAllHref('because', mode, 'home')}>
          {#each because as item, i (item.title + i)}<DiscoverPoster {item} width={168} />{/each}
        </Shelf>
      {/if}
    {:else if row === 'trending'}
      {#if trending.length > slides.length || ((!slides.length || !showHero) && trending.length)}
        <Shelf title="Trending in {info.label}" href={seeAllHref(trendingRow, mode, 'home')}>
          {#each trending as item, i (item.title + i)}<DiscoverPoster
              {item}
              rank={i + 1}
              width={168}
            />{/each}
        </Shelf>
      {/if}
    {/if}
  {/each}
</div>

<style>
  /* ── Hero ───────────────────────────────────────────────────────────────────────────────── */
  .hero {
    position: relative;
    height: clamp(460px, 56vh, 560px);
    overflow: hidden;
    color: #fff;
    isolation: isolate;
    background: #0b0a1c;
  }
  .bg {
    position: absolute;
    inset: -40px;
    opacity: 0;
    transform: scale(1.06);
    filter: blur(26px) saturate(1.25);
    transition:
      opacity 900ms var(--ease-out),
      transform 7s linear;
  }
  .bg.on {
    opacity: 0.75;
    transform: scale(1);
  }
  .plain .bg {
    filter: none;
    inset: 0;
  }
  .plain .bg.on {
    opacity: 0.6;
  }
  .bg :global(img) {
    object-position: center 25%;
  }
  .glow {
    position: absolute;
    inset: 0;
    background: radial-gradient(
      900px 480px at 80% 30%,
      color-mix(in srgb, var(--mode-accent) 55%, transparent),
      transparent 62%
    );
    transition: background var(--dur-page);
  }
  .scrim {
    position: absolute;
    inset: 0;
    background:
      linear-gradient(90deg, rgb(11 10 28 / 0.94) 0%, rgb(11 10 28 / 0.6) 42%, rgb(11 10 28 / 0) 72%),
      linear-gradient(0deg, var(--color-bg) 0%, transparent 38%);
  }
  .art {
    position: absolute;
    right: clamp(32px, 5vw, 72px);
    top: calc(var(--layout-titlebar) + 22px);
    width: clamp(180px, 16vw, 236px);
    aspect-ratio: 2 / 3;
    border-radius: 20px;
    overflow: hidden;
    opacity: 0;
    transform: rotate(3deg) translateY(14px) scale(0.96);
    box-shadow:
      0 30px 60px -20px rgb(0 0 0 / 0.7),
      0 0 0 1px rgb(255 255 255 / 0.08);
    transition:
      opacity 700ms var(--ease-out),
      transform 900ms var(--ease-lift);
  }
  .art.on {
    opacity: 1;
    transform: rotate(3deg);
  }
  .inner {
    position: relative;
    z-index: 1;
    height: 100%;
    display: flex;
    flex-direction: column;
    justify-content: space-between;
    gap: 18px;
    padding: calc(var(--layout-titlebar) + 18px) var(--page-x) 34px;
    max-width: var(--layout-contentMax);
    margin: 0 auto;
  }
  .chips {
    display: flex;
    flex-wrap: wrap;
    gap: 8px;
  }
  .chip {
    display: inline-flex;
    align-items: center;
    gap: 8px;
    height: 34px;
    padding: 0 14px;
    border-radius: 999px;
    background: var(--scrim-glass);
    backdrop-filter: var(--glass-blur);
    -webkit-backdrop-filter: var(--glass-blur);
    box-shadow: inset 0 0 0 1px rgb(255 255 255 / 0.12);
    color: #fff;
    font-size: 13px;
    font-weight: 600;
    transition:
      background var(--dur-fast),
      transform var(--dur-lift) var(--ease-lift);
  }
  .chip:hover {
    background: var(--scrim-glass-strong);
    transform: translateY(-1px);
  }
  .text {
    display: flex;
    flex-direction: column;
    gap: 14px;
    max-width: min(600px, 56%);
    margin-top: auto;
    animation: hero-text var(--dur-page) var(--ease-out) both;
  }
  .plain .text {
    max-width: 680px;
  }
  @keyframes hero-text {
    from {
      opacity: 0;
      transform: translateY(12px);
    }
  }
  .eyebrow {
    display: flex;
    align-items: center;
    gap: 8px;
    font-size: 12px;
    font-weight: 800;
    letter-spacing: 0.14em;
    text-transform: uppercase;
    color: color-mix(in srgb, var(--mode-accent) 70%, #fff);
  }
  .pip {
    width: 8px;
    height: 8px;
    border-radius: 50%;
    background: var(--mode-accent);
    box-shadow: 0 0 12px var(--mode-accent);
  }
  .title {
    margin: 0;
    font-size: clamp(38px, 4.2vw, 58px);
    font-weight: 900;
    line-height: 0.98;
    letter-spacing: -0.025em;
    text-wrap: balance;
    text-shadow: 0 2px 30px rgb(0 0 0 / 0.25);
  }
  .tags {
    display: flex;
    flex-wrap: wrap;
    gap: 6px;
  }
  .tag {
    padding: 5px 11px;
    border-radius: 999px;
    background: rgb(255 255 255 / 0.1);
    backdrop-filter: var(--glass-blur);
    -webkit-backdrop-filter: var(--glass-blur);
    font-size: 12px;
    font-weight: 600;
    color: #edeaff;
  }
  .blurb {
    margin: 0;
    max-width: 520px;
    font-size: 15px;
    line-height: 1.55;
    color: rgb(255 255 255 / 0.8);
  }
  .actions {
    display: flex;
    flex-wrap: wrap;
    align-items: center;
    gap: 10px;
    margin-top: 4px;
  }
  .cta {
    display: inline-flex;
    align-items: center;
    gap: 8px;
    height: 46px;
    padding: 0 24px;
    border: none;
    border-radius: 999px;
    background: #fff;
    color: #0b0a1c;
    font-size: 14px;
    font-weight: 800;
    box-shadow: 0 12px 30px -12px color-mix(in srgb, var(--mode-accent) 80%, transparent);
    transition:
      transform var(--dur-lift) var(--ease-lift),
      box-shadow var(--dur-slow);
  }
  .cta:hover {
    transform: translateY(-2px);
    box-shadow: 0 16px 36px -12px color-mix(in srgb, var(--mode-accent) 90%, transparent);
  }
  .cta:active {
    transform: scale(0.97);
  }
  .soft {
    display: inline-flex;
    align-items: center;
    gap: 8px;
    height: 46px;
    padding: 0 20px;
    border-radius: 999px;
    background: rgb(255 255 255 / 0.12);
    backdrop-filter: var(--glass-blur);
    -webkit-backdrop-filter: var(--glass-blur);
    font-size: 14px;
    font-weight: 700;
  }
  .dots {
    display: flex;
    gap: 6px;
  }
  .dots button {
    width: 7px;
    height: 7px;
    padding: 0;
    border: none;
    border-radius: 7px;
    background: rgb(255 255 255 / 0.35);
    transition:
      width var(--dur-page) var(--ease-lift),
      background var(--dur-base);
  }
  .dots button:hover {
    background: rgb(255 255 255 / 0.6);
  }
  .dots button.on {
    width: 28px;
    background: #fff;
  }

  /* ── Sections ───────────────────────────────────────────────────────────────────────────── */
  .sections {
    padding: 6px var(--page-x) 72px;
    display: flex;
    flex-direction: column;
    gap: 38px;
    max-width: var(--layout-contentMax);
    margin: 0 auto;
  }
  .block {
    display: flex;
    flex-direction: column;
    gap: 14px;
  }
  .block header {
    display: flex;
    align-items: baseline;
    gap: 10px;
  }
  .block h2 {
    margin: 0;
    font-size: 22px;
    font-weight: 700;
    letter-spacing: -0.01em;
  }
  .grow {
    flex: 1;
  }
  .ghost {
    align-self: center;
    padding: 6px 14px;
    border-radius: 999px;
    box-shadow: inset 0 0 0 1px var(--color-separator);
    background: var(--color-fill);
    font-size: 13px;
    font-weight: 600;
    transition: background var(--dur-fast);
  }
  .ghost:hover {
    background: var(--color-fill-2);
  }
  .cont {
    display: grid;
    grid-template-columns: repeat(auto-fill, minmax(300px, 1fr));
    gap: 16px;
  }
  .cc-wrap {
    position: relative;
    min-width: 0;
  }
  .cc {
    display: flex;
    align-items: center;
    gap: 14px;
    padding: 12px;
    border-radius: 18px;
    background: var(--color-card);
    box-shadow: inset 0 0 0 1px var(--color-hairline);
    transition:
      transform var(--dur-lift) var(--ease-lift),
      box-shadow var(--dur-slow) var(--ease-out),
      background var(--dur-fast);
  }
  .cc:hover {
    transform: translateY(-3px);
    box-shadow:
      inset 0 0 0 1px color-mix(in srgb, var(--tile) 35%, transparent),
      0 16px 32px -18px color-mix(in srgb, var(--tile) 80%, transparent);
  }
  :global(:root[data-reduce-motion='on']) .cc:hover {
    transform: none;
  }
  .thumb {
    width: 64px;
    flex: none;
    border-radius: 12px;
    overflow: hidden;
  }
  .cmain {
    flex: 1;
    min-width: 0;
    display: flex;
    flex-direction: column;
    gap: 5px;
  }
  .ckind {
    display: inline-flex;
    align-items: center;
    gap: 6px;
    font-size: 11px;
    font-weight: 700;
    letter-spacing: 0.06em;
    text-transform: uppercase;
    color: var(--color-text-3);
  }
  .kdot {
    width: 7px;
    height: 7px;
    border-radius: 50%;
    background: var(--tile);
  }
  .cname {
    font-size: 15px;
    font-weight: 700;
    white-space: nowrap;
    overflow: hidden;
    text-overflow: ellipsis;
  }
  .cmeta {
    font-size: 12px;
    font-weight: 500;
    color: var(--color-text-2);
    white-space: nowrap;
    overflow: hidden;
    text-overflow: ellipsis;
  }
  .cbar {
    height: 4px;
    border-radius: 4px;
    background: var(--color-fill-2);
    overflow: hidden;
  }
  .cbar span {
    display: block;
    height: 100%;
    border-radius: 4px;
    background: var(--tile);
    transform-origin: left;
  }
  .cplay {
    display: grid;
    place-items: center;
    width: 38px;
    height: 38px;
    flex: none;
    border-radius: 50%;
    background: var(--color-text);
    color: var(--color-bg);
    transition: transform var(--dur-lift) var(--ease-lift);
  }
  .cc:hover .cplay {
    transform: scale(1.08);
  }
  .nohero {
    height: calc(var(--layout-titlebar) + 24px);
  }
  .chips.flat .chip {
    color: var(--color-text);
    background: var(--color-fill);
    box-shadow: inset 0 0 0 1px var(--color-hairline);
  }
  .chips.flat .chip:hover {
    background: var(--color-fill-2);
  }
  .ci {
    position: absolute;
    top: 8px;
    right: 8px;
    display: grid;
    place-items: center;
    width: 22px;
    height: 22px;
    border-radius: 50%;
    background: var(--color-fill-2);
    color: var(--color-text-2);
    opacity: 0;
    transition: opacity var(--dur-fast);
  }
  .ci.shift {
    right: 34px;
  }
  .cc-wrap:hover .ci,
  .cc-wrap:focus-within .ci {
    opacity: 1;
  }
  .ci:hover {
    color: var(--color-text);
  }
  .ci:focus-visible {
    outline: none;
    box-shadow: 0 0 0 2px var(--color-focus);
  }
  .cx {
    position: absolute;
    top: 8px;
    right: 8px;
    display: grid;
    place-items: center;
    width: 22px;
    height: 22px;
    border: none;
    border-radius: 50%;
    background: var(--color-fill-2);
    color: var(--color-text-2);
    opacity: 0;
    transition: opacity var(--dur-fast);
  }
  .cc-wrap:hover .cx,
  .cc-wrap:focus-within .cx,
  .cx:focus-visible {
    opacity: 1;
  }
  .cx:hover {
    color: var(--color-text);
  }
</style>
