<script lang="ts">
  import { goto } from '$app/navigation';
  import { untrack } from 'svelte';
  import { challengeOf, errorText } from '$lib/api';
  import type { MangaCard, SourceInfo } from '$lib/api/types';
  import Button from '$lib/ds/components/Button.svelte';
  import Icon from '$lib/ds/components/Icon.svelte';
  import SearchField from '$lib/ds/components/SearchField.svelte';
  import Skeleton from '$lib/ds/components/Skeleton.svelte';
  import { gridNav } from '$lib/ds/components/gridnav';
  import Page from '$lib/components/Page.svelte';
  import ChallengeBanner from '$lib/manga/ChallengeBanner.svelte';
  import Cover from '$lib/manga/Cover.svelte';
  import SourceIcon from '$lib/manga/SourceIcon.svelte';
  import { mangaHref } from '$lib/manga/stores.svelte';
  import { globalSearch } from '$lib/search/store.svelte';
  import { ui } from '$lib/stores/ui.svelte';
  import { isAhead, summaryText } from './logic';
  import MigrateSheet from './MigrateSheet.svelte';
  import type { Series } from './queue';
  import { migrateOne } from './runner';
  import { MigrationChapters, MigrationSearch } from './search.svelte';

  /**
   * Every chosen source's results for a series; pick one to migrate or copy to. With `onpick` (the batch's "Search
   * manually") a click hands the result back instead.
   */
  let {
    series,
    sources,
    onsources,
    onpick,
  }: {
    series: Series;
    sources: SourceInfo[];
    onsources?: () => void;
    onpick?: (card: MangaCard, source: SourceInfo) => void;
  } = $props();

  const search = new MigrationSearch();
  const chapters = new MigrationChapters();
  let query = $state(untrack(() => series.title));
  let picked = $state<{ card: MangaCard; source: SourceInfo } | null>(null);
  let sheetOpen = $state(false);
  let working = $state(false);
  let error = $state<string | null>(null);

  function run(text: string) {
    const q = text.trim() || series.title;
    globalSearch.remember(q);
    search.run(q, sources);
  }

  $effect(() => {
    // Untracked: the current summary arriving must not cancel and restart the searches.
    untrack(() => {
      void chapters.loadCurrent(series.id);
      search.run(series.title, sources);
    });
    return () => search.cancel();
  });

  // The top match of each source: count its chapters to compare with the current entry.
  $effect(() => {
    for (const r of search.rows) {
      const top = r.items[0];
      if (top) void chapters.load(top.id);
    }
  });

  function choose(card: MangaCard, source: SourceInfo) {
    if (onpick) return onpick(card, source);
    picked = { card, source };
    error = null;
    sheetOpen = true;
    void chapters.load(card.id);
  }

  async function confirm(replace: boolean) {
    if (!picked) return;
    working = true;
    error = null;
    try {
      const to = await migrateOne(series.id, picked.card.id, replace);
      sheetOpen = false;
      ui.toast({
        title: replace ? 'Migrated' : 'Copied',
        detail: `${series.title} is now on ${picked.source.name}`,
        tone: 'success',
      });
      void goto(mangaHref(to));
    } catch (e) {
      error = errorText(e);
    } finally {
      working = false;
    }
  }

  const stateOf = (id: number) => chapters.candidates[id];
</script>

{#snippet controls()}
  <div class="field">
    <SearchField
      bind:value={query}
      placeholder="Search the chosen sources"
      onkeydown={(e) => e.key === 'Enter' && run(query)}
    />
  </div>
  {#if onsources}
    <Button variant="secondary" icon="list" onclick={onsources}>Sources</Button>
  {/if}
{/snippet}

{#snippet sectionsList()}
  {#each search.rows as r, i (r.source.id)}
    {@const ch = challengeOf(r.error)}
    {@const top = r.items[0]}
    <section class="block" aria-label={r.source.name}>
      <h3 class="t-headline src">
        <SourceIcon src={r.source.iconUrl} name={r.source.name} size={22} />
        {r.source.name}
      </h3>
      {#if r.state === 'loading'}
        <div class="shelf">
          {#each [0, 1, 2, 3, 4] as k (k)}
            <div class="skc">
              <Skeleton ratio="2 / 3" radius="var(--radius-md)" /><Skeleton width="80%" />
            </div>
          {/each}
        </div>
      {:else if ch}
        <ChallengeBanner host={ch.host} url={ch.url} onresolved={() => search.retry(i)} />
      {:else if r.state === 'error'}
        <p class="err" role="alert">
          <Icon name="alert" size={16} stroke={2} />
          {errorText(r.error)}
          <Button size="sm" variant="ghost" onclick={() => search.retry(i)}>Try again</Button>
        </p>
      {:else if !r.items.length}
        <p class="t-2">No results found</p>
      {:else}
        {#if top}
          {@const s = stateOf(top.id)}
          <p class="top t-2">
            {#if s?.state === 'loaded'}
              {#if chapters.current && isAhead(s.summary, chapters.current)}
                <span class="ahead" title="Newer than current">
                  <Icon name="arrow-up" size={14} stroke={2.4} /> ahead
                </span>
              {/if}
              Top match: {summaryText(s.summary)}
            {:else if s?.state === 'failed'}
              Top match: chapters unavailable
            {:else}
              Top match: counting chapters…
            {/if}
          </p>
        {/if}
        <div class="shelf" use:gridNav>
          {#each r.items as m (m.id)}
            {@const s = stateOf(m.id)}
            <button type="button" class="card" onclick={() => choose(m, r.source)}>
              <span class="cv"><Cover src={m.thumbnailUrl} title={m.title} /></span>
              <span class="ti">{m.title}</span>
              {#if s?.state === 'loaded'}<span class="t-2 ch">{summaryText(s.summary)}</span>{/if}
            </button>
          {/each}
        </div>
      {/if}
    </section>
  {:else}
    <p class="t-2">No sources chosen.</p>
  {/each}
{/snippet}

{#if onpick}
  <div class="inline">
    <div class="head">
      <h2 class="t-title3">Find {series.title}</h2>
      {@render controls()}
    </div>
    {#if chapters.current}<p class="t-2">Current: {summaryText(chapters.current)}</p>{/if}
    {@render sectionsList()}
  </div>
{:else}
  <Page
    title="Migrate {series.title}"
    eyebrow="Migration · results"
    subtitle={chapters.current ? `Current: ${summaryText(chapters.current)}` : undefined}
  >
    {#snippet actions()}{@render controls()}{/snippet}
    {@render sectionsList()}
  </Page>
{/if}

{#if picked}
  <MigrateSheet
    bind:open={sheetOpen}
    fromTitle={series.title}
    toTitle={picked.card.title}
    toSource={picked.source.name}
    current={chapters.current}
    target={stateOf(picked.card.id)}
    busy={working}
    {error}
    onconfirm={confirm}
  />
{/if}

<style>
  .inline {
    display: flex;
    flex-direction: column;
    gap: 10px;
  }
  .head {
    display: flex;
    align-items: center;
    gap: 12px;
    justify-content: space-between;
  }
  .field {
    width: min(340px, 40vw);
  }
  .block {
    display: flex;
    flex-direction: column;
    gap: 10px;
    margin-bottom: 18px;
  }
  .src {
    display: flex;
    align-items: center;
    gap: 8px;
    margin: 0;
  }
  .shelf {
    display: flex;
    gap: 12px;
    overflow-x: auto;
    padding: 4px 2px 8px;
  }
  .skc {
    width: 120px;
    flex: none;
    display: flex;
    flex-direction: column;
    gap: 6px;
  }
  .card {
    flex: none;
    width: 120px;
    display: flex;
    flex-direction: column;
    gap: 5px;
    padding: 0;
    border: none;
    background: none;
    text-align: left;
    color: inherit;
    border-radius: var(--radius-md);
  }
  .cv {
    display: block;
    border-radius: var(--radius-md);
    overflow: hidden;
  }
  .card:hover .cv {
    box-shadow: 0 0 0 2px var(--color-primary);
  }
  .ti {
    font-size: 13px;
    font-weight: 600;
    display: -webkit-box;
    -webkit-line-clamp: 2;
    line-clamp: 2;
    -webkit-box-orient: vertical;
    overflow: hidden;
  }
  .ch {
    font-size: 11.5px;
  }
  .top {
    margin: 0;
    display: flex;
    align-items: center;
    gap: 8px;
  }
  .ahead {
    display: inline-flex;
    align-items: center;
    gap: 2px;
    color: var(--color-primary);
    font-weight: 700;
  }
  .err {
    display: flex;
    align-items: center;
    gap: 8px;
    margin: 0;
    color: var(--sys-red, #d33);
  }
</style>
