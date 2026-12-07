<script lang="ts">
  import { errorText } from '$lib/api';
  import Button from '$lib/ds/components/Button.svelte';
  import Icon from '$lib/ds/components/Icon.svelte';
  import Sheet from '$lib/ds/components/Sheet.svelte';
  import { repoLinkKind, repoLinkMessage } from '$lib/repoLink';
  import { ui } from '$lib/stores/ui.svelte';
  import { mediaApi } from './index';
  import type { PluginRepoPreview } from './types';

  /**
   * Add a Nuvio- or SkyStream-format plugin repository (docs/NUVIO_PLUGINS.md, docs/CLOUDSTREAM_SKYSTREAM.md): paste
   * a link, preview its providers (or a bundle of repositories), then add or update it.
   */
  let { open = $bindable(false), onadded }: { open?: boolean; onadded: () => void } = $props();

  let link = $state('');
  let preview = $state<PluginRepoPreview | null>(null);
  let error = $state<string | null>(null);
  let busy = $state(false);

  $effect(() => {
    if (open) {
      link = '';
      preview = null;
      error = null;
    }
  });

  async function doPreview() {
    if (!link.trim()) return;
    preview = null;
    const known = repoLinkKind(link);
    error = known && repoLinkMessage(known, 'plugins');
    if (known) return;
    busy = true;
    try {
      preview = await mediaApi.previewPluginRepo(link);
    } catch (e) {
      error = errorText(e);
    } finally {
      busy = false;
    }
  }

  async function add() {
    busy = true;
    try {
      const added = await mediaApi.addPluginRepo(link);
      open = false;
      onadded();
      const failed = added.flatMap((r) => r.providers).filter((p) => p.error).length;
      const bundle = (preview?.bundle.length ?? 0) > 0;
      const missed = bundle ? (preview?.bundle.length ?? 0) - added.length : 0;
      ui.toast({
        title: bundle
          ? `${added.length} repositor${added.length === 1 ? 'y' : 'ies'} added`
          : preview?.added
            ? `${added[0]?.name} updated`
            : `${added[0]?.name} added`,
        detail:
          [
            missed ? `${missed} could not be read` : null,
            failed ? `${failed} provider${failed === 1 ? '' : 's'} could not be downloaded` : null,
          ]
            .filter(Boolean)
            .join(' · ') || undefined,
        tone: failed || missed ? 'danger' : 'success',
      });
    } catch (e) {
      error = errorText(e);
    } finally {
      busy = false;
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

<Sheet bind:open label="Add plugin repository" width={500}>
  <div class="sheet">
    <h2 class="t-title3">Add plugin repository</h2>
    <p class="t-2">
      Paste the link to a Nuvio repository (its manifest.json, or the folder that holds it), a SkyStream
      repository (its repo.json), a bundle that lists several repositories (such as a mega_repo.json), or a
      GitHub repository page. CloudStream repositories can't be added: their extensions are Android code made
      for the CloudStream app.
    </p>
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
        aria-label="Repository link"
        data-autofocus
      />
      {#if link.trim()}
        <Button type="submit" loading={busy && !preview}>Preview</Button>
      {:else}
        <Button type="button" onclick={paste}>Paste</Button>
      {/if}
    </form>
    {#if error}<p class="err">{error}</p>{/if}
    {#if preview}
      <div class="card">
        <span class="main">
          <span class="name">{preview.name}</span>
          <span class="sub">
            {[
              preview.format === 'skystream' ? 'SkyStream' : preview.format === 'bundle' ? 'Bundle' : null,
              preview.version ? `v${preview.version}` : null,
              preview.host,
              preview.author,
            ]
              .filter(Boolean)
              .join(' · ')}
          </span>
        </span>
        {#if preview.description}<p class="desc">{preview.description}</p>{/if}
        {#if preview.bundle.length}
          <div class="caps">
            {#each preview.bundle as r (r)}
              <span class="cap tint">{r.replace(/^https?:\/\//, '')}</span>
            {/each}
          </div>
          <p class="sub">Each repository is added on its own, with its providers turned on.</p>
        {:else}
          <div class="caps">
            {#each preview.providers as p (p.id)}
              <span class="cap" class:tint={p.enabled}>{p.name}</span>
            {/each}
          </div>
          <p class="sub">
            {preview.providers.length} provider{preview.providers.length === 1 ? '' : 's'},
            {preview.providers.filter((p) => p.enabled).length} turned on. You can switch each one later.
          </p>
        {/if}
      </div>
      <p class="third">
        <Icon name="alert" size={15} />
        <span>
          Plugins are third-party code you choose to install. Yorin doesn't check what they do or the sites
          they get streams from. They run sandboxed, with network access only. Add repositories you trust.
        </span>
      </p>
      <Button variant="mode" full loading={busy} onclick={add}>
        {preview.bundle.length
          ? `Add ${preview.bundle.length} repositories`
          : preview.added
            ? 'Update repository'
            : 'Add repository'}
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
  .main {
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
  .third {
    display: flex;
    gap: 8px;
    align-items: flex-start;
    padding: 10px 12px;
    border-radius: 12px;
    background: color-mix(in srgb, var(--sys-orange) 12%, transparent);
    color: var(--color-text);
    font-size: 13px;
  }
  .third :global(.yorin-icon) {
    flex: none;
    margin-top: 2px;
    color: var(--sys-orange);
  }
</style>
