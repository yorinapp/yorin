<script lang="ts">
  import { goto } from '$app/navigation';
  import { page } from '$app/state';
  import { errorText } from '$lib/api';
  import Page from '$lib/components/Page.svelte';
  import Button from '$lib/ds/components/Button.svelte';
  import EmptyState from '$lib/ds/components/EmptyState.svelte';
  import IconButton from '$lib/ds/components/IconButton.svelte';
  import SearchField from '$lib/ds/components/SearchField.svelte';
  import Skeleton from '$lib/ds/components/Skeleton.svelte';
  import ConfirmSheet from '$lib/manga/ConfirmSheet.svelte';
  import { langName } from '$lib/manga/format';
  import SourceIcon from '$lib/manga/SourceIcon.svelte';
  import { ui } from '$lib/stores/ui.svelte';
  import { yorinServerApi } from '$lib/yorinserver';
  import { repoSections } from '$lib/yorinserver/format';
  import { yorinServer } from '$lib/yorinserver/store.svelte';
  import type { ExtensionAction, ServerExtension, ServerFamily, ServerRepo } from '$lib/yorinserver/types';
  import { isSourceFamily } from '$lib/yorinserver/types';

  /**
   * A repository the Yorin server runs (CloudStream through its Bridge, Mihon and Aniyomi through its extension
   * host): its extensions with Install, Update and Remove, laid out like the Suwayomi server's extensions. The server
   * adds a CloudStream or Aniyomi extension's add-on to Movies & TV and Anime as soon as it is installed; a Mihon
   * extension's sources appear in Browse › Manga.
   */
  const family = $derived(familyOf(page.url.searchParams.get('family')));
  const url = $derived(page.url.searchParams.get('url') ?? '');

  function familyOf(v: string | null): ServerFamily {
    return v === 'aniyomi' || v === 'mihon' || v === 'kotatsu' || v === 'shosetsu' || v === 'ireader'
      ? v
      : 'cloudstream';
  }
  const eyebrows: Record<ServerFamily, string> = {
    mihon: 'Mihon · Yorin server',
    aniyomi: 'Aniyomi · Yorin server',
    cloudstream: 'CloudStream · Yorin server',
    kotatsu: 'Kotatsu · Yorin server',
    shosetsu: 'Shosetsu · Yorin server',
    ireader: 'IReader · Yorin server',
  };
  const novelFamily = (f: ServerFamily) => f === 'shosetsu' || f === 'ireader';

  let repo = $state<ServerRepo | null>(null);
  let error = $state<string | null>(null);
  let query = $state('');
  let busy = $state<Record<string, boolean>>({});
  let refreshing = $state(false);
  let removeOpen = $state(false);

  $effect(() => yorinServer.follow());
  const running = $derived(yorinServer.view?.phase === 'running');
  const off = $derived(!!yorinServer.view && !running);

  async function load(refresh = false) {
    const f = family;
    const u = url;
    try {
      const r = await yorinServerApi.repo(f, u, refresh);
      if (f === family && u === url) {
        repo = r;
        error = null;
      }
    } catch (e) {
      error = errorText(e);
    }
  }

  $effect(() => {
    void family;
    void url;
    void running;
    repo = null;
    error = null;
    if (running || !yorinServer.view) void load();
  });

  const sections = $derived(repoSections(repo?.extensions ?? [], query));
  const shown = $derived(sections.reduce((n, s) => n + s.list.length, 0));
  const updateCount = $derived((repo?.extensions ?? []).filter((e) => e.hasUpdate).length);

  const verbs: Record<ExtensionAction, [string, string]> = {
    install: ['Installed', 'install'],
    update: ['Updated', 'update'],
    remove: ['Removed', 'remove'],
  };

  async function act(e: ServerExtension, action: ExtensionAction) {
    busy = { ...busy, [e.id]: true };
    const [done, verb] = verbs[action];
    try {
      await yorinServerApi.extension(action, family, url, e.id);
      ui.toast({
        title: `${done} ${e.name}`,
        detail: isSourceFamily(family)
          ? action === 'remove'
            ? 'Its sources are gone from Browse.'
            : novelFamily(family)
              ? 'Its sources are in Browse › Novels.'
              : 'Its sources are in Browse › Manga.'
          : action === 'remove'
            ? 'Its add-on is gone from Movies & TV and Anime.'
            : 'Its add-on is ready.',
        tone: 'success',
      });
      await load();
    } catch (err) {
      ui.toast({ title: `Could not ${verb} ${e.name}`, detail: errorText(err), tone: 'danger' });
    } finally {
      busy = { ...busy, [e.id]: false };
    }
  }

  async function removeRepo() {
    try {
      await yorinServerApi.removeRepo(family, url);
      ui.toast({ title: `Removed ${repo?.name ?? 'the repository'}`, detail: 'Installed extensions stay.' });
      if (history.length > 1) history.back();
      else await goto('/settings/server');
    } catch (e) {
      ui.toast({ title: 'Could not remove it', detail: errorText(e), tone: 'danger' });
    }
  }

  const sub = (e: ServerExtension) =>
    [e.language ? langName(e.language) : '', `v${e.version}`, ...e.kinds.slice(0, 2)]
      .filter(Boolean)
      .join(' · ');
</script>

{#snippet extRow(e: ServerExtension)}
  <div class="row">
    <SourceIcon src={e.iconUrl} name={e.name} />
    <span class="main">
      <span class="name">
        {e.name}
        {#if e.down}<span class="tag warn">Not working</span>{/if}
        {#if e.error}<span class="tag warn" title={e.error}>Not supported</span>{/if}
      </span>
      <span class="sub">{e.error ?? sub(e)}</span>
    </span>
    {#if e.hasUpdate}
      <Button size="sm" variant="mode" loading={busy[e.id]} onclick={() => void act(e, 'update')}>
        Update
      </Button>
    {:else if !e.installed && !(isSourceFamily(family) && e.error)}
      <Button size="sm" loading={busy[e.id]} onclick={() => void act(e, 'install')}>Install</Button>
    {/if}
    {#if e.installed}
      <IconButton
        icon="trash"
        label="Remove from the server"
        disabled={busy[e.id]}
        onclick={() => void act(e, 'remove')}
      />
    {/if}
  </div>
{/snippet}

<Page
  title={repo?.name ?? 'Repository'}
  eyebrow={eyebrows[family]}
  subtitle={repo
    ? `${repo.extensions.length} extensions${updateCount ? ` · ${updateCount} to update` : ''}`
    : undefined}
>
  {#snippet actions()}
    <Button icon="back" onclick={() => (history.length > 1 ? history.back() : void goto('/settings/server'))}>
      Back
    </Button>
    {#if repo}
      <IconButton icon="trash" label="Remove repository" onclick={() => (removeOpen = true)} />
    {/if}
  {/snippet}

  {#if off}
    <EmptyState
      icon="server"
      title="Paused"
      message="The Yorin server is off, so this repository can't list or install extensions."
    >
      {#snippet actions()}
        <Button variant="mode" onclick={() => void goto('/settings/server')}>Turn on Yorin server</Button>
      {/snippet}
    </EmptyState>
  {:else if error}
    <EmptyState icon="alert" title="Couldn't load the repository" message={error}>
      {#snippet actions()}
        <Button variant="mode" onclick={() => void load()}>Try again</Button>
      {/snippet}
    </EmptyState>
  {:else if !repo}
    <div class="list">
      {#each [0, 1, 2, 3] as i (i)}<div class="row"><Skeleton width="50%" /></div>{/each}
    </div>
  {:else}
    <div class="toolbar">
      <div class="search"><SearchField bind:value={query} placeholder="Find an extension" /></div>
      <IconButton
        icon="refresh"
        label="Check the repository again"
        class={refreshing ? 'spinning' : ''}
        disabled={refreshing}
        onclick={async () => {
          refreshing = true;
          await load(true);
          refreshing = false;
        }}
      />
    </div>
    {#each sections as s (s.label)}
      <section class="sec">
        <h2 class="t-overline">{s.label}</h2>
        <div class="list">
          {#each s.list as e (e.id)}{@render extRow(e)}{/each}
        </div>
      </section>
    {/each}
    {#if !shown}
      <EmptyState
        icon="puzzle"
        title={query ? `Nothing matches “${query}”` : 'No extensions'}
        message={query
          ? 'Try a shorter name or a language.'
          : 'This repository lists no extensions the server can run.'}
      />
    {/if}
    {#if !isSourceFamily(family) && repo.extensions.some((e) => e.installed)}
      <p class="foot hint">
        Installed extensions appear in Sources under Anime or Movies &amp; TV, and in Watching from on a
        title.
      </p>
    {/if}
    <p class="foot">
      {#if isSourceFamily(family)}
        Extensions run in your Yorin server, and their sources show up in Browse › {novelFamily(family)
          ? 'Novels'
          : 'Manga'}.
      {:else}
        Extensions run in your Yorin server, and each one shows up as an add-on in {family === 'aniyomi'
          ? 'Anime'
          : 'Movies & TV and Anime'}.
      {/if}
    </p>
  {/if}
</Page>

<ConfirmSheet
  bind:open={removeOpen}
  title="Remove {repo?.name ?? 'repository'}?"
  message="The server forgets this repository. Extensions installed from it stay until you remove them."
  confirm="Remove repository"
  onconfirm={() => void removeRepo()}
/>

<style>
  .toolbar {
    display: flex;
    align-items: center;
    gap: 8px;
    max-width: 860px;
  }
  .search {
    flex: 1;
  }
  .sec {
    display: flex;
    flex-direction: column;
    gap: 8px;
    max-width: 860px;
  }
  .list {
    display: flex;
    flex-direction: column;
    max-width: 860px;
    background: var(--color-card);
    border-radius: var(--radius-lg);
    box-shadow: 0 0 0 0.5px var(--color-hairline);
    overflow: hidden;
  }
  .row {
    display: flex;
    align-items: center;
    gap: 12px;
    padding: 10px 14px;
    min-height: 52px;
    color: var(--color-text);
  }
  .row + .row {
    border-top: 0.5px solid var(--color-hairline);
  }
  .main {
    display: flex;
    flex-direction: column;
    flex: 1;
    min-width: 0;
  }
  .name {
    font-weight: 600;
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
  }
  .sub {
    font-size: 12px;
    color: var(--color-text-2);
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
  }
  .tag {
    margin-left: 4px;
    padding: 1px 6px;
    border-radius: 6px;
    background: var(--color-fill);
    color: var(--color-text-2);
    font-size: 11px;
    font-weight: 600;
  }
  .tag.warn {
    color: #ff9500;
  }
  .foot {
    font-size: 12px;
    color: var(--color-text-3);
    max-width: 860px;
  }
</style>
