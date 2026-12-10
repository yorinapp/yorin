<script lang="ts">
  import { covers } from './covers.svelte';
  import { goto } from '$app/navigation';
  import Page from '$lib/components/Page.svelte';
  import Shelf from '$lib/components/Shelf.svelte';
  import Button from '$lib/ds/components/Button.svelte';
  import EmptyState from '$lib/ds/components/EmptyState.svelte';
  import Poster from '$lib/ds/components/Poster.svelte';
  import ProgressBar from '$lib/ds/components/ProgressBar.svelte';
  import { contextMenu } from '$lib/ds/components/contextmenu.svelte';
  import MangaCard from '$lib/manga/MangaCard.svelte';
  import { importEpubs, novelHref, openNovel, readChapter } from './actions';
  import type { NovelHistoryItem } from './api';
  import { ASSUMED_WORDS_PER_CHAPTER, chapterLabel, duration, wordsToMinutes } from './format';
  import { rowEntry } from './pageState';
  import { novelStore } from './store.svelte';

  /**
   * Home for Novels: Continue reading (cover, chapter, percent and time left), New chapters, Recently added.
   * TODO: Discover rows (AniList light novels, Open Library trending) when the Discover page gets a Novels row source.
   */
  const hour = new Date().getHours();
  const greeting =
    hour < 5 ? 'Late night' : hour < 12 ? 'Good morning' : hour < 18 ? 'Good afternoon' : 'Good evening';

  /** One entry per novel: the history is per chapter. */
  const continuing = $derived(
    novelStore.history
      .filter((h, i) => novelStore.history.findIndex((x) => x.novelId === h.novelId) === i)
      .slice(0, 12),
  );
  const fresh = $derived([...novelStore.withNew].sort((a, b) => b.latestFetch - a.latestFetch).slice(0, 18));
  const recent = $derived([...novelStore.entries].sort((a, b) => b.dateAdded - a.dateAdded).slice(0, 18));

  function left(h: NovelHistoryItem): string {
    if (h.chapterRead) return 'Next chapter is ready';
    const pct = Math.round(h.chapterProgress * 100);
    const min = wordsToMinutes(ASSUMED_WORDS_PER_CHAPTER * (1 - h.chapterProgress));
    return `${pct}% · ${duration(min)} left`;
  }
  void covers.load();
</script>

<Page title="Home" eyebrow="{greeting} · Novels">
  {#snippet actions()}
    <Button variant="secondary" icon="upload" onclick={() => void importEpubs()}>Import a book</Button>
    <Button variant="mode" icon="puzzle" onclick={() => goto('/sources?kind=novels')}>Sources</Button>
  {/snippet}

  {#if novelStore.loaded && !novelStore.entries.length && !continuing.length}
    <EmptyState
      icon="novels"
      title="No novels yet"
      message="Add a plugin repo, a book server, or import an EPUB or PDF."
    >
      {#snippet actions()}
        <Button variant="mode" icon="puzzle" onclick={() => goto('/sources?kind=novels&add=1')}>
          Add a plugin repo
        </Button>
        <Button variant="secondary" icon="upload" onclick={() => void importEpubs()}>Import a book</Button>
      {/snippet}
    </EmptyState>
  {/if}

  {#if continuing.length}
    <Shelf title="Continue reading" href="/history" linkLabel="History" gap={14}>
      {#each continuing as h (h.novelId)}
        <div
          class="cont"
          use:contextMenu={[
            { label: 'Continue reading', icon: 'novels', run: () => readChapter(h.chapterId) },
            { label: 'Open title page', icon: 'info', run: () => openNovel(h.novelId) },
          ]}
        >
          <button type="button" class="card" data-grid-item onclick={() => readChapter(h.chapterId)}>
            <span class="art"><Poster src={h.coverUrl} title={h.title} kind="novels" /></span>
            <span class="body">
              <span class="t clamp-2">{h.title}</span>
              <span class="ch">
                {chapterLabel({ number: h.chapterNumber, name: h.chapterName }, rowEntry(h))}
              </span>
              <span class="bar">
                <ProgressBar value={h.chapterRead ? 1 : h.chapterProgress} height={3} />
              </span>
              <span class="left tabular">{left(h)}</span>
            </span>
          </button>
          <a class="info" href={novelHref(h.novelId)} aria-label="Open {h.title}">Title page</a>
        </div>
      {/each}
    </Shelf>
  {/if}

  {#if fresh.length}
    <Shelf title="New chapters" href="/updates" linkLabel="All updates">
      {#each fresh as e (e.id)}
        <div class="poster">
          <MangaCard
            id={e.id}
            kind="novels"
            title={e.title}
            thumbnailUrl={covers.cover(e.id, e.sourceId, e.coverUrl)}
            onvisible={() => covers.visible(e.id, e.sourceId)}
            href={novelHref(e.id)}
            unread={e.newChapters}
            subtitle={`${e.newChapters} new ${e.newChapters === 1 ? 'chapter' : 'chapters'}`}
          />
        </div>
      {/each}
    </Shelf>
  {/if}

  {#if recent.length}
    <Shelf title="Recently added" href="/library" linkLabel="Library">
      {#each recent as e (e.id)}
        <div class="poster">
          <MangaCard
            id={e.id}
            title={e.title}
            kind="novels"
            thumbnailUrl={covers.cover(e.id, e.sourceId, e.coverUrl)}
            onvisible={() => covers.visible(e.id, e.sourceId)}
            href={novelHref(e.id)}
          />
        </div>
      {/each}
    </Shelf>
  {/if}
</Page>

<style>
  .poster {
    flex: none;
    width: 150px;
  }
  .cont {
    position: relative;
    flex: none;
    width: 320px;
  }
  .card {
    display: flex;
    gap: 14px;
    width: 100%;
    padding: 12px;
    border: none;
    border-radius: var(--radius-lg);
    background: var(--color-card);
    box-shadow: 0 0 0 0.5px var(--color-hairline);
    text-align: left;
    color: var(--color-text);
    transition:
      transform var(--dur-lift) var(--ease-lift),
      box-shadow var(--dur-slow) var(--ease-out);
  }
  .card:hover,
  .card:focus-visible {
    transform: var(--lift);
    box-shadow:
      0 0 0 0.5px var(--color-hairline),
      0 12px 28px -14px var(--mode-accent);
  }
  .art {
    flex: none;
    width: 68px;
    border-radius: var(--radius-sm);
    overflow: hidden;
  }
  .body {
    display: flex;
    flex-direction: column;
    gap: 4px;
    min-width: 0;
    flex: 1;
  }
  .t {
    font-weight: 650;
    font-size: 15px;
  }
  .ch {
    font-size: 13px;
    color: var(--color-text-2);
  }
  .bar {
    margin-top: auto;
    padding-top: 6px;
  }
  .left {
    font-size: 12px;
    color: var(--color-text-2);
  }
  .info {
    position: absolute;
    top: 8px;
    right: 10px;
    font-size: 11px;
    font-weight: 600;
    color: var(--color-text-2);
    opacity: 0;
    transition: opacity var(--dur-base);
  }
  .cont:hover .info,
  .info:focus-visible {
    opacity: 1;
  }
</style>
