<script lang="ts">
  import Button from '$lib/ds/components/Button.svelte';
  import Icon from '$lib/ds/components/Icon.svelte';
  import { failedText } from './format';
  import { updateErrors } from './store.svelte';
  import UpdateErrorsSheet from './UpdateErrorsSheet.svelte';
  import type { UpdateScope } from './types';

  /** A banner on Updates after an update with failures ("6 titles couldn't update · View errors"), opening the sheet. */
  let { scope }: { scope: UpdateScope } = $props();

  const count = $derived(updateErrors.get(scope).items.length);
  let open = $state(false);

  $effect(() => {
    updateErrors.init();
    void updateErrors.load(scope);
  });
</script>

{#if count > 0}
  <div class="banner" role="status">
    <span class="ic"><Icon name="alert" size={16} stroke={2.2} /></span>
    <span class="text">
      <strong>{failedText(count)}</strong>
      <span class="t-2">in the last update</span>
    </span>
    <Button size="sm" variant="secondary" onclick={() => (open = true)}>View errors</Button>
  </div>
{/if}
<UpdateErrorsSheet bind:open {scope} />

<style>
  .banner {
    display: flex;
    align-items: center;
    gap: 12px;
    min-height: 56px;
    padding: 10px 14px;
    margin-bottom: 18px;
    border-radius: var(--radius-lg);
    background: var(--color-card);
    box-shadow: 0 0 0 0.5px var(--color-hairline);
  }
  .ic {
    display: grid;
    place-items: center;
    width: 28px;
    height: 28px;
    border-radius: 8px;
    background: color-mix(in srgb, var(--sys-orange) 18%, transparent);
    color: var(--sys-orange);
  }
  .text {
    flex: 1;
    min-width: 0;
    display: flex;
    flex-wrap: wrap;
    align-items: baseline;
    gap: 4px 8px;
    font-size: 14px;
  }
</style>
