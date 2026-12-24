<script lang="ts">
  import { page } from '$app/state';
  import OpdsBrowse from '$lib/novels/OpdsBrowse.svelte';

  const sourceId = $derived(page.params.id ?? '');
</script>

<div
  style:--mode-accent="var(--color-primary)"
  style:--mode-glow="var(--color-primary)"
  style:--mode-on="var(--color-on-primary)"
>
  {#key sourceId}<OpdsBrowse {sourceId} />{/key}
</div>
