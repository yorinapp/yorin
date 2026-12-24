<script lang="ts">
  import IconButton from '$lib/ds/components/IconButton.svelte';
  import { openMenu } from '$lib/manga/menu';
  import { updateErrorItem } from './menu';
  import { updateErrors } from './store.svelte';
  import UpdateErrorsSheet from './UpdateErrorsSheet.svelte';
  import type { UpdateScope } from './types';

  /** The library toolbar's ⋯ menu for the Anime, Movies & TV and Books libraries: "Update errors (N)" opens the sheet. */
  let { scope }: { scope: UpdateScope } = $props();
  let open = $state(false);

  $effect(() => {
    updateErrors.init();
    void updateErrors.load(scope);
  });
</script>

<IconButton
  icon="more"
  label="Library menu"
  onclick={(e: MouseEvent) =>
    openMenu(e, [updateErrorItem(updateErrors.get(scope).items.length, () => (open = true))])}
/>
<UpdateErrorsSheet bind:open {scope} />
