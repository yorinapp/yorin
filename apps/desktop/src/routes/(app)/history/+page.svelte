<script lang="ts">
  import HistoryView from '$lib/manga/HistoryView.svelte';
  import NovelFeed from '$lib/novels/NovelFeed.svelte';
  import { settings } from '$lib/settings/settings.svelte';
</script>

{#if settings.value.mode === 'novels'}
  <NovelFeed kind="history" />
{:else}
  <HistoryView />
{/if}
