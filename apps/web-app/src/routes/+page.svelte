<script lang="ts">
  import { goto } from '$app/navigation';
  import { page } from '$app/state';
  import Button from '$ds/components/Button.svelte';
  import Chip from '$ds/components/Chip.svelte';
  import EmptyState from '$ds/components/EmptyState.svelte';
  import SearchField from '$ds/components/SearchField.svelte';
  import Skeleton from '$ds/components/Skeleton.svelte';
  import { api, type Card, type Source } from '$lib/api';
  import Cards from '$lib/Cards.svelte';
  import { pref, setPref } from '$lib/store';

  let sources = $state<Source[] | null>(null);
  let failed = $state('');
  api
    .sources()
    .then((r) => (sources = r.sources))
    .catch((e: Error) => (failed = e.message));

  const source = $derived.by(() => {
    const asked = page.url.searchParams.get('source') ?? pref('source');
    return sources?.find((s) => s.id === asked) ?? sources?.[0];
  });
  const q = $derived(page.url.searchParams.get('q') ?? '');
  let typed = $state(page.url.searchParams.get('q') ?? '');

  let rows = $state<{ title: string; items: Card[] }[]>([]);
  let results = $state<Card[]>([]);
  let loading = $state(false);
  let error = $state('');
  let next = $state(1);
  let more = $state(false);
  let run = 0;

  async function load(id: string, query: string, pageNo: number) {
    const mine = ++run;
    loading = true;
    error = '';
    try {
      if (query) {
        const { items } = await api.search(id, query, pageNo);
        if (mine !== run) return;
        const known = new Set(pageNo > 1 ? results.map((c) => c.url) : []);
        const fresh = items.filter((c) => !known.has(c.url));
        results = pageNo > 1 ? [...results, ...fresh] : fresh;
        next = pageNo + 1;
        more = fresh.length > 0;
      } else {
        const home = await api.home(id);
        if (mine !== run) return;
        rows = home.rows;
      }
    } catch (e) {
      if (mine === run) error = (e as Error).message;
    } finally {
      if (mine === run) loading = false;
    }
  }

  $effect(() => {
    const id = source?.id;
    const query = q;
    if (!id) return;
    rows = [];
    results = [];
    more = false;
    void load(id, query, 1);
  });

  function show(id: string, query: string) {
    setPref('source', id);
    const params = new URLSearchParams({ source: id, ...(query ? { q: query } : {}) });
    void goto(`/?${params}`, { reset: false });
  }
</script>

<main class="page">
  {#if failed}
    <p class="error">{failed}</p>
  {:else if sources && !source}
    <EmptyState icon="puzzle" title="No sources yet" message="Add a repository and install an anime source.">
      {#snippet actions()}<Button variant="mode" onclick={() => goto('/sources')}>Add sources</Button>{/snippet}
    </EmptyState>
  {:else if source}
    <div class="bar">
      <SearchField
        bind:value={typed}
        size="lg"
        placeholder="Search {source.name}"
        onkeydown={(e) => {
          if (e.key === 'Enter') show(source.id, typed.trim());
        }}
      />
      <div class="chips">
        {#each sources ?? [] as s (s.id)}
          <Chip selected={s.id === source.id} onclick={() => show(s.id, typed.trim())}>{s.name}</Chip>
        {/each}
      </div>
    </div>

    {#if error}
      <div class="error" role="alert">
        {error}
        <Button size="sm" onclick={() => load(source.id, q, 1)}>Try again</Button>
      </div>
    {/if}

    {#if q}
      <Cards items={results} source={source.id} />
      {#if !loading && !error && !results.length}
        <EmptyState icon="search-x" title="Nothing found" message="Try another spelling or another source." />
      {/if}
      {#if more && !loading}
        <div class="more"><Button onclick={() => load(source.id, q, next)}>Load more</Button></div>
      {/if}
    {:else}
      {#each rows as row, i (i)}
        <section>
          <h2 class="t-title3">{row.title}</h2>
          <Cards items={row.items} source={source.id} row />
        </section>
      {/each}
      {#if !loading && !error && !rows.length}
        <EmptyState icon="search" title="Search {source.name}" message="This source has no home rows." />
      {/if}
    {/if}

    {#if loading}
      <div class="grid skeletons" aria-label="Loading">
        {#each { length: 12 } as _, i (i)}<Skeleton ratio="2 / 3" height="auto" />{/each}
      </div>
    {/if}
  {/if}
</main>

<style>
  .bar {
    display: flex;
    flex-direction: column;
    gap: var(--space-3);
    margin-bottom: var(--space-6);
  }
  .chips {
    display: flex;
    gap: var(--space-2);
    overflow-x: auto;
    padding: 2px;
  }
  .chips :global(button) {
    flex: none;
  }
  section {
    margin-bottom: var(--space-6);
  }
  .error {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: var(--space-3);
    margin-bottom: var(--space-4);
  }
  .skeletons {
    margin-top: var(--space-4);
  }
  .more {
    display: flex;
    justify-content: center;
    margin-top: var(--space-6);
  }
</style>
