<script lang="ts">
  import { untrack } from 'svelte';
  import { errorText } from '$lib/api';
  import Button from '$lib/ds/components/Button.svelte';
  import Icon from '$lib/ds/components/Icon.svelte';
  import Poster from '$lib/ds/components/Poster.svelte';
  import SearchField from '$lib/ds/components/SearchField.svelte';
  import Sheet from '$lib/ds/components/Sheet.svelte';
  import Skeleton from '$lib/ds/components/Skeleton.svelte';
  import type { NovelDetails, NovelDetailsView } from './api';
  import { authorLine } from './opds';
  import { novelsApi } from './index';

  /**
   * "Change match" / "Find details": a search of the catalogs of this kind of entry (Open Library and Google Books for
   * books, AniList for light and web novels), the likeliest first, each with cover, title, author and year. Picking one
   * links it by hand, which auto-match never overrides.
   */
  let {
    open = $bindable(false),
    novelId,
    title,
    current = null,
    onlinked,
  }: {
    open?: boolean;
    novelId: number;
    title: string;
    /** `catalog:id` of the linked entry. */
    current?: string | null;
    onlinked: (view: NovelDetailsView) => void;
  } = $props();

  let query = $state('');
  let phase = $state<'idle' | 'loading' | 'done' | 'error'>('idle');
  let results = $state<NovelDetails[]>([]);
  let failed = $state<string[]>([]);
  let message = $state('');
  let choosing = $state<string | null>(null);
  let token = 0;
  let timer: ReturnType<typeof setTimeout> | undefined;

  const key = (d: NovelDetails) => `${d.catalog}:${d.id}`;

  async function run(q: string) {
    const t = ++token;
    if (!q.trim()) {
      phase = 'idle';
      results = [];
      return;
    }
    phase = 'loading';
    try {
      const r = await novelsApi.detailsSearch(novelId, q);
      if (t !== token) return;
      results = r.results;
      failed = r.failed;
      phase = 'done';
    } catch (e) {
      if (t !== token) return;
      message = errorText(e);
      phase = 'error';
    }
  }

  // Opening starts with the entry's own title; typing searches after a short pause.
  $effect(() => {
    if (open) {
      untrack(() => {
        query = title;
        void run(title);
      });
    } else {
      token++;
      clearTimeout(timer);
      phase = 'idle';
      results = [];
      choosing = null;
    }
  });

  function typed() {
    clearTimeout(timer);
    timer = setTimeout(() => void run(query), 350);
  }

  async function choose(d: NovelDetails) {
    if (choosing) return;
    choosing = key(d);
    try {
      const v = await novelsApi.detailsLink(novelId, d.catalog, d.id);
      onlinked(v);
      open = false;
    } catch (e) {
      message = errorText(e);
      phase = 'error';
    } finally {
      choosing = null;
    }
  }

  const facts = (d: NovelDetails) =>
    [d.authors.length ? authorLine(d.authors) : null, d.year, d.catalogName].filter(Boolean).join(' · ');
</script>

<Sheet bind:open label="Find details" width={560}>
  <div class="sheet">
    <h2 class="t-title3">{current ? 'Change match' : 'Find details'}</h2>
    <p class="note t-footnote t-2">
      Pick the entry that is this novel. Details come from public catalogs; nothing about you is sent.
    </p>
    <div oninput={typed} role="presentation">
      <SearchField bind:value={query} placeholder="Search by title" autofocus />
    </div>

    <div class="list" aria-live="polite" aria-busy={phase === 'loading'}>
      {#if phase === 'loading'}
        {#each [0, 1, 2, 3] as i (i)}
          <div class="row">
            <span class="thumb"><Skeleton ratio="2 / 3" radius="4px" /></span>
            <span class="what">
              <Skeleton width="60%" height="14px" /><Skeleton width="40%" height="12px" />
            </span>
          </div>
        {/each}
      {:else if phase === 'error'}
        <div class="state">
          <p>{message}</p>
          <Button size="sm" variant="secondary" icon="refresh" onclick={() => void run(query)}>
            Try again
          </Button>
        </div>
      {:else if phase === 'done' && !results.length}
        <div class="state"><p>No results for “{query.trim()}”. Try a shorter title.</p></div>
      {:else}
        {#each results as d (key(d))}
          <div class="row">
            <span class="thumb"><Poster src={d.coverUrl} title={d.title} kind="novels" /></span>
            <span class="what">
              <span class="ct">{d.title}</span>
              <span class="cs">{facts(d)}</span>
            </span>
            {#if current === key(d)}
              <span class="have"><Icon name="check" size={14} stroke={2.4} />Current</span>
            {:else}
              <Button
                size="sm"
                variant="mode"
                loading={choosing === key(d)}
                disabled={choosing !== null}
                onclick={() => void choose(d)}
              >
                Use this
              </Button>
            {/if}
          </div>
        {/each}
        {#if phase === 'done' && failed.length}
          <p class="t-footnote t-2">{failed.join(', ')} did not answer; the rest are shown.</p>
        {/if}
      {/if}
    </div>
  </div>
</Sheet>

<style>
  .sheet {
    display: flex;
    flex-direction: column;
    gap: 12px;
    min-height: 360px;
  }
  h2,
  p {
    margin: 0;
  }
  .list {
    display: flex;
    flex-direction: column;
    gap: 6px;
    max-height: 52vh;
    overflow: auto;
  }
  .row {
    display: flex;
    align-items: center;
    gap: 12px;
    padding: 8px 10px;
    border-radius: var(--radius-md);
    background: var(--color-fill);
  }
  .thumb {
    flex: none;
    width: 40px;
    border-radius: 4px;
    overflow: hidden;
  }
  .what {
    flex: 1;
    min-width: 0;
    display: flex;
    flex-direction: column;
    gap: 3px;
  }
  .ct {
    font-weight: 700;
    font-size: 14px;
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
  }
  .cs {
    font-size: 12px;
    color: var(--color-text-2);
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
  }
  .have {
    display: inline-flex;
    align-items: center;
    gap: 4px;
    font-size: 12px;
    font-weight: 700;
    color: var(--mode-text, var(--color-accent-text));
  }
  .state {
    display: flex;
    flex-direction: column;
    align-items: flex-start;
    gap: 10px;
    padding: 18px 4px;
    color: var(--color-text-2);
    font-size: 14px;
  }
</style>
