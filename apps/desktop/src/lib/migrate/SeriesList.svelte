<script lang="ts">
  import { goto } from '$app/navigation';
  import { onMount } from 'svelte';
  import Button from '$lib/ds/components/Button.svelte';
  import EmptyState from '$lib/ds/components/EmptyState.svelte';
  import Icon from '$lib/ds/components/Icon.svelte';
  import Skeleton from '$lib/ds/components/Skeleton.svelte';
  import { keys } from '$lib/keys/scopes.svelte';
  import Page from '$lib/components/Page.svelte';
  import Cover from '$lib/manga/Cover.svelte';
  import { plural } from '$lib/manga/format';
  import { library } from '$lib/manga/stores.svelte';
  import { batchSelection, migrateHref } from './store.svelte';

  /** One source's library series: click one to migrate it, or Select several (or all) to migrate them together. */
  let { sourceId }: { sourceId: string } = $props();

  let selecting = $state(false);
  let selection = $state<number[]>([]);

  // Re-read on mount: series migrated away (by a batch) leave the list.
  onMount(() => {
    void library.load();
    selecting = false;
    selection = [];
  });

  const all = $derived(
    library.entries
      .filter((e) => e.sourceId === sourceId)
      .sort((a, b) => a.title.localeCompare(b.title, undefined, { sensitivity: 'base' })),
  );
  const sourceName = $derived(all[0]?.sourceName ?? 'Source');
  const chosen = $derived(selection.filter((id) => all.some((e) => e.id === id)));
  const allSelected = $derived(all.length > 0 && chosen.length === all.length);

  function toggle(id: number) {
    selection = selection.includes(id) ? selection.filter((i) => i !== id) : [...selection, id];
  }
  function startSelecting() {
    selection = all.map((e) => e.id);
    selecting = true;
  }
  function stopSelecting() {
    selecting = false;
    selection = [];
  }
  function migrateSelected() {
    batchSelection.set(
      all
        .filter((e) => chosen.includes(e.id))
        .map((e) => ({
          id: e.id,
          sourceId: e.sourceId,
          title: e.title,
          thumbnailUrl: e.thumbnailUrl,
          chapters: e.total,
        })),
    );
    void goto('/migrate/batch');
  }

  $effect(() => {
    if (!selecting) return;
    return keys.push('migrate-select', [{ combo: 'Escape', run: stopSelecting, label: 'Stop selecting' }]);
  });
</script>

<Page
  title={selecting ? `${chosen.length} of ${all.length} selected` : sourceName}
  eyebrow={selecting ? 'Migration' : 'Migration · choose a series'}
  width="narrow"
>
  {#snippet actions()}
    {#if selecting}
      <Button variant="ghost" onclick={() => (selection = allSelected ? [] : all.map((e) => e.id))}>
        {allSelected ? 'Deselect all' : 'Select all'}
      </Button>
      <Button variant="secondary" onclick={stopSelecting}>Cancel</Button>
    {:else if all.length > 1}
      <Button variant="secondary" icon="list-checks" onclick={startSelecting}>Select</Button>
    {/if}
  {/snippet}

  {#if library.error && !library.entries.length}
    <EmptyState icon="alert" title="Your library didn't load" message={library.error}>
      {#snippet actions()}<Button variant="primary" onclick={() => library.load()}>
          Try again
        </Button>{/snippet}
    </EmptyState>
  {:else if !library.loaded}
    <div class="list">
      {#each [0, 1, 2, 3, 4] as i (i)}<Skeleton height="64px" radius="14px" />{/each}
    </div>
  {:else if !all.length}
    <EmptyState
      icon="library"
      title="Nothing left on this source"
      message="Every series from here has moved or left your library."
    >
      {#snippet actions()}
        <Button variant="primary" onclick={() => goto('/migrate')}>Back to sources</Button>
      {/snippet}
    </EmptyState>
  {:else}
    {#if !selecting && all.length > 1}
      <p class="t-2 hint">
        Click a series to find it on another source, or Select several (or all {all.length}) to migrate them
        together.
      </p>
    {/if}
    <ul class="list" role={selecting ? 'listbox' : 'list'} aria-multiselectable={selecting || undefined}>
      {#each all as e (e.id)}
        <li>
          {#if selecting}
            {@const on = chosen.includes(e.id)}
            <button
              type="button"
              class="row"
              class:on
              role="option"
              aria-selected={on}
              onclick={() => toggle(e.id)}
            >
              <span class="check" aria-hidden="true">
                {#if on}<Icon name="check-circle" size={22} stroke={2} />{:else}<Icon
                    name="circle-x"
                    size={22}
                    stroke={1.6}
                  />{/if}
              </span>
              {@render body(e)}
            </button>
          {:else}
            <a class="row" href={migrateHref(e.id)}>{@render body(e)}</a>
          {/if}
        </li>
      {/each}
    </ul>
  {/if}
</Page>

{#if selecting}
  <div class="dock">
    <Button variant="primary" size="lg" disabled={!chosen.length} onclick={migrateSelected}>
      Migrate {plural(chosen.length, 'series', 'series')}
    </Button>
  </div>
{/if}

{#snippet body(e: (typeof all)[number])}
  <span class="cover"><Cover src={e.thumbnailUrl} title={e.title} /></span>
  <span class="text">
    <span class="title">{e.title}</span>
    <span class="sub t-2">{plural(e.total, 'chapter')}</span>
  </span>
{/snippet}

<style>
  .list {
    display: flex;
    flex-direction: column;
    gap: 6px;
    list-style: none;
    margin: 0;
    padding: 0;
  }
  .hint {
    margin: 0 0 4px;
  }
  .row {
    display: flex;
    align-items: center;
    gap: 14px;
    width: 100%;
    padding: 8px 14px 8px 10px;
    border: none;
    border-radius: var(--radius-lg);
    background: var(--color-card);
    text-align: left;
    color: inherit;
    box-shadow: inset 0 0 0 1px var(--color-hairline);
    transition: background var(--dur-fast);
  }
  .row:hover {
    background: var(--color-hover);
  }
  .row.on {
    box-shadow: inset 0 0 0 2px var(--color-primary);
  }
  .check {
    display: grid;
    color: var(--color-text-3);
  }
  .on .check {
    color: var(--color-primary);
  }
  .cover {
    width: 40px;
    flex: none;
  }
  .text {
    display: flex;
    flex-direction: column;
    min-width: 0;
  }
  .title {
    font-weight: 600;
    font-size: 14px;
  }
  .dock {
    position: fixed;
    z-index: 120;
    left: 0;
    right: 0;
    bottom: 22px;
    display: flex;
    justify-content: center;
    pointer-events: none;
  }
  .dock :global(button) {
    pointer-events: auto;
  }
</style>
