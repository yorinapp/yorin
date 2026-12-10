<script lang="ts">
  import { goto } from '$app/navigation';
  import Button from '$lib/ds/components/Button.svelte';
  import Sheet from '$lib/ds/components/Sheet.svelte';
  import { continueOn } from './store.svelte';

  /**
   * Manga and novels need their source: this is never a silent no-op. Install opens Sources filtered to it; Find
   * on another source searches the title (the existing search and migrate flow).
   */
  const m = $derived(continueOn.missing);
  let open = $derived(m !== null);
  $effect(() => {
    if (!open && continueOn.missing) continueOn.missing = null;
  });

  /** There is no novels section on desktop yet: those search everywhere. */
  const kind = $derived(m?.novel ? 'all' : 'manga');
  const page = $derived(m ? Math.round(m.position ?? 0) + 1 : 0);

  function install() {
    if (!m) return;
    const q = encodeURIComponent(m.sourceName);
    open = false;
    void goto(`/sources?kind=${kind}&q=${q}`);
  }
  function another() {
    if (!m) return;
    const q = encodeURIComponent(m.title);
    open = false;
    void goto(`/search?q=${q}&scope=${kind}`);
  }
</script>

<Sheet bind:open label="{m?.sourceName ?? 'Source'} isn’t installed here" width={420}>
  {#if m}
    <div class="c">
      <h2 class="t-title3">{m.sourceName} isn’t installed here</h2>
      <p class="t-2">
        Your {m.deviceName} read {m.unitLabel} from this source. Install it to continue at page {page}, or
        find the same title on a source you have.
      </p>
      <div class="col">
        <Button variant="primary" full data-autofocus onclick={install}>Install {m.sourceName}</Button>
        <Button variant="secondary" full onclick={another}>Find on another source</Button>
        <Button variant="ghost" full onclick={() => (open = false)}>Not now</Button>
      </div>
    </div>
  {/if}
</Sheet>

<style>
  .c {
    display: flex;
    flex-direction: column;
    gap: 10px;
  }
  .col {
    display: flex;
    flex-direction: column;
    gap: 8px;
    margin-top: 12px;
  }
</style>
