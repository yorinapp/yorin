<script lang="ts">
  import VideoLibrary from '$lib/components/library/VideoLibrary.svelte';
  import MangaLibrary from '$lib/manga/MangaLibrary.svelte';
  import NovelLibrary from '$lib/novels/NovelLibrary.svelte';
  import { settings } from '$lib/settings/settings.svelte';
</script>

{#if settings.value.mode === 'manga'}
  <MangaLibrary />
{:else if settings.value.mode === 'novels'}
  <NovelLibrary />
{:else}
  <VideoLibrary />
{/if}
