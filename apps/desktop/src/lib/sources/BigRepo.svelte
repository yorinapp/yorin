<script lang="ts">
  import { errorText } from '$lib/api';
  import Button from '$lib/ds/components/Button.svelte';
  import Chip from '$lib/ds/components/Chip.svelte';
  import Icon from '$lib/ds/components/Icon.svelte';
  import IconButton from '$lib/ds/components/IconButton.svelte';
  import SearchField from '$lib/ds/components/SearchField.svelte';
  import { langName } from '$lib/manga/format';
  import SourceIcon from '$lib/manga/SourceIcon.svelte';
  import { ui } from '$lib/stores/ui.svelte';
  import { installMany, mergeByLanguage, type AvailableItem, type InstallState } from './available';
  import { groupAvailable, type SortOrder } from './group';
  import { sourceLanguages } from './languages.svelte';
  import { matches } from './manage';

  /**
   * A repo with hundreds of sources, on its own page (docs/sources-page.md): search inside it, Popular / A–Z / Newest
   * and Not installed, grouped by language. Your languages open with 5 rows and "Show N more"; the others stay folded
   * with their counts. Rows render in chunks as you scroll, so a repo of any size opens at once. "Install N" runs in
   * the background with progress on each row.
   */
  let {
    title,
    subtitle = '',
    items: offered,
    onback,
    oninstalled,
  }: {
    title: string;
    subtitle?: string;
    items: AvailableItem[];
    onback: () => void;
    oninstalled?: () => void;
  } = $props();

  // One row per source, in your languages.
  const items = $derived(mergeByLanguage(offered, sourceLanguages.value, sourceLanguages.showEvery));

  const FIRST = 5;
  const CHUNK = 60;

  let query = $state('');
  let sort = $state<SortOrder | null>(null);
  const hasPopular = $derived(items.some((i) => i.popular));
  const order = $derived<SortOrder>(sort ?? (hasPopular ? 'popular' : 'az'));
  let notInstalled = $state(false);
  let picked = $state<Record<string, true>>({});
  let states = $state<Record<string, InstallState>>({});
  /** Sections the user opened or folded; the default is "open when it is one of your languages". */
  let openOverride = $state<Record<string, boolean>>({});
  /** Rows shown per section; grows as the sentinel scrolls into view once "Show more" was pressed. */
  let limit = $state<Record<string, number>>({});
  let auto = $state<Record<string, boolean>>({});
  let installing = $state(false);

  const q = $derived(query.trim());
  const filtered = $derived(
    items.filter(
      (i) => (!notInstalled || !i.installed) && (!q || matches(q, i.name, langName(i.lang), i.repoName)),
    ),
  );
  const grouped = $derived(groupAvailable(filtered, [...sourceLanguages.value, 'all'], order, true));
  const sections = $derived(grouped.sections);
  const installedCount = $derived(items.filter((i) => i.installed).length);
  const pickedItems = $derived(items.filter((i) => picked[i.id] && !i.installed));
  const pickedIn = (list: AvailableItem[]) => list.filter((i) => picked[i.id]).length;
  const isOpen = (lang: string, mine: boolean) => openOverride[lang] ?? (mine || !!q);
  const sectionName = (lang: string) => (lang === 'all' ? 'All languages' : langName(lang));

  function toggle(i: AvailableItem) {
    if (i.installed || installing) return;
    if (picked[i.id]) {
      const { [i.id]: _, ...rest } = picked;
      picked = rest;
    } else picked = { ...picked, [i.id]: true };
  }
  const grow = (lang: string) => (limit = { ...limit, [lang]: (limit[lang] ?? FIRST) + CHUNK });
  function showMore(lang: string) {
    auto = { ...auto, [lang]: true };
    grow(lang);
  }

  /** Calls `cb` each time the node scrolls into view (the next chunk of rows). */
  function lazy(node: HTMLElement, cb: () => void) {
    const io = new IntersectionObserver((e) => e.some((x) => x.isIntersecting) && cb(), {
      rootMargin: '300px',
    });
    io.observe(node);
    return { destroy: () => io.disconnect() };
  }

  /** Your languages' sources not yet installed (the "Install all" button). */
  const allMine = $derived(
    sections
      .filter((s) => s.open)
      .flatMap((s) => s.sources)
      .filter((i) => !i.installed),
  );
  async function install(chosen?: AvailableItem[]) {
    const list = chosen ?? pickedItems;
    if (!list.length || installing) return;
    installing = true;
    const failed = await installMany(list, (id, st) => (states = { ...states, [id]: st }));
    installing = false;
    picked = Object.fromEntries(failed.map((f) => [f.item.id, true as const]));
    const ok = list.length - failed.length;
    if (ok) {
      ui.toast({
        title:
          ok === 1
            ? `Installed ${list.find((i) => states[i.id] === 'done')?.name}`
            : `Installed ${ok} sources`,
        tone: 'success',
      });
    }
    if (failed.length) {
      ui.toast({
        title: `Could not install ${failed.length === 1 ? failed[0]!.item.name : `${failed.length} sources`}`,
        detail: errorText(failed[0]!.error),
        tone: 'danger',
      });
    }
    oninstalled?.();
  }
  const done = $derived(Object.values(states).filter((s) => s === 'done' || s === 'failed').length);
  const total = $derived(Object.keys(states).length);
</script>

<div class="big" class:withbar={pickedItems.length > 0 || installing}>
  <header>
    <IconButton icon="back" label="Back to Sources" onclick={onback} />
    <div class="titles">
      <h1>{title}</h1>
      <p>
        {[`${items.length} sources`, subtitle, installedCount ? `${installedCount} installed` : '']
          .filter(Boolean)
          .join(' · ')}
      </p>
    </div>
    {#if allMine.length}
      <Button variant="mode" size="sm" disabled={installing} onclick={() => void install(allMine)}>
        Install all {allMine.length}
      </Button>
    {/if}
  </header>

  <div class="tools">
    <div class="search"><SearchField bind:value={query} placeholder="Search {items.length} sources" /></div>
    <div class="chips">
      {#if hasPopular}
        <Chip selected={order === 'popular'} onclick={() => (sort = 'popular')}>Popular</Chip>
      {/if}
      <Chip selected={order === 'az'} onclick={() => (sort = 'az')}>A–Z</Chip>
      <Chip selected={order === 'newest'} onclick={() => (sort = 'newest')}>Newest</Chip>
      <Chip selected={notInstalled} onclick={() => (notInstalled = !notInstalled)}>Not installed</Chip>
    </div>
  </div>

  {#if !sections.length}
    <p class="empty">{q ? `Nothing matches “${q}”.` : 'Nothing to show.'}</p>
  {/if}

  <div class="lists">
    {#each sections as s (s.lang)}
      {@const open = isOpen(s.lang, s.open)}
      {@const shown = limit[s.lang] ?? FIRST}
      {@const n = pickedIn(s.sources)}
      <section class="card">
        <button
          type="button"
          class="head"
          aria-expanded={open}
          onclick={() => (openOverride = { ...openOverride, [s.lang]: !open })}
        >
          <span class="chev" class:closed={!open}><Icon name="chevron-down" size={14} stroke={2.4} /></span>
          <span class="lang" class:mine={s.open}>{sectionName(s.lang)}</span>
          {#if n}<span class="picked">{n} picked</span>{/if}
          <span class="count tabular">{s.count}</span>
        </button>
        {#if open}
          {#each s.sources.slice(0, shown) as i (i.id)}
            {@const st = states[i.id]}
            <!-- svelte-ignore a11y_click_events_have_key_events, a11y_no_static_element_interactions -->
            <div class="row" class:dim={i.installed} onclick={() => toggle(i)}>
              <span
                class="check"
                class:on={!!picked[i.id] || i.installed}
                role="checkbox"
                aria-checked={!!picked[i.id] || i.installed}
                aria-label={i.name}
                aria-disabled={i.installed}
              >
                {#if picked[i.id] || i.installed}<Icon name="check" size={12} stroke={3} />{/if}
              </span>
              <SourceIcon src={i.iconUrl} name={i.name} size={34} />
              <span class="main">
                <span class="name">
                  {i.name}
                  {#if i.nsfw}<span class="tag nsfw">18+</span>{/if}
                  {#if i.popular}<span class="tag pop">POPULAR</span>{/if}
                </span>
                <span class="sub">{i.meta}</span>
              </span>
              {#if st === 'installing'}
                <span class="state"><span class="spinner" aria-hidden="true"></span> Installing</span>
              {:else if st === 'queued'}
                <span class="state">Waiting</span>
              {:else if st === 'failed'}
                <span class="state bad">Failed</span>
              {:else if st === 'done' || i.installed}
                <span class="state ok">Installed</span>
              {/if}
            </div>
          {/each}
          {#if s.count > shown}
            {#if auto[s.lang]}
              <div class="more" use:lazy={() => grow(s.lang)}>Loading more…</div>
            {:else}
              <button type="button" class="more link" onclick={() => showMore(s.lang)}>
                Show {s.count - shown} more
              </button>
            {/if}
          {/if}
        {/if}
      </section>
    {/each}
  </div>

  {#if grouped.leftOut}
    <p class="note">
      Your languages open first; the rest stay folded. {grouped.leftOut}
      {grouped.leftOut === 1 ? "source doesn't" : "sources don't"} run on this computer and {grouped.leftOut ===
      1
        ? 'is'
        : 'are'} left out.
    </p>
  {:else}
    <p class="note">Your languages open first; the rest stay folded. Each list loads as you scroll.</p>
  {/if}

  {#if pickedItems.length > 0 || installing}
    <div class="bar">
      <Button
        variant="mode"
        size="lg"
        disabled={!pickedItems.length || installing}
        loading={installing}
        onclick={() => void install()}
      >
        {installing ? `Installing ${Math.min(done + 1, total)} of ${total}` : `Install ${pickedItems.length}`}
      </Button>
      <Button
        variant="secondary"
        size="lg"
        disabled={!pickedItems.length || installing}
        onclick={() => (picked = {})}
      >
        Clear
      </Button>
    </div>
  {/if}
</div>

<style>
  .big {
    display: flex;
    flex-direction: column;
    gap: 14px;
    max-width: 760px;
    padding-bottom: 16px;
  }
  .big.withbar {
    padding-bottom: 112px;
  }
  .titles {
    flex: 1;
    min-width: 0;
  }
  header {
    display: flex;
    align-items: center;
    gap: 14px;
  }
  h1 {
    font-size: 28px;
    font-weight: 800;
    letter-spacing: -0.01em;
  }
  .titles p {
    font-size: 13px;
    color: var(--color-text-2);
    margin-top: 2px;
  }
  .tools {
    display: flex;
    flex-direction: column;
    gap: 10px;
  }
  .chips {
    display: flex;
    flex-wrap: wrap;
    gap: 6px;
  }
  .lists {
    display: flex;
    flex-direction: column;
    gap: 10px;
  }
  .card {
    background: var(--color-card);
    border-radius: var(--radius-lg);
    box-shadow: inset 0 0 0 1px var(--color-hairline);
    overflow: hidden;
  }
  .head {
    display: flex;
    align-items: center;
    gap: 10px;
    width: 100%;
    padding: 13px 14px;
    border: none;
    background: none;
    color: var(--color-text);
    font: inherit;
    text-align: left;
  }
  .head:hover {
    background: var(--color-hover);
  }
  .chev {
    display: grid;
    color: var(--color-text-3);
    transition: transform var(--dur-slow) var(--ease-lift);
  }
  .chev.closed {
    transform: rotate(-90deg);
  }
  .lang {
    flex: 1;
    font-size: 15px;
    font-weight: 600;
  }
  .lang.mine {
    font-weight: 700;
  }
  .picked {
    font-size: 13px;
    font-weight: 600;
    color: var(--mode-accent);
  }
  .count {
    font-size: 13px;
    color: var(--color-text-3);
  }
  .row {
    display: flex;
    align-items: center;
    gap: 12px;
    min-height: 56px;
    padding: 8px 14px;
    border-top: 1px solid var(--color-hairline);
    cursor: default;
    content-visibility: auto;
    contain-intrinsic-size: auto 56px;
  }
  .row:hover {
    background: var(--color-hover);
  }
  .row.dim .main {
    opacity: 0.6;
  }
  .check {
    flex: none;
    display: grid;
    place-items: center;
    width: 22px;
    height: 22px;
    border-radius: 50%;
    border: 2px solid var(--color-text-3);
    color: var(--mode-on, #fff);
  }
  .check.on {
    border-color: var(--mode-accent);
    background: var(--mode-accent);
  }
  .main {
    flex: 1;
    min-width: 0;
    display: flex;
    flex-direction: column;
  }
  .name {
    display: flex;
    align-items: center;
    gap: 6px;
    font-size: 14.5px;
    font-weight: 600;
  }
  .sub {
    font-size: 12px;
    color: var(--color-text-2);
    white-space: nowrap;
    overflow: hidden;
    text-overflow: ellipsis;
  }
  .tag {
    height: 17px;
    display: inline-flex;
    align-items: center;
    padding: 0 6px;
    border-radius: 6px;
    font-size: 10px;
    font-weight: 700;
    letter-spacing: 0.04em;
    background: var(--color-fill);
    color: var(--color-text-2);
  }
  .tag.pop {
    background: color-mix(in srgb, var(--mode-accent) 16%, transparent);
    color: var(--mode-accent);
  }
  .tag.nsfw {
    background: color-mix(in srgb, var(--sys-red) 16%, transparent);
    color: var(--sys-red);
  }
  .state {
    display: inline-flex;
    align-items: center;
    gap: 6px;
    font-size: 12px;
    font-weight: 600;
    color: var(--color-text-2);
  }
  .state.ok {
    color: var(--sys-green);
  }
  .state.bad {
    color: var(--sys-red);
  }
  .spinner {
    width: 12px;
    height: 12px;
    border-radius: 50%;
    border: 2px solid var(--color-fill-2);
    border-top-color: var(--mode-accent);
    animation: spin 0.8s linear infinite;
  }
  @keyframes spin {
    to {
      transform: rotate(360deg);
    }
  }
  .more {
    display: block;
    width: 100%;
    padding: 12px 14px;
    border: none;
    border-top: 1px solid var(--color-hairline);
    background: none;
    color: var(--color-text-2);
    font: inherit;
    font-size: 14px;
    text-align: left;
  }
  .more.link:hover {
    color: var(--color-text);
    background: var(--color-hover);
  }
  .note,
  .empty {
    font-size: 12px;
    color: var(--color-text-2);
    padding: 0 6px;
  }
  .bar {
    position: sticky;
    bottom: 16px;
    display: flex;
    gap: 8px;
    padding: 12px;
    border-radius: var(--radius-lg);
    background: color-mix(in srgb, var(--color-card) 88%, transparent);
    backdrop-filter: blur(14px);
    box-shadow: inset 0 0 0 1px var(--color-hairline);
  }
  .bar :global(.btn:first-child) {
    flex: 1;
  }
</style>
