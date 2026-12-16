<script lang="ts">
  import { goto } from '$app/navigation';
  import { errorText } from '$lib/api';
  import Button from '$lib/ds/components/Button.svelte';
  import { mediaApi } from '$lib/media';
  import { ui } from '$lib/stores/ui.svelte';
  import { yorinServerApi } from './index';
  import { resolveServerRepo } from './repoLink';
  import type { RepoSummary } from './types';

  /**
   * Settings › Yorin server › Repositories: "N repositories, M extensions" and a link to Sources, where the repositories
   * live with all the others, plus Add repository (a pasted link, classified as the Add dialog does).
   */
  let { running }: { running: boolean } = $props();

  let summary = $state<RepoSummary | null>(null);
  let adding = $state(false);
  let link = $state('');
  let error = $state<string | null>(null);
  let busy = $state(false);

  $effect(() => {
    if (running)
      void yorinServerApi.repoSummary().then(
        (s) => (summary = s),
        () => (summary = null),
      );
  });

  const plural = (n: number, word: string) => `${n} ${word}${n === 1 ? '' : 's'}`;

  async function add() {
    if (!link.trim() || busy) return;
    busy = true;
    error = null;
    try {
      const found = await resolveServerRepo(link, (u) => mediaApi.linkText(u).catch(() => null));
      if (!found) {
        error = "This isn't a Mihon, Aniyomi or CloudStream repository the Yorin server can run.";
        return;
      }
      const r = await yorinServerApi.addRepo(found.family, found.url);
      ui.toast({ title: `Added ${r.name}`, tone: 'success' });
      await goto(`/yorin-server/repo?family=${found.family}&url=${encodeURIComponent(r.url)}`);
      link = '';
      adding = false;
    } catch (e) {
      error = errorText(e);
    } finally {
      busy = false;
    }
  }
</script>

<section class="card">
  <div class="cap">REPOSITORIES</div>
  <div class="line">
    <div class="what">
      {#if !running}
        Paused: turn the server on to use its repositories.
      {:else if summary}
        {summary.repositories === 1 ? '1 repository' : `${summary.repositories} repositories`}, {plural(
          summary.extensions,
          'extension',
        )}
      {:else}
        …
      {/if}
    </div>
    <Button size="sm" onclick={() => void goto('/sources')}>Open in Sources</Button>
    <Button size="sm" variant="primary" disabled={!running} onclick={() => (adding = !adding)}>
      Add repository
    </Button>
  </div>
  {#if adding}
    <form
      class="add"
      onsubmit={(e) => {
        e.preventDefault();
        void add();
      }}
    >
      <!-- svelte-ignore a11y_autofocus -->
      <input
        autofocus
        bind:value={link}
        placeholder="Paste a repository link"
        aria-label="Repository link"
        aria-invalid={!!error}
      />
      <Button size="sm" variant="primary" type="submit" loading={busy} disabled={!link.trim()}>Add</Button>
      <Button size="sm" variant="ghost" onclick={() => ((adding = false), (error = null))}>Cancel</Button>
    </form>
    {#if error}<p class="err" role="alert">{error}</p>{/if}
  {/if}
</section>

<style>
  .card {
    background: var(--color-card);
    border-radius: var(--radius-lg);
    box-shadow: inset 0 0 0 1px var(--color-hairline);
    padding: 20px;
  }
  .cap {
    margin-bottom: 8px;
    font-size: 11px;
    font-weight: 700;
    letter-spacing: 0.08em;
    color: var(--color-text-2);
  }
  .line {
    display: flex;
    align-items: center;
    gap: 10px;
  }
  .what {
    flex: 1;
    font-size: 14px;
  }
  .add {
    display: flex;
    gap: 8px;
    margin-top: 12px;
  }
  .add input {
    flex: 1;
    min-width: 0;
  }
  .err {
    margin: 8px 0 0;
    font-size: 13px;
    color: var(--color-danger);
  }
</style>
