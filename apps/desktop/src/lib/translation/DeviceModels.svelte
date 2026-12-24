<script lang="ts">
  import { onMount } from 'svelte';
  import Button from '$lib/ds/components/Button.svelte';
  import Group from '$lib/ds/components/Group.svelte';
  import Icon from '$lib/ds/components/Icon.svelte';
  import ListRow from '$lib/ds/components/ListRow.svelte';
  import ProgressBar from '$lib/ds/components/ProgressBar.svelte';
  import SearchField from '$lib/ds/components/SearchField.svelte';
  import { ui } from '$lib/stores/ui.svelte';
  import { translationApi } from './index';
  import { size } from './format';
  import { translation } from './store.svelte';
  import type { AiModel, DevicePair, DeviceProgress } from './types';

  /**
   * On-device AI models (Gemma, Qwen: GGUF files run by llama.cpp), best quality; then Mozilla's Bergamot models (the ones Firefox Translations uses), CPU only, one per language
   * pair. Downloaded pairs list with their size and Delete; "Download a language pair" picks one more.
   */
  let { header = 'Languages: quick, small' }: { header?: string } = $props();

  let pairs = $state<DevicePair[]>([]);
  let loading = $state(true);
  let failed = $state<string | null>(null);
  let query = $state('');
  let progress = $state<DeviceProgress | null>(null);
  let ai = $state<AiModel[]>([]);
  let aiErrors = $state<Record<string, string>>({});
  const s = $derived(translation.settings);
  const inUse = (m: AiModel) => s?.mode === 'device' && s.deviceModel === m.id;
  const inUseModel = $derived(ai.find(inUse));
  const gb = (bytes: number) => Math.max(0.5, Math.round(((bytes * 1.3) / 1024 ** 3) * 2) / 2);

  const installed = $derived(pairs.filter((p) => p.installed));
  const available = $derived(
    pairs.filter(
      (p) => !p.installed && `${p.fromName} ${p.toName}`.toLowerCase().includes(query.trim().toLowerCase()),
    ),
  );
  const shown = $derived(available.slice(0, 30));
  const hidden = $derived(available.length - shown.length);

  async function load(refresh = false) {
    loading = true;
    try {
      pairs = await translationApi.devicePairs(refresh);
      failed = pairs.length === 0 ? "Couldn't load the list of models. Check your connection." : null;
    } catch (e) {
      failed = e instanceof Error ? e.message : String(e);
    } finally {
      loading = false;
    }
  }

  async function loadAi() {
    ai = await translationApi.aiModels().catch(() => []);
  }

  onMount(() => {
    void load();
    void translation.load();
    void loadAi();
    const off = translationApi.onDeviceProgress((p) => (progress = p));
    const offAi = translationApi.onAiProgress((p) => {
      ai = ai.map((m) => (m.id === p.id ? { ...m, state: 'downloading', done: p.done, total: p.total } : m));
    });
    const offSettings = translationApi.onSettingsChanged(() => void loadAi());
    return () => {
      void off.then((f) => f());
      void offAi.then((f) => f());
      void offSettings.then((f) => f());
    };
  });

  async function aiDownload(m: AiModel) {
    delete aiErrors[m.id];
    ai = ai.map((x) => (x.id === m.id ? { ...x, state: 'downloading', done: 0 } : x));
    try {
      await translationApi.aiDownload(m.id);
    } catch (e) {
      aiErrors[m.id] = e instanceof Error ? e.message : String(e);
    } finally {
      await loadAi();
    }
  }

  async function aiUse(m: AiModel) {
    await translation.save({ mode: 'device', deviceModel: m.id });
  }

  async function aiRemove(m: AiModel) {
    await translationApi.aiDelete(m.id);
    await loadAi();
    if (translation.settings?.deviceModel === m.id) await translation.save({ deviceModel: '' });
  }

  async function download(p: DevicePair) {
    const { from, to } = p;
    progress = { from, to, done: 0, total: 1 };
    try {
      await translationApi.deviceDownload(from, to);
      ui.toast({ title: 'Model downloaded', detail: label(from, to) });
    } catch (e) {
      ui.toast({
        title: "Couldn't download the model",
        detail: e instanceof Error ? e.message : String(e),
        tone: 'danger',
      });
    } finally {
      progress = null;
      await load();
    }
  }

  async function remove(p: DevicePair) {
    await translationApi.deviceDelete(p.from, p.to);
    const { bergamot } = await import('./device/bergamot');
    await bergamot.forget(p.from, p.to);
    await load();
  }

  const label = (from: string, to: string) => {
    const p = pairs.find((x) => x.from === from && x.to === to);
    return `${p?.fromName ?? from} → ${p?.toName ?? to}`;
  };
</script>

{#if ai.length}
  <Group
    header="AI model: best quality offline"
    footer={inUseModel
      ? `Uses about ${gb(inUseModel.bytes)} GB of memory while translating, and frees it when idle.`
      : 'A model uses about 1.3 times its size in memory while translating, and frees it when idle.'}
  >
    {#each ai as m (m.id)}
      <ListRow
        title={m.name}
        subtitle={aiErrors[m.id] ??
          (m.state === 'downloading'
            ? `${size(m.done)} of ${size(m.total)}`
            : m.state === 'unsupported'
              ? `Needs ${m.minMemoryGb} GB of memory`
              : `${m.blurb} · ${size(m.bytes)}`)}
      >
        {#snippet leading()}<span class="tile" aria-hidden="true">{m.name.slice(0, 1)}</span>{/snippet}
        {#snippet trailing()}
          {#if m.state === 'downloading'}
            <span class="prog" role="status">
              <ProgressBar value={m.total ? m.done / m.total : 0} />
              <Button size="sm" variant="ghost" onclick={() => void translationApi.aiCancel(m.id)}>
                Cancel
              </Button>
            </span>
          {:else if m.state === 'downloaded'}
            {#if inUse(m)}
              <button
                class="use"
                aria-label="Stop using {m.name}"
                onclick={() => void translation.save({ deviceModel: '' })}
              >
                <Icon name="check" size={15} stroke={2.6} /> In use
              </button>
            {:else}
              <Button size="sm" variant="secondary" onclick={() => void aiUse(m)}>Use</Button>
            {/if}
            <button class="del" aria-label="Delete {m.name}" onclick={() => void aiRemove(m)}>
              <Icon name="trash" size={16} />
            </button>
          {:else if m.state === 'notDownloaded'}
            <Button size="sm" variant="secondary" onclick={() => void aiDownload(m)}>
              {aiErrors[m.id] ? 'Retry' : 'Download'}
            </Button>
          {/if}
        {/snippet}
      </ListRow>
    {/each}
  </Group>
{/if}

<div class="search">
  <SearchField bind:value={query} placeholder="Search languages" />
</div>

<Group
  {header}
  footer="Models come from Mozilla (Firefox Translations) and run on this computer. Languages with no direct model go through English when both halves are downloaded."
>
  {#each installed as p (p.from + p.to)}
    <ListRow title="{p.fromName} → {p.toName}" subtitle="Downloaded · {size(p.bytes)}">
      {#snippet trailing()}
        <span class="ok" aria-hidden="true"><Icon name="check" size={16} stroke={2.6} /></span>
        <button class="del" aria-label="Delete {p.fromName} to {p.toName}" onclick={() => void remove(p)}>
          <Icon name="trash" size={16} />
        </button>
      {/snippet}
    </ListRow>
  {/each}
  {#if installed.length === 0 && !loading}
    <ListRow
      title="No languages downloaded"
      subtitle="Download a language pair to translate without the internet"
    />
  {/if}
  {#each shown as p (p.from + p.to)}
    <ListRow title="{p.fromName} → {p.toName}">
      {#snippet trailing()}
        {#if progress && progress.from === p.from && progress.to === p.to}
          <span class="prog" role="status">
            <ProgressBar value={progress.total ? progress.done / progress.total : 0} />
            <span>{size(progress.done)} / {size(progress.total)}</span>
          </span>
        {:else}
          <Button size="sm" variant="secondary" disabled={!!progress} onclick={() => void download(p)}>
            Download · {size(p.bytes)}
          </Button>
        {/if}
      {/snippet}
    </ListRow>
  {/each}
  {#if loading || failed || hidden > 0}
    <ListRow
      title={failed ?? (loading ? 'Loading the list…' : `${hidden} more languages`)}
      subtitle={hidden > 0 && !loading && !failed ? 'Search to find a language' : undefined}
    />
  {/if}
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
  .del:hover {
    background: color-mix(in srgb, var(--sys-red, #ff453a) 14%, transparent);
  }
  .ok {
    display: inline-grid;
    place-items: center;
    color: var(--color-success);
  }
  .tile {
    display: inline-grid;
    place-items: center;
    flex: none;
    width: 30px;
    height: 30px;
    border-radius: 8px;
    background: var(--color-fill-2);
    font-size: 14px;
    font-weight: 700;
  }
  .use {
    display: inline-flex;
    align-items: center;
    gap: 4px;
    border: 0;
    background: none;
    color: var(--color-success);
    font: inherit;
    font-size: 13px;
    font-weight: 600;
    cursor: pointer;
  }
  .search {
    margin-top: 22px;
    margin-bottom: 10px;
  }
  .prog {
    display: flex;
    align-items: center;
    gap: 8px;
    width: 220px;
    font-size: 12px;
    color: var(--color-text-2);
  }
</style>
