<script lang="ts">
  import { goto } from '$app/navigation';
  import { onMount } from 'svelte';
  import Button from '$lib/ds/components/Button.svelte';
  import EmptyState from '$lib/ds/components/EmptyState.svelte';
  import Group from '$lib/ds/components/Group.svelte';
  import ListRow from '$lib/ds/components/ListRow.svelte';
  import Skeleton from '$lib/ds/components/Skeleton.svelte';
  import Page from '$lib/components/Page.svelte';
  import { plural } from '$lib/manga/format';
  import SourceIcon from '$lib/manga/SourceIcon.svelte';
  import { library, sources } from '$lib/manga/stores.svelte';

  /** Migration's first screen: the sources that have series in your library, with how many (iOS "Migration"). */
  onMount(() => {
    void library.load();
    void sources.load();
  });

  const groups = $derived.by(() => {
    // eslint-disable-next-line svelte/prefer-svelte-reactivity -- built and dropped inside this derivation.
    const byId = new Map<string, { id: string; name: string; count: number }>();
    for (const e of library.entries) {
      const g = byId.get(e.sourceId) ?? {
        id: e.sourceId,
        name: e.sourceName || `Source ${e.sourceId}`,
        count: 0,
      };
      g.count++;
      byId.set(e.sourceId, g);
    }
    return [...byId.values()].sort((a, b) =>
      a.name.localeCompare(b.name, undefined, { sensitivity: 'base' }),
    );
  });
  const infoOf = (id: string) => sources.list.find((s) => s.id === id);
</script>

<Page
  title="Migration"
  eyebrow="Manga"
  subtitle="Move series in your library to the same series on another source, keeping read progress."
  width="narrow"
>
  {#if library.error && !library.entries.length}
    <EmptyState icon="alert" title="Your library didn't load" message={library.error}>
      {#snippet actions()}<Button variant="primary" onclick={() => library.load()}>
          Try again
        </Button>{/snippet}
    </EmptyState>
  {:else if !library.loaded}
    <div class="skeletons">
      {#each [0, 1, 2, 3] as i (i)}<Skeleton height="54px" radius="14px" />{/each}
    </div>
  {:else if !groups.length}
    <EmptyState
      icon="library"
      title="No series to migrate"
      message="Series you add to your library show up here, grouped by the source they come from."
    >
      {#snippet actions()}
        <Button variant="primary" icon="discover" onclick={() => goto('/sources')}>Browse sources</Button>
      {/snippet}
    </EmptyState>
  {:else}
    <Group
      header="Sources with series in your library"
      footer="Pick a source, then a series, or several at once."
    >
      {#each groups as g (g.id)}
        {@const info = infoOf(g.id)}
        <ListRow title={g.name} href="/migrate/{g.id}" chevron>
          {#snippet leading()}
            <SourceIcon src={info?.iconUrl ?? null} name={g.name} local={info?.isLocal ?? false} size={32} />
          {/snippet}
          {#snippet trailing()}<span class="t-2 tabular" aria-label={plural(g.count, 'series', 'series')}>
              {g.count}
            </span>{/snippet}
        </ListRow>
      {/each}
    </Group>
  {/if}
</Page>

<style>
  .skeletons {
    display: flex;
    flex-direction: column;
    gap: 8px;
  }
</style>
