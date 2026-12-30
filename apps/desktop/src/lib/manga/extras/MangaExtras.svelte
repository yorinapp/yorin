<script lang="ts">
  import type { Chapter, MangaDetails } from '$lib/api/types';
  import Button from '$lib/ds/components/Button.svelte';
  import Icon from '$lib/ds/components/Icon.svelte';
  import { menuState, type MenuItem } from '$lib/ds/components/contextmenu.svelte';
  import { ui } from '$lib/stores/ui.svelte';
  import Suggestions from '$lib/suggestions/Suggestions.svelte';
  import { SCORES, seriesKey } from '../personal';
  import { personal } from '../personal.svelte';
  import { inferRhythm, isFinished, rhythmSummary } from '../rhythm';
  import ListNameSheet from './ListNameSheet.svelte';
  import NoteSheet from './NoteSheet.svelte';

  /**
   * What sits under a manga page's header (iOS `ReleaseRhythmRow`, `PersonalDetailsRows`, `SuggestionsSection`): how
   * often it gets chapters, your score and note, the binge queue and top lists, and the Suggestions rows.
   */
  let { manga, chapters }: { manga: MangaDetails; chapters: Chapter[] } = $props();

  const key = $derived(seriesKey(manga));
  const rating = $derived(personal.rating(key));
  const queued = $derived(personal.isQueued(key));

  // Release rhythm: finished series and ones with too few chapters show nothing.
  const rhythm = $derived.by(() => {
    if (isFinished(manga.status)) return null;
    const dates = chapters.map((c) => (c.dateUpload > 0 ? c.dateUpload : c.dateFetch)).filter((d) => d > 0);
    return rhythmSummary(inferRhythm(dates, Date.now()));
  });

  function scoreMenu(ev: MouseEvent) {
    const at = (ev.currentTarget as HTMLElement).getBoundingClientRect();
    menuState.show(
      [
        ...[...SCORES].reverse().map((n): MenuItem => ({
          label: `${n}${n === rating.score ? '  ✓' : ''}`,
          icon: n === rating.score ? 'check' : 'star',
          run: () => personal.setRating(key, { ...rating, score: n }),
        })),
        { separator: true },
        {
          label: 'No score',
          icon: 'circle-x',
          disabled: rating.score === null,
          run: () => personal.setRating(key, { ...rating, score: null }),
        },
      ],
      at.left,
      at.bottom + 4,
    );
  }

  let noteOpen = $state(false);
  let naming = $state(false);
  function listsMenu(ev: MouseEvent) {
    const at = (ev.currentTarget as HTMLElement).getBoundingClientRect();
    menuState.show(
      [
        ...personal.lists.map((l): MenuItem => ({
          label: l.name,
          icon: l.series.includes(key) ? 'check' : 'list-ordered',
          run: () => personal.toggleInList(l.id, key),
        })),
        ...(personal.lists.length ? [{ separator: true } as MenuItem] : []),
        { label: 'New list…', icon: 'plus', run: () => (naming = true) },
      ],
      at.left,
      at.bottom + 4,
    );
  }
</script>

<div class="extras">
  {#if rhythm}
    <p class="rhythm"><Icon name="calendar" size={15} stroke={2} />{rhythm}</p>
  {/if}

  <div class="personal">
    <Button size="sm" icon="star" onclick={scoreMenu} aria-label="Your score">
      {rating.score ? `${rating.score}/10` : 'Rate'}
    </Button>
    <Button size="sm" icon="note" onclick={() => (noteOpen = true)}>
      {rating.note ? 'Edit note' : 'Add note'}
    </Button>
    <Button
      size="sm"
      icon="list-start"
      aria-pressed={queued}
      onclick={() => {
        personal.toggleQueued(key);
        ui.toast({
          title: queued ? 'Taken out of the binge queue' : 'Added to the binge queue',
          tone: 'success',
        });
      }}
    >
      {queued ? 'Queued' : 'Binge queue'}
    </Button>
    <Button size="sm" icon="list-ordered" onclick={listsMenu}>Top lists</Button>
  </div>
  {#if rating.note}
    <button
      type="button"
      class="note"
      onclick={() => (noteOpen = true)}
      aria-label="Your note: {rating.note}"
    >
      {rating.note}
    </button>
  {/if}

  <Suggestions
    kind="manga"
    mangaId={manga.id}
    title={manga.title}
    source={{ id: manga.sourceId, name: manga.sourceName }}
  />
</div>

<NoteSheet
  bind:open={noteOpen}
  title={manga.title}
  note={rating.note}
  onsave={(note) => personal.setRating(key, { ...rating, note })}
/>
<ListNameSheet
  bind:open={naming}
  title="New top list"
  onsave={(name) => {
    personal.createList(name, [key]);
    ui.toast({ title: `Added to ${name}`, tone: 'success' });
  }}
/>

<style>
  .extras {
    display: flex;
    flex-direction: column;
    gap: 12px;
  }
  .rhythm {
    margin: 0;
    display: flex;
    align-items: center;
    gap: 8px;
    font-size: 13px;
    color: var(--color-text-2);
  }
  .personal {
    display: flex;
    flex-wrap: wrap;
    gap: 8px;
  }
  .note {
    border: none;
    background: var(--color-fill);
    border-radius: var(--radius-md);
    padding: 10px 14px;
    text-align: left;
    font-size: 13px;
    color: var(--color-text-2);
    max-width: 640px;
    white-space: pre-wrap;
    display: -webkit-box;
    -webkit-line-clamp: 4;
    line-clamp: 4;
    -webkit-box-orient: vertical;
    overflow: hidden;
  }
</style>
