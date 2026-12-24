<script lang="ts">
  import { page } from '$app/state';
  import NovelBrowse from '$lib/novels/NovelBrowse.svelte';

  const sourceId = $derived(page.params.id ?? '');
</script>

<div
  style:--mode-accent="var(--color-primary)"
  style:--mode-glow="var(--color-primary)"
  style:--mode-on="var(--color-on-primary)"
>
  {#key sourceId}<NovelBrowse {sourceId} />{/key}
</div>
