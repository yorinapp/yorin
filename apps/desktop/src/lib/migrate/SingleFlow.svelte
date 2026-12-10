<script lang="ts">
  import { goto } from '$app/navigation';
  import { api, errorText } from '$lib/api';
  import type { MangaDetails, SourceInfo } from '$lib/api/types';
  import Button from '$lib/ds/components/Button.svelte';
  import EmptyState from '$lib/ds/components/EmptyState.svelte';
  import Skeleton from '$lib/ds/components/Skeleton.svelte';
  import Page from '$lib/components/Page.svelte';
  import { sources } from '$lib/manga/stores.svelte';
  import { settings } from '$lib/settings/settings.svelte';
  import { sourceEntries } from './logic';
  import Results from './Results.svelte';
  import SourcePicker from './SourcePicker.svelte';

  /**
   * Migrating one series: first which sources to search and in what order, then every chosen source's results to
   * pick from. `quick` (from a title's page) searches the saved sources straight away, unless none are saved.
   */
  let { mangaId, quick = false }: { mangaId: number; quick?: boolean } = $props();

  let manga = $state<MangaDetails | null>(null);
  let error = $state<string | null>(null);
  let chosen = $state<SourceInfo[] | null>(null);
  let tried = false;

  async function load() {
    error = null;
    try {
      manga = await api.manga(mangaId);
      const list = await sources.load();
      if (quick && !tried) {
        tried = true;
        const saved = sourceEntries({
          sources: list,
          saved: settings.value.migrationSources,
          excluding: manga.sourceId,
        })
          .filter((e) => e.enabled)
          .map((e) => e.source);
        // Nothing saved yet: the picker shows, with every source on.
        if (settings.value.migrationSources && saved.length) chosen = saved;
      }
    } catch (e) {
      error = errorText(e);
    }
  }

  $effect(() => {
    void mangaId;
    chosen = null;
    tried = false;
    void load();
  });
</script>

{#if error}
  <Page title="Migration" width="narrow">
    <EmptyState icon="alert" title="This series didn't load" message={error}>
      {#snippet actions()}
        <Button variant="primary" onclick={load}>Try again</Button>
        <Button variant="ghost" onclick={() => goto('/migrate')}>Back</Button>
      {/snippet}
    </EmptyState>
  </Page>
{:else if !manga}
  <Page title="Migration" width="narrow">
    <Skeleton height="54px" radius="14px" />
  </Page>
{:else if chosen}
  <Results
    series={{ id: manga.id, sourceId: manga.sourceId, title: manga.title, thumbnailUrl: manga.thumbnailUrl }}
    sources={chosen}
    onsources={() => (chosen = null)}
  />
{:else}
  <SourcePicker title="Select sources" excluding={manga.sourceId} onstart={(list) => (chosen = list)} />
{/if}
