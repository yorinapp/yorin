<script lang="ts">
  import Badge from '$ds/components/Badge.svelte';
  import Button from '$ds/components/Button.svelte';
  import TextField from '$ds/components/TextField.svelte';
  import { api, type Broken, type CatalogSource, type Repo, type Source } from '$lib/api';

  let repos = $state<Repo[]>([]);
  let offered = $state<CatalogSource[]>([]);
  let installed = $state<Source[]>([]);
  let broken = $state<Broken[]>([]);
  let failures = $state<{ url: string; message: string }[]>([]);
  let link = $state('');
  let busy = $state('');
  let error = $state('');

  async function refresh() {
    const [r, c, s] = await Promise.all([api.repos(), api.catalog(), api.sources()]);
    repos = r;
    offered = c.sources;
    failures = c.failures;
    installed = s.sources;
    broken = s.broken;
  }

  async function run(name: string, action: () => Promise<unknown>) {
    busy = name;
    error = '';
    try {
      await action();
    } catch (e) {
      error = (e as Error).message;
    }
    await refresh().catch((e: Error) => (error = e.message));
    busy = '';
  }
  void run('load', async () => {});

  function add(event: SubmitEvent) {
    event.preventDefault();
    if (!link.trim()) return;
    void run('add', async () => {
      await api.addRepo(link.trim());
      link = '';
    });
  }

  async function installAll() {
    const missing = offered.filter((s) => !s.installed && !s.nsfw);
    const failed: string[] = [];
    for (const s of missing) await api.install(s.id).catch((e: Error) => failed.push(`${s.name}: ${e.message}`));
    if (failed.length) throw new Error(failed.join(' · '));
  }

  /** Installed sources whose repository is gone are still listed, so they can be removed. */
  const orphans = $derived(installed.filter((i) => !offered.some((o) => o.id === i.id)));
</script>

<main class="page">
  <h1 class="t-title2">Sources</h1>
  <p class="t-2">Sources come from repositories you choose. Add one by its link, then install what you want.</p>

  <form onsubmit={add}>
    <TextField label="Repository link" type="url" placeholder="https://example.com/media.json" bind:value={link} />
    <Button type="submit" variant="mode" loading={busy === 'add'} disabled={!!busy}>Add</Button>
  </form>

  {#if error}<p class="error" role="alert">{error}</p>{/if}
  {#each failures as f (f.url)}<p class="error">{f.message}</p>{/each}
  {#each broken as b (b.id)}
    <div class="item">
      <span class="name">{b.name}<span class="t-caption t-3">{b.reason}</span></span>
      <Button size="sm" variant="danger" onclick={() => run(b.id, () => api.uninstall(b.id))}>Remove</Button>
    </div>
  {/each}

  {#each repos as repo (repo.url)}
    <div class="item">
      <span class="name">{repo.name}<span class="t-caption t-3 url">{repo.url}</span></span>
      <Button size="sm" variant="ghost" disabled={!!busy} onclick={() => run('repo', () => api.removeRepo(repo.url))}
        >Remove</Button
      >
    </div>
  {/each}

  {#if offered.length || orphans.length}
    <div class="head">
      <h2 class="t-title3">Anime sources</h2>
      {#if offered.some((s) => !s.installed && !s.nsfw)}
        <Button size="sm" loading={busy === 'all'} disabled={!!busy} onclick={() => run('all', installAll)}>
          Install all
        </Button>
      {/if}
    </div>
    {#each offered as s (s.id)}
      <div class="item">
        <span class="name">
          <span>{s.name} {#if s.nsfw}<Badge tone="danger">18+</Badge>{/if}</span>
          <span class="t-caption t-3">{s.lang.toUpperCase()} · {s.version}</span>
        </span>
        {#if s.hasUpdate}
          <Button size="sm" variant="mode" disabled={!!busy} onclick={() => run(s.id, () => api.install(s.id))}>
            Update
          </Button>
        {/if}
        <Button
          size="sm"
          variant={s.installed ? 'ghost' : 'secondary'}
          loading={busy === s.id}
          disabled={!!busy}
          onclick={() => run(s.id, () => (s.installed ? api.uninstall(s.id) : api.install(s.id)))}
        >
          {s.installed ? 'Remove' : 'Install'}
        </Button>
      </div>
    {/each}
    {#each orphans as s (s.id)}
      <div class="item">
        <span class="name">{s.name}<span class="t-caption t-3">Installed</span></span>
        <Button size="sm" variant="ghost" disabled={!!busy} onclick={() => run(s.id, () => api.uninstall(s.id))}>
          Remove
        </Button>
      </div>
    {/each}
  {/if}
</main>

<style>
  main {
    max-width: 720px;
  }
  form {
    display: flex;
    align-items: flex-end;
    gap: var(--space-3);
    margin: var(--space-5) 0;
  }
  form :global(> :first-child) {
    flex: 1;
  }
  .head {
    display: flex;
    justify-content: space-between;
    align-items: center;
    margin: var(--space-7) 0 var(--space-3);
  }
  .item {
    display: flex;
    align-items: center;
    gap: var(--space-3);
    margin-bottom: var(--space-2);
    padding: var(--space-3) var(--space-4);
    border-radius: var(--radius-md);
    background: var(--color-card);
  }
  .name {
    flex: 1;
    display: flex;
    flex-direction: column;
    min-width: 0;
    font-weight: 600;
  }
  .url {
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
  }
  .error {
    margin-bottom: var(--space-3);
  }
</style>
