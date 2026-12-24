<script lang="ts">
  import Button from '$lib/ds/components/Button.svelte';
  import EmptyState from '$lib/ds/components/EmptyState.svelte';
  import ProgressBar from '$lib/ds/components/ProgressBar.svelte';
  import Page from '$lib/components/Page.svelte';
  import MangaCard from '$lib/manga/MangaCard.svelte';
  import { titleHref } from '$lib/nav';
  import { libraryTitle } from '$lib/tracking/titles';
  import UpdateErrorsBanner from '$lib/updateErrors/UpdateErrorsBanner.svelte';
  import { updateErrorsApi } from '$lib/updateErrors';
  import { mediaLibrary } from './library.svelte';
  import type { MediaLibraryEntry } from './types';
  import type { MediaMode } from './api';

  /**
   * Updates for Anime and Movies & TV: the library's titles with new episodes, most recently watched first, and a
   * "Check for new episodes" that refreshes the airing ones (manga keeps its own Updates with chapters by day).
   */
  let { mode }: { mode: MediaMode } = $props();

  const fresh = $derived(
    mediaLibrary
      .entries(mode)
      .filter((e) => e.newEpisodes > 0)
      .sort((a, b) => b.lastSeenAt - a.lastSeenAt || b.newEpisodes - a.newEpisodes),
  );
  const airing = $derived(mediaLibrary.entries(mode).filter((e) => e.status === 1 && e.kind !== 'movie'));

  let checking = $state<{ done: number; total: number; current: string } | null>(null);

  async function check() {
    if (checking) return;
    const list = airing;
    checking = { done: 0, total: list.length, current: '' };
    // The failures are kept for "Update errors" (the banner below), until the next check starts.
    await updateErrorsApi.begin(mode).catch(() => {});
    for (const e of list) {
      checking = { ...checking, current: e.title };
      try {
        await updateErrorsApi.updateMedia(mode, e.id);
      } catch {
        // noted by the core
      }
      checking = { ...checking, done: checking.done + 1 };
    }
    await updateErrorsApi.finish(mode).catch(() => {});
    await mediaLibrary.load();
    checking = null;
  }

  const href = (e: MediaLibraryEntry) => titleHref(e.kind, String(e.id));
  const label = $derived(mode === 'anime' ? 'Anime' : 'Movies & TV');
</script>

<Page title="Updates" eyebrow={label} subtitle="New episodes from your library">
  {#snippet actions()}
    <Button variant="primary" onclick={() => void check()} disabled={!!checking || airing.length === 0}>
      {checking ? 'Checking…' : 'Check for new episodes'}
    </Button>
  {/snippet}

  {#if checking}
    <div class="progress" role="status">
      <span class="t-2">{checking.current || 'Starting…'}</span>
      <ProgressBar value={checking.total ? checking.done / checking.total : 0} />
      <span class="t-3 tabular">{checking.done} of {checking.total}</span>
    </div>
  {/if}
  {#if !checking}<UpdateErrorsBanner scope={mode} />{/if}

  {#if fresh.length}
    <div class="grid">
      {#each fresh as e (e.id)}
        <MangaCard
          id={e.id}
          title={libraryTitle(e.title, e.kind)}
          thumbnailUrl={e.thumbnailUrl}
          href={href(e)}
          unread={e.newEpisodes}
          subtitle={`${e.newEpisodes} new · ${e.seenEpisodes} of ${e.totalEpisodes} watched`}
          progress={e.totalEpisodes ? e.seenEpisodes / e.totalEpisodes : 0}
        />
      {/each}
    </div>
  {:else if !checking}
    <EmptyState
      icon="updates"
      title="No new episodes"
      message={airing.length
        ? `${airing.length} airing ${airing.length === 1 ? 'title is' : 'titles are'} in your library. Check for new episodes, or Yorin will look on its own.`
        : 'New episodes of the shows in your library show up here.'}
    />
  {/if}
</Page>

<style>
  .progress {
    display: grid;
    grid-template-columns: minmax(0, 1fr) minmax(120px, 2fr) auto;
    gap: 12px;
    align-items: center;
    margin-bottom: 20px;
  }
  .grid {
    display: grid;
    grid-template-columns: repeat(auto-fill, minmax(150px, 1fr));
    gap: 22px 16px;
  }
</style>
