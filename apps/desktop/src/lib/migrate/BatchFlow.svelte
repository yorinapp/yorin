<script lang="ts">
  import { goto } from '$app/navigation';
  import { onMount } from 'svelte';
  import type { SourceInfo } from '$lib/api/types';
  import BatchView from './BatchView.svelte';
  import SourcePicker from './SourcePicker.svelte';
  import { batchSelection } from './store.svelte';

  /** Batch migration: first the target sources and options, then the list of matches. */
  let sourcesChosen = $state<SourceInfo[] | null>(null);
  // Kept when the screen reloads empty: back to the list.
  const series = batchSelection.series;

  onMount(() => {
    if (!series.length) void goto('/migrate', { replaceState: true });
    // Used once: coming back to this screen later must not run the same batch again.
    batchSelection.clear();
  });
</script>

{#if series.length}
  {#if sourcesChosen}
    <BatchView {series} sources={sourcesChosen} />
  {:else}
    <SourcePicker
      title="Select sources"
      excluding={series[0]?.sourceId}
      batchCount={series.length}
      onstart={(list) => (sourcesChosen = list)}
    />
  {/if}
{/if}
