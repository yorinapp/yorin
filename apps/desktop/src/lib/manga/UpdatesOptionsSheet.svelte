<script lang="ts">
  import Segmented from '$lib/ds/components/Segmented.svelte';
  import Sheet from '$lib/ds/components/Sheet.svelte';
  import Toggle from '$lib/ds/components/Toggle.svelte';
  import { settings } from '$lib/settings/settings.svelte';
  import { updatesGroupingLabels, updatesGroupings } from './updateGrouping';

  /** Updates options: how chapters group into rows (as History's "Group chapters" on the phones), saved as you change them. */
  let { open = $bindable(false) }: { open?: boolean } = $props();
</script>

<Sheet bind:open label="Updates options" width={440}>
  <div class="c">
    <h2 class="t-title3">Updates options</h2>
    <div class="field">
      <span class="t-overline">Group chapters</span>
      <Segmented
        label="Group chapters"
        value={settings.value.groupChaptersUpdates}
        onchange={(v) => settings.set('groupChaptersUpdates', v)}
        options={updatesGroupings.map((value) => ({ value, label: updatesGroupingLabels[value] }))}
      />
      <p class="t-2 note">
        {settings.value.groupChaptersUpdates === 'Never'
          ? 'Every new chapter is its own row.'
          : 'The newest chapter is the row; the others of the same title and period fold under it.'}
      </p>
    </div>
    <div class="trow">
      <span>Collapse grouped chapters</span>
      <Toggle
        label="Collapse grouped chapters"
        checked={settings.value.collapseGroupedUpdates}
        disabled={settings.value.groupChaptersUpdates === 'Never'}
        onchange={(v) => settings.set('collapseGroupedUpdates', v)}
      />
    </div>
  </div>
</Sheet>

<style>
  .c {
    display: flex;
    flex-direction: column;
    gap: 16px;
  }
  .field {
    display: flex;
    flex-direction: column;
    gap: 8px;
  }
  .note {
    margin: 0;
    font-size: 13px;
  }
  .trow {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 12px;
  }
</style>
