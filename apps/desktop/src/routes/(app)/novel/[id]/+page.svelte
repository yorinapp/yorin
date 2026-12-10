<script lang="ts">
  import { page } from '$app/state';
  import NovelTitle from '$lib/novels/NovelTitle.svelte';

  const id = $derived(Number(page.params.id));
</script>

<div
  style:--mode-accent="var(--mode-novels)"
  style:--mode-glow="var(--mode-novels-glow)"
  style:--mode-on="var(--mode-novels-on)"
>
  {#key id}<NovelTitle {id} />{/key}
</div>
