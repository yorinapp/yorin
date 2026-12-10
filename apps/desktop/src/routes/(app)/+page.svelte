<script lang="ts">
  import Home from '$lib/shell/Home.svelte';
  import NovelHome from '$lib/novels/NovelHome.svelte';
  import { settings } from '$lib/settings/settings.svelte';
</script>

{#if settings.value.mode === 'novels'}
  <NovelHome />
{:else}
  <Home />
{/if}
