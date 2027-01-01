<script lang="ts">
  import { goto } from '$app/navigation';
  import { api, errorText } from '$lib/api';
  import Icon from '$lib/ds/components/Icon.svelte';
  import { menuState, type MenuItem } from '$lib/ds/components/contextmenu.svelte';
  import { settings } from '$lib/settings/settings.svelte';
  import { ui } from '$lib/stores/ui.svelte';
  import { failureNote, marks, recommendedCaption, recommendedPhase, ROW_CAP, seeAllHref } from './logic';
  import { recommendationMenu } from './open';
  import { visibleRows } from './prefs';
  import SuggestionCard from './SuggestionCard.svelte';
  import SuggestionRow from './SuggestionRow.svelte';
  import type { RecommendedRow, SourceRow } from './types';

  /**
   * The title page's Suggestions section (`docs/suggestions.md`, iOS `SuggestionsSection`): **From <source>** and
   * **Recommended**, collapsible, one fold state for every series. Nothing is asked until the section is expanded and
   * scrolled into view; each row loads, fails and retries on its own.
   */
  let {
    kind = 'manga',
    mangaId = null,
    title,
    altTitles = [],
    source = null,
  }: {
    kind?: 'manga' | 'anime';
    /** The library id of a manga: it carries the tracker ids and the source. Anime pass `null`. */
    mangaId?: number | null;
    title: string;
    altTitles?: string[];
    /** The series' own source (id and name), when it has one. */
    source?: { id: string; name: string } | null;
  } = $props();

  const prefs = $derived(settings.value.suggestions);
  const seriesKey = $derived(`${kind}:${mangaId ?? title}`);

  let host = $state<HTMLElement | null>(null);
  let seen = $state(false);
  $effect(() => {
    if (!host || seen) return;
    if (typeof IntersectionObserver === 'undefined') {
      seen = true;
      return;
    }
    const io = new IntersectionObserver(
      (entries) => {
        if (entries.some((e) => e.isIntersecting)) {
          seen = true;
          io.disconnect();
        }
      },
      { rootMargin: '120px' },
    );
    io.observe(host);
    return () => io.disconnect();
  });

  // The source row stays out for titles whose source can't search (Local), once the core says so.
  let sourceSupported = $state(true);
  const rows = $derived(visibleRows(prefs, kind === 'manga' && mangaId !== null && sourceSupported));

  type Phase = 'idle' | 'loading' | 'ready' | 'empty' | 'failed';
  let srcPhase = $state<Phase>('idle');
  let srcRow = $state<SourceRow | null>(null);
  let srcFor = '';
  let recPhase = $state<Phase>('idle');
  let recRow = $state<RecommendedRow>({ items: [], failed: [] });
  let recFor = '';

  async function loadSource(force = false) {
    const key = seriesKey;
    srcFor = key;
    srcPhase = 'loading';
    try {
      const r = await api.suggestionsSource(mangaId!, force);
      if (srcFor !== key) return;
      srcRow = r;
      sourceSupported = r.supported;
      srcPhase = r.items.length ? 'ready' : 'empty';
    } catch (e) {
      if (srcFor !== key) return;
      console.warn('suggestions (source):', errorText(e));
      srcPhase = 'failed';
    }
  }

  async function loadRecommended(force = false) {
    const key = seriesKey;
    recFor = key;
    recPhase = 'loading';
    try {
      const r = await api.suggestionsRecommended(kind, mangaId, title, altTitles, force);
      if (recFor !== key) return;
      recRow = r;
      recPhase = recommendedPhase(r.items, r.failed);
    } catch (e) {
      if (recFor !== key) return;
      console.warn('suggestions (recommended):', errorText(e));
      recRow = { items: [], failed: [] };
      recPhase = 'failed';
    }
  }

  // A different series starts over; a row loads once it is wanted, expanded and visible.
  $effect(() => {
    void seriesKey;
    srcPhase = 'idle';
    recPhase = 'idle';
    srcRow = null;
    sourceSupported = true;
    srcFor = '';
    recFor = '';
  });
  $effect(() => {
    if (prefs.collapsed || !seen) return;
    if (rows.source && srcFor !== seriesKey) void loadSource();
    if (rows.recommended && recFor !== seriesKey) void loadRecommended();
  });

  function toggle() {
    settings.set('suggestions', { ...prefs, collapsed: !prefs.collapsed });
  }

  const sourceLabel = $derived(srcRow?.sourceName ?? source?.name ?? 'this source');
  const ctx = $derived({ kind, source });

  function addToLibrary(id: number) {
    void api
      .setFavorite(id, true, [])
      .then(() => {
        if (srcRow) srcRow.items = srcRow.items.map((i) => (i.id === id ? { ...i, inLibrary: true } : i));
        ui.toast({ title: 'Added to your library', tone: 'success' });
      })
      .catch((e) => ui.toast({ title: errorText(e), tone: 'danger' }));
  }

  function seeAll(row: 'source' | 'recommended') {
    void goto(seeAllHref({ row, kind, title, mangaId, source, altTitles }));
  }

  function openMenu(ev: MouseEvent, items: MenuItem[]) {
    const at = (ev.currentTarget as HTMLElement).getBoundingClientRect();
    menuState.show(items, at.left, at.bottom + 4);
  }
</script>

{#if rows.source || rows.recommended}
  <section class="sugg" aria-label="Suggestions" bind:this={host}>
    <button type="button" class="head" aria-expanded={!prefs.collapsed} onclick={toggle}>
      <h2 class="t-title3">Suggestions</h2>
      <span class="chev" class:open={!prefs.collapsed}><Icon name="forward" size={15} stroke={2.4} /></span>
    </button>
    {#if !prefs.collapsed}
      <div class="cols" class:single={!(rows.source && rows.recommended)}>
        {#if rows.source}
          <SuggestionRow
            title="From {sourceLabel}"
            caption={srcPhase === 'idle' || srcPhase === 'loading'
              ? 'Searching this source…'
              : srcPhase === 'ready'
                ? 'Similar titles on this source'
                : ''}
            phase={srcPhase === 'idle' ? 'loading' : srcPhase}
            emptyText="Nothing similar on {sourceLabel}"
            failedText="{sourceLabel} didn't answer"
            onretry={() => void loadSource(true)}
            onseeall={() => seeAll('source')}
          >
            {#each srcRow?.items ?? [] as item (item.id)}
              <SuggestionCard
                title={item.title}
                cover={item.cover}
                {kind}
                inLibrary={item.inLibrary}
                onclick={() => void goto(`/manga/${item.id}`)}
                menu={() => [
                  { label: 'Open', icon: 'external', run: () => void goto(`/manga/${item.id}`) },
                  {
                    label: item.inLibrary ? 'In your library' : 'Add to library',
                    icon: item.inLibrary ? 'check' : 'plus',
                    disabled: item.inLibrary,
                    run: () => addToLibrary(item.id),
                  },
                ]}
              />
            {/each}
          </SuggestionRow>
        {/if}
        {#if rows.recommended}
          <SuggestionRow
            title="Recommended"
            caption={recommendedCaption(
              recPhase === 'idle' || recPhase === 'loading' ? 'loading' : recPhase,
              recRow.items,
              recRow.failed,
            )}
            phase={recPhase === 'idle' ? 'loading' : recPhase}
            emptyText="No recommendations yet"
            failedText={failureNote(recRow.failed) || "Recommendations didn't answer"}
            note={recPhase === 'ready' ? failureNote(recRow.failed) : ''}
            onretry={() => void loadRecommended(true)}
            onseeall={() => seeAll('recommended')}
          >
            {#each recRow.items.slice(0, ROW_CAP) as item, i (item.title + i)}
              <SuggestionCard
                title={item.title}
                cover={item.cover}
                {kind}
                marks={marks(item.providers)}
                inLibrary={item.inLibrary}
                onclick={(ev) => openMenu(ev, recommendationMenu(item, ctx))}
                menu={() => recommendationMenu(item, ctx)}
              />
            {/each}
          </SuggestionRow>
        {/if}
      </div>
    {/if}
  </section>
{/if}

<style>
  .sugg {
    display: flex;
    flex-direction: column;
    gap: 12px;
    min-width: 0;
  }
  .head {
    display: flex;
    align-items: center;
    gap: 8px;
    border: none;
    background: none;
    padding: 2px 4px;
    margin: -2px -4px;
    border-radius: var(--radius-sm);
    color: inherit;
    width: fit-content;
    cursor: pointer;
  }
  .head:focus-visible {
    outline: 2px solid var(--color-focus);
    outline-offset: 2px;
  }
  .head h2 {
    margin: 0;
  }
  .chev {
    display: grid;
    color: var(--color-text-2);
    transition: transform var(--dur-fast);
  }
  .chev.open {
    transform: rotate(90deg);
  }
  .cols {
    display: grid;
    grid-template-columns: minmax(0, 1fr) minmax(0, 1fr);
    gap: 36px;
  }
  .cols.single {
    grid-template-columns: minmax(0, 1fr);
  }
  @media (max-width: 1100px) {
    .cols {
      grid-template-columns: minmax(0, 1fr);
      gap: 20px;
    }
  }
</style>
