<script lang="ts">
  import { errorText } from '$lib/api';
  import Button from '$lib/ds/components/Button.svelte';
  import Sheet from '$lib/ds/components/Sheet.svelte';
  import SourceIcon from '$lib/manga/SourceIcon.svelte';
  import { ui } from '$lib/stores/ui.svelte';
  import { mediaApi } from './index';
  import type { StremioPreview } from './types';

  /** Add a Stremio add-on by link: paste, preview what it serves, install (or update the same add-on). */
  let { open = $bindable(false), onadded }: { open?: boolean; onadded: () => void } = $props();

  let link = $state('');
  let preview = $state<StremioPreview | null>(null);
  let previewError = $state<string | null>(null);
  let previewing = $state(false);
  let installing = $state(false);

  $effect(() => {
    if (open) {
      link = '';
      preview = null;
      previewError = null;
    }
  });

  async function doPreview() {
    if (!link.trim()) return;
    previewing = true;
    previewError = null;
    preview = null;
    try {
      preview = await mediaApi.previewAddon(link);
    } catch (e) {
      previewError = errorText(e);
    } finally {
      previewing = false;
    }
  }

  async function doInstall() {
    installing = true;
    try {
      const a = await mediaApi.installAddon(link);
      open = false;
      onadded();
      ui.toast({ title: preview?.replaces ? `${a.name} updated` : `${a.name} added`, tone: 'success' });
    } catch (e) {
      previewError = errorText(e);
    } finally {
      installing = false;
    }
  }

  async function paste() {
    try {
      link = (await navigator.clipboard.readText()).trim();
      void doPreview();
    } catch {
      /* clipboard not available */
    }
  }
</script>

<Sheet bind:open label="Add add-on" width={480}>
  <div class="sheet">
    <h2 class="t-title3">Add add-on</h2>
    <p class="t-2">Paste an add-on link (manifest.json or stremio://).</p>
    <form
      class="add"
      onsubmit={(e) => {
        e.preventDefault();
        void doPreview();
      }}
    >
      <input
        bind:value={link}
        placeholder="https://…/manifest.json"
        aria-label="Add-on link"
        data-autofocus
      />
      {#if link.trim()}
        <Button type="submit" loading={previewing}>Preview</Button>
      {:else}
        <Button type="button" onclick={paste}>Paste</Button>
      {/if}
    </form>
    {#if previewError}<p class="err">{previewError}</p>{/if}
    {#if preview}
      <div class="card">
        <div class="cardhead">
          <SourceIcon src={preview.logo} name={preview.name} size={48} />
          <span class="main">
            <span class="name">{preview.name}</span>
            <span class="sub">v{preview.version} · {preview.host}</span>
          </span>
        </div>
        {#if preview.description}<p class="desc">{preview.description}</p>{/if}
        <div class="caps">
          {#each preview.types as t (t)}<span class="cap">{t}</span>{/each}
          {#each preview.resources as r (r)}<span class="cap tint">{r}</span>{/each}
        </div>
        {#if preview.configurationRequired}<p class="warnText">
            This add-on needs to be configured on its site first.
          </p>{/if}
      </div>
      <Button variant="mode" full loading={installing} onclick={doInstall}>
        {preview.replaces ? 'Update add-on' : 'Install'}
      </Button>
    {/if}
  </div>
</Sheet>

<style>
  .sheet {
    display: flex;
    flex-direction: column;
    gap: 12px;
  }
  .add {
    display: flex;
    gap: 8px;
  }
  .add input {
    flex: 1;
    height: 36px;
    padding: 0 12px;
    border: none;
    border-radius: var(--radius-sm);
    background: var(--color-fill);
    color: var(--color-text);
  }
  .err {
    color: var(--color-danger);
    font-size: 13px;
  }
  .card {
    display: flex;
    flex-direction: column;
    gap: 10px;
    padding: 14px;
    border-radius: 14px;
    background: var(--color-card);
    box-shadow: 0 0 0 0.5px var(--color-hairline);
  }
  .cardhead {
    display: flex;
    gap: 12px;
    align-items: center;
  }
  .main {
    flex: 1;
    display: flex;
    flex-direction: column;
    min-width: 0;
  }
  .name {
    font-weight: 600;
    font-size: 17px;
  }
  .sub {
    font-size: 12.5px;
    color: var(--color-text-2);
  }
  .desc {
    font-size: 13.5px;
    display: -webkit-box;
    -webkit-line-clamp: 4;
    line-clamp: 4;
    -webkit-box-orient: vertical;
    overflow: hidden;
  }
  .caps {
    display: flex;
    flex-wrap: wrap;
    gap: 6px;
  }
  .cap {
    padding: 2px 9px;
    border-radius: 10px;
    background: var(--color-fill);
    font-size: 12px;
    font-weight: 600;
  }
  .cap.tint {
    background: color-mix(in srgb, var(--mode-accent) 14%, transparent);
    color: var(--mode-accent);
  }
  .warnText {
    color: var(--sys-orange);
  }
</style>
