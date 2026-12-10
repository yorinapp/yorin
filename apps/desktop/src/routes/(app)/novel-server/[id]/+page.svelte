<script lang="ts">
  import { page } from '$app/state';
  import OpdsBrowse from '$lib/novels/OpdsBrowse.svelte';

  const sourceId = $derived(page.params.id ?? '');
</script>

<div
  style:--mode-accent="var(--mode-novels)"
  style:--mode-glow="var(--mode-novels-glow)"
  style:--mode-on="var(--mode-novels-on)"
>
  {#key sourceId}<OpdsBrowse {sourceId} />{/key}
</div>
