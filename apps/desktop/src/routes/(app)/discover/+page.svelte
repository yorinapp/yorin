<script lang="ts">
  import Discover from '$lib/shell/Discover.svelte';
  import NovelDiscover from '$lib/novels/NovelDiscover.svelte';
  import { settings } from '$lib/settings/settings.svelte';
</script>

{#if settings.value.mode === 'novels'}
  <NovelDiscover />
{:else}
  <Discover />
{/if}
