<script lang="ts">
  import { errorText } from '$lib/api';
  import Button from '$lib/ds/components/Button.svelte';
  import Sheet from '$lib/ds/components/Sheet.svelte';
  import Skeleton from '$lib/ds/components/Skeleton.svelte';
  import Toggle from '$lib/ds/components/Toggle.svelte';
  import { ui } from '$lib/stores/ui.svelte';
  import { mediaApi } from './index';
  import type { MediaExtension, MediaSourceSettings } from './types';

  /** A media source's own settings (text, secret in the keychain, switch, choice), saved as they change. */
  let { open = $bindable(false), source }: { open?: boolean; source: MediaExtension | null } = $props();

  let data = $state<MediaSourceSettings | null>(null);

  $effect(() => {
    if (!open || !source) return;
    const id = source.sourceId;
    data = null;
    mediaApi
      .sourceSettings(id)
      .then((d) => (data = d))
      .catch((err) => {
        ui.toast({ title: 'Could not load the settings', detail: errorText(err), tone: 'danger' });
        open = false;
      });
  });

  async function set(key: string, value: unknown) {
    if (!source || !data) return;
    data = { ...data, values: { ...data.values, [key]: value } };
    await mediaApi
      .setSourceSetting(source.sourceId, key, value)
      .catch((e) => ui.toast({ title: 'Could not save', detail: errorText(e), tone: 'danger' }));
  }
</script>

<Sheet bind:open label="Source settings" width={460}>
  <div class="sheet">
    <h2 class="t-title3">{source?.name ?? 'Settings'}</h2>
    {#if !data}
      <Skeleton height="40px" />
    {:else}
      {#each data.definitions as d (d.key)}
        <div class="setting">
          <span class="lbl">{d.label}</span>
          {#if d.type === 'bool'}
            <Toggle label={d.label} checked={!!data.values[d.key]} onchange={(v) => void set(d.key, v)} />
          {:else if d.type === 'enum'}
            <select
              value={String(data.values[d.key] ?? d.default ?? '')}
              onchange={(e) => void set(d.key, e.currentTarget.value)}
            >
              {#each d.options as o (o.value)}<option value={o.value}>{o.label}</option>{/each}
            </select>
          {:else if d.type === 'secret'}
            <input
              type="password"
              placeholder={data.values[d.key] === '' ? 'Saved in the keychain' : 'Not set'}
              onchange={(e) => void set(d.key, e.currentTarget.value)}
            />
          {:else}
            <input
              value={String(data.values[d.key] ?? '')}
              onchange={(e) => void set(d.key, e.currentTarget.value)}
            />
          {/if}
        </div>
      {:else}
        <p class="t-2">This source has no settings.</p>
      {/each}
    {/if}
    <div class="end"><Button variant="mode" onclick={() => (open = false)}>Done</Button></div>
  </div>
</Sheet>

<style>
  .sheet {
    display: flex;
    flex-direction: column;
    gap: 12px;
  }
  .setting {
    display: flex;
    align-items: center;
    gap: 12px;
  }
  .lbl {
    flex: 1;
    font-size: 14px;
  }
  .setting input,
  .setting select {
    flex: 0 0 200px;
    height: 36px;
    padding: 0 12px;
    border: none;
    border-radius: var(--radius-sm);
    background: var(--color-fill);
    color: var(--color-text);
  }
  .end {
    display: flex;
    justify-content: flex-end;
  }
</style>
