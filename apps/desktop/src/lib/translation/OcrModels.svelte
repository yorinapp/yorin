<script lang="ts">
  import { onMount } from 'svelte';
  import Button from '$lib/ds/components/Button.svelte';
  import Group from '$lib/ds/components/Group.svelte';
  import Icon from '$lib/ds/components/Icon.svelte';
  import ListRow from '$lib/ds/components/ListRow.svelte';
  import ProgressBar from '$lib/ds/components/ProgressBar.svelte';
  import { ui } from '$lib/stores/ui.svelte';
  import { size } from './format';
  import { translationApi } from './index';
  import type { OcrSet } from './types';

  /**
   * Reading text on manga and comic pages in Japanese, Chinese and Korean: Tesseract's language data, one download
   * each (a few MB), then offline. Latin text uses the app's own models (Reader › Select text).
   */
  let sets = $state<OcrSet[]>([]);
  let busy = $state<{ id: string; done: number } | null>(null);

  const load = async () => (sets = await translationApi.ocrSets());
  onMount(() => {
    void load();
    const off = translationApi.onOcrProgress((p) => {
      if (busy?.id === p.id) busy = { id: p.id, done: p.total ? p.done / p.total : 0 };
    });
    return () => void off.then((f) => f());
  });

  async function download(s: OcrSet) {
    busy = { id: s.id, done: 0 };
    try {
      await translationApi.ocrDownload(s.id);
      ui.toast({ title: 'Text reading downloaded', detail: s.name });
    } catch (e) {
      ui.toast({
        title: "Couldn't download the text data",
        detail: e instanceof Error ? e.message : String(e),
        tone: 'danger',
      });
    } finally {
      busy = null;
      await load();
    }
  }
</script>

<Group
  header="Reading text on pages"
  footer="Tesseract (Apache-2.0) runs on this computer. English and other Latin text on pages is read with the app's own models."
>
  {#each sets as s (s.id)}
    <ListRow title={s.name} subtitle={s.installed ? 'Downloaded' : `${size(s.bytes)} to download`}>
      {#snippet trailing()}
        {#if busy?.id === s.id}
          <span class="prog" role="status"><ProgressBar value={busy.done} /></span>
        {:else if s.installed}
          <button
            class="del"
            aria-label="Delete {s.name}"
            onclick={async () => {
              await translationApi.ocrDelete(s.id);
              await load();
            }}
          >
            <Icon name="trash" size={16} />
          </button>
        {:else}
          <Button size="sm" variant="primary" disabled={busy !== null} onclick={() => void download(s)}>
            Download
          </Button>
        {/if}
      {/snippet}
    </ListRow>
  {/each}
</Group>

<style>
  .del {
    display: grid;
    place-items: center;
    width: 30px;
    height: 30px;
    border: 0;
    border-radius: 8px;
    background: transparent;
    color: var(--sys-red, #ff453a);
    cursor: pointer;
  }
  .prog {
    display: block;
    width: 160px;
  }
</style>
