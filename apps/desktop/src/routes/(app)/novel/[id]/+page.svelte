<script lang="ts">
  import { page } from '$app/state';
  import NovelTitle from '$lib/novels/NovelTitle.svelte';

  const id = $derived(Number(page.params.id));
</script>

<div
  style:--mode-accent="var(--color-primary)"
  style:--mode-glow="var(--color-primary)"
  style:--mode-on="var(--color-on-primary)"
>
  {#key id}<NovelTitle {id} />{/key}
</div>
