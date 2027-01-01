<script lang="ts">
  import SeeAll from '$lib/tracking/SeeAll.svelte';
  import type { Snapshot } from './$types';

  let view = $state<SeeAll>();
  export const snapshot: Snapshot<ReturnType<SeeAll['capture']> | undefined> = {
    capture: () => view?.capture(),
    restore: (s) => s && view?.restore(s),
  };
</script>

<SeeAll bind:this={view} />
