<script lang="ts">
  import { goto } from '$app/navigation';
  import { page } from '$app/state';
  import { untrack } from 'svelte';
  import { api, errorText } from '$lib/api';
  import Page from '$lib/components/Page.svelte';
  import Button from '$lib/ds/components/Button.svelte';
  import { gridNav } from '$lib/ds/components/gridnav';
  import { ui } from '$lib/stores/ui.svelte';
  import { appendNew, failureNote, groupRecommended, marks, recommendedPhase } from '$lib/suggestions/logic';
  import { recommendationMenu } from '$lib/suggestions/open';
  import SuggestionCard from '$lib/suggestions/SuggestionCard.svelte';
  import type { RecommendedRow, SourceList } from '$lib/suggestions/types';
  import { menuState, type MenuItem } from '$lib/ds/components/contextmenu.svelte';

  /**
   * The full list of one Suggestions row (`docs/suggestions.md`), opened by its See all or the title menu: two separate
   * pages. **Suggestions** (`row=source`) is From <source> as a grid that asks for further pages while scrolled;
   * **Recommendations** is grouped, "Best matches" (found by more than one site) first, then one group per provider.
   */
  const q = $derived(page.url.searchParams);
  const kind = $derived<'manga' | 'anime'>(q.get('kind') === 'anime' ? 'anime' : 'manga');
  const title = $derived(q.get('title') ?? '');
  const mangaId = $derived(q.get('manga') ? Number(q.get('manga')) : null);
  const alts = $derived(q.getAll('alt'));
  const source = $derived.by(() => {
    const [id, ...name] = (q.get('source') ?? '').split('|');
    return id ? { id, name: name.join('|') } : null;
  });

  const row = $derived<'source' | 'recommended'>(q.get('row') === 'source' ? 'source' : 'recommended');

  let src = $state<SourceList | null>(null);
  let srcFailed = $state(false);
  let loadingMore = $state(false);
  let moreFailed = $state(false);
  let rec = $state<RecommendedRow | null>(null);
  let recFailed = $state(false);

  async function loadSource(force = false) {
    srcFailed = false;
    moreFailed = false;
    src = null;
    try {
      src = await api.suggestionsSourceFull(mangaId!, false, force);
    } catch (e) {
      console.warn('suggestions (source):', errorText(e));
      srcFailed = true;
    }
  }
  async function loadMore() {
    if (!src?.more || loadingMore) return;
    loadingMore = true;
    moreFailed = false;
    try {
      const next = await api.suggestionsSourceFull(mangaId!, true);
      src = { ...next, items: appendNew(src.items, next.items) };
    } catch (e) {
      console.warn('suggestions (more):', errorText(e));
      moreFailed = true;
    }
    loadingMore = false;
  }
  async function loadRec(force = false) {
    recFailed = false;
    try {
      rec = await api.suggestionsRecommended(kind, mangaId, title, alts, force);
    } catch (e) {
      console.warn('suggestions (recommended):', errorText(e));
      recFailed = true;
    }
  }
  $effect(() => {
    if (row === 'source') {
      if (mangaId !== null) untrack(() => void loadSource());
    } else untrack(() => void loadRec());
  });

  /** Mounted under the grid while there is more: scrolling it into view asks for the next page. */
  function nextPage(node: HTMLElement) {
    const io = new IntersectionObserver(
      (entries) => {
        if (entries.some((e) => e.isIntersecting)) {
          io.disconnect();
          void loadMore();
        }
      },
      { rootMargin: '400px' },
    );
    io.observe(node);
    return { destroy: () => io.disconnect() };
  }

  const sourceName = $derived(src?.sourceName ?? source?.name ?? 'the source');
  const groups = $derived(rec ? groupRecommended(rec.items) : null);
  const ctx = $derived({ kind, source });

  function openMenu(ev: MouseEvent, items: MenuItem[]) {
    const at = (ev.currentTarget as HTMLElement).getBoundingClientRect();
    menuState.show(items, at.left, at.bottom + 4);
  }
  function addToLibrary(id: number) {
    void api
      .setFavorite(id, true, [])
      .then(() => {
        if (src) src.items = src.items.map((i) => (i.id === id ? { ...i, inLibrary: true } : i));
        ui.toast({ title: 'Added to your library', tone: 'success' });
      })
      .catch((e) => ui.toast({ title: errorText(e), tone: 'danger' }));
  }
</script>

<Page title={row === 'source' ? 'Suggestions' : 'Recommendations'} eyebrow={title} width="wide">
  {#if row === 'recommended'}
    {#if recFailed || (rec && recommendedPhase(rec.items, rec.failed) === 'failed')}
      <p class="msg">
        {rec && rec.failed.length ? failureNote(rec.failed) : "Recommendations didn't answer"} ·
        <Button size="sm" variant="ghost" onclick={() => void loadRec(true)}>Retry</Button>
      </p>
    {:else if rec && groups}
      {#if rec.items.length === 0}
        <p class="msg">No recommendations yet</p>
      {/if}
      {#if groups.best.length}
        <section>
          <div class="head">
            <h2>Best matches</h2>
            <span>Found by more than one site</span>
          </div>
          <div class="grid" use:gridNav>
            {#each groups.best as item, i (item.title + i)}
              <SuggestionCard
                width={128}
                title={item.title}
                cover={item.cover}
                {kind}
                marks={marks(item.providers)}
                inLibrary={item.inLibrary}
                onclick={(ev) => openMenu(ev, recommendationMenu(item, ctx))}
                menu={() => recommendationMenu(item, ctx)}
              />
            {/each}
          </div>
        </section>
      {/if}
      {#each groups.byProvider as g (g.provider)}
        <section>
          <div class="head">
            <h2>{g.name}</h2>
            <span>{g.provider === 'mangaupdates' ? 'By agreement' : 'By rating'}</span>
          </div>
          <div class="grid" use:gridNav>
            {#each g.items as item, i (item.title + i)}
              <SuggestionCard
                width={128}
                title={item.title}
                cover={item.cover}
                {kind}
                marks={marks(item.providers)}
                inLibrary={item.inLibrary}
                onclick={(ev) => openMenu(ev, recommendationMenu(item, ctx))}
                menu={() => recommendationMenu(item, ctx)}
              />
            {/each}
          </div>
        </section>
      {/each}
      {#if rec.failed.length && rec.items.length}
        <p class="msg">
          {failureNote(rec.failed)} · <Button size="sm" variant="ghost" onclick={() => void loadRec(true)}>
            Retry
          </Button>
        </p>
      {/if}
    {:else}
      <p class="msg">Asking AniList, MangaUpdates, MyAnimeList…</p>
    {/if}
  {:else if srcFailed}
    <p class="msg">
      {sourceName} didn't answer · <Button size="sm" variant="ghost" onclick={() => void loadSource(true)}>
        Retry
      </Button>
    </p>
  {:else if src}
    {#if src.items.length === 0 && !src.more}
      <p class="msg">Nothing similar on {sourceName}</p>
    {:else}
      <section>
        <div class="head">
          <h2>From {sourceName}</h2>
          <span>Similar titles on this source</span>
        </div>
        <div class="grid" use:gridNav>
          {#each src.items as item (item.id)}
            <SuggestionCard
              width={128}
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
        </div>
      </section>
      {#if moreFailed}
        <p class="msg">
          {sourceName} didn't answer · <Button size="sm" variant="ghost" onclick={() => void loadMore()}>
            Retry
          </Button>
        </p>
      {:else if loadingMore}
        <p class="msg">Searching {sourceName}…</p>
      {:else if src.more}
        <div class="sentinel" use:nextPage></div>
      {/if}
    {/if}
  {:else}
    <p class="msg">Searching {sourceName}…</p>
  {/if}
</Page>

<style>
  section {
    margin-top: 22px;
  }
  .head {
    display: flex;
    align-items: baseline;
    gap: 10px;
    margin: 0 0 10px;
  }
  .head h2 {
    margin: 0;
    font-size: 15px;
    font-weight: 600;
  }
  .head span {
    font-size: 12px;
    color: var(--color-text-2);
  }
  .grid {
    display: grid;
    grid-template-columns: repeat(auto-fill, 128px);
    gap: 16px;
  }
  .sentinel {
    height: 1px;
  }
  .msg {
    margin: 22px 0 0;
    font-size: 14px;
    color: var(--color-text-2);
    display: flex;
    align-items: center;
    gap: 8px;
  }
</style>
