<script lang="ts">
  import { covers } from './covers.svelte';
  import { goto } from '$app/navigation';
  import { page } from '$app/state';
  import { errorText } from '$lib/api';
  import Page from '$lib/components/Page.svelte';
  import Button from '$lib/ds/components/Button.svelte';
  import Chip from '$lib/ds/components/Chip.svelte';
  import EmptyState from '$lib/ds/components/EmptyState.svelte';
  import IconButton from '$lib/ds/components/IconButton.svelte';
  import SearchField from '$lib/ds/components/SearchField.svelte';
  import Skeleton from '$lib/ds/components/Skeleton.svelte';
  import type { MenuItem } from '$lib/ds/components/contextmenu.svelte';
  import { downloads } from '$lib/downloads/store.svelte';
  import { keys } from '$lib/keys/scopes.svelte';
  import CategoryView from '$lib/library/CategoryView.svelte';
  import { pinTargets } from '$lib/library/pinKey';
  import { pinLabel, pinnedFirst, pinsSelection } from '$lib/library/pins';
  import { libraryJump } from '$lib/library/jump.svelte';
  import UpdateErrorsMenu from '$lib/updateErrors/UpdateErrorsMenu.svelte';
  import MangaCard from '$lib/manga/MangaCard.svelte';
  import { checkItem, openMenu } from '$lib/manga/menu';
  import { settings } from '$lib/settings/settings.svelte';
  import { ui } from '$lib/stores/ui.svelte';
  import { importEpubs, novelHref, openNovel, readChapter } from './actions';
  import type { NovelLibraryEntry } from './api';
  import { continueBookChapter, continueChapter, libraryBadge } from './format';
  import { novelPageState } from './pageState';
  import { novelsApi } from './index';
  import {
    defaultAscending,
    filterNovels,
    loadView,
    novelChips,
    novelSorts,
    saveView,
    sortNovels,
    type NovelChip,
    type NovelSort,
  } from './library';
  import NovelCategoriesSheet from './NovelCategoriesSheet.svelte';
  import NovelCategoryPicker from './NovelCategoryPicker.svelte';
  import { novelStore } from './store.svelte';

  /**
   * The Novels library: the manga grid with a progress bar and a badge on each cover (`Ch. 48/312`, or `62%` for a
   * book), filter chips (Web novel · Light novel · Book · Downloaded · Unread), categories as in the other libraries,
   * sort, and an empty state with its two ways in.
   */
  const initial = loadView();
  let chips = $state<NovelChip[]>(initial.chips);
  let sort = $state<NovelSort>(initial.sort);
  let ascending = $state(initial.ascending);
  let category = $state(initial.category);
  let query = $state('');
  let categoriesOpen = $state(false);
  let pickOpen = $state(false);
  let pickFor = $state<NovelLibraryEntry | null>(null);

  // A sidebar category link (`?category=`, also the same one again).
  const urlCategory = $derived(page.url.searchParams.get('category'));
  $effect(() => {
    if (urlCategory) category = urlCategory;
  });
  const jumpStart = libraryJump.tick;
  $effect(() => {
    if (libraryJump.tick > jumpStart && libraryJump.key) category = libraryJump.key;
  });

  $effect(() => saveView({ chips: [...chips], sort, ascending, category }));

  const layout = $derived(settings.value.categoryLayout);
  const downloaded = $derived(
    new Set(downloads.finished.filter((d) => d.kind === 'novel').map((d) => d.ownerId)),
  );
  const searching = $derived(query.trim().length > 0);
  const view = $derived({ chips, category });
  const items = $derived(
    pinnedFirst(
      sortNovels(filterNovels(novelStore.entries, view, downloaded, query), sort, ascending),
      (e) => e.pinnedAt,
    ),
  );
  const itemsIn = (key: string) =>
    pinnedFirst(
      sortNovels(
        filterNovels(novelStore.entries, { chips, category: key }, downloaded, query),
        sort,
        ascending,
      ),
      (e) => e.pinnedAt,
    );
  const hasUncategorised = $derived(novelStore.entries.some((e) => !e.categoryIds.length));
  const tabs = $derived([
    {
      key: 'all',
      label: 'All',
      count: filterNovels(novelStore.entries, { chips, category: 'all' }, downloaded).length,
    },
    ...novelStore.categories.map((c) => ({
      key: String(c.id),
      label: c.name,
      count: filterNovels(novelStore.entries, { chips, category: String(c.id) }, downloaded).length,
    })),
    ...(novelStore.categories.length && hasUncategorised
      ? [
          {
            key: '0',
            label: 'Default',
            count: filterNovels(novelStore.entries, { chips, category: '0' }, downloaded).length,
          },
        ]
      : []),
  ]);
  // A category that no longer exists falls back to All.
  $effect(() => {
    if (novelStore.loaded && !tabs.some((t) => t.key === category)) category = 'all';
  });
  const summary = $derived(
    novelStore.entries.length
      ? `${novelStore.entries.length} ${novelStore.entries.length === 1 ? 'novel' : 'novels'}`
      : undefined,
  );

  function toggleChip(c: NovelChip) {
    chips = chips.includes(c) ? chips.filter((x) => x !== c) : [...chips, c];
  }
  function sortMenu(e: MouseEvent) {
    openMenu(e, [
      ...novelSorts.map((s) =>
        checkItem(s.label, sort === s.id, () => {
          sort = s.id;
          ascending = defaultAscending(s.id);
        }),
      ),
      { separator: true },
      checkItem(ascending ? 'Ascending' : 'Descending', false, () => (ascending = !ascending)),
    ]);
  }

  const pageState = (e: NovelLibraryEntry) =>
    novelPageState({
      url: e.url,
      fileFormat: e.fileFormat,
      hasBookFiles: false,
      chapterCount: e.total,
      fileMissing: e.fileMissing,
    });
  const continueLabel = (e: NovelLibraryEntry) =>
    pageState(e).entry === 'book'
      ? e.readCount > 0 || e.progress > 0
        ? 'Continue'
        : 'Read'
      : 'Continue reading';

  async function continueReading(e: NovelLibraryEntry) {
    try {
      const st = pageState(e);
      // A book Yorin cannot read, or whose file is gone, has nothing to continue: its page says what to do.
      if (st.primary === 'openExternal' || st.primary === 'importAgain') return openNovel(e.id);
      const list = await novelsApi.chapters(e.id);
      const c = st.entry === 'book' ? continueBookChapter(list) : continueChapter(list);
      if (c) readChapter(c.id);
      else openNovel(e.id);
    } catch (err) {
      ui.toast({ title: "Couldn't open the book", detail: errorText(err), tone: 'danger' });
    }
  }

  async function remove(e: NovelLibraryEntry) {
    try {
      await novelsApi.removeFromLibrary([e.id]);
      void novelStore.load();
      ui.toast({
        title: 'Removed from your library',
        detail: e.title,
        action: {
          label: 'Undo',
          run: () => void novelsApi.setFavorite(e.id, true, e.categoryIds).then(() => novelStore.load()),
        },
      });
    } catch (err) {
      ui.toast({ title: "Couldn't remove it", detail: errorText(err), tone: 'danger' });
    }
  }

  /** Pins the titles (all when any is not pinned yet), or unpins them when all are pinned. */
  async function pin(ids: number[]) {
    const titles = novelStore.entries.filter((e) => ids.includes(e.id));
    if (!titles.length) return;
    try {
      await novelsApi.setPinned(
        titles.map((e) => e.id),
        pinsSelection(titles, (e) => e.pinnedAt),
      );
      void novelStore.load();
    } catch (err) {
      ui.toast({ title: "Couldn't pin it", detail: errorText(err), tone: 'danger' });
    }
  }
  $effect(() =>
    keys.push('library', [
      { combo: 'Mod+P', run: () => void pin(pinTargets([])), label: 'Pin to top / Unpin' },
    ]),
  );

  const menuFor = (e: NovelLibraryEntry): MenuItem[] => [
    { label: 'Open', icon: 'info', run: () => openNovel(e.id) },
    {
      label: pinLabel(pinsSelection([e], (x) => x.pinnedAt)),
      icon: 'pin',
      shortcut: 'Mod+P',
      run: () => void pin([e.id]),
    },
    { label: continueLabel(e), icon: 'novels', run: () => void continueReading(e) },
    { separator: true },
    {
      label: 'Set categories…',
      icon: 'folder',
      run: () => {
        pickFor = e;
        pickOpen = true;
      },
    },
    { separator: true },
    { label: 'Remove from library', icon: 'trash', danger: true, run: () => void remove(e) },
  ];
  void covers.load();
</script>

<Page title="Library" eyebrow="Books" subtitle={summary}>
  {#snippet actions()}
    <div class="search">
      <SearchField bind:value={query} placeholder="Titles and authors" />
    </div>
    <IconButton icon="puzzle" label="Manage sources" onclick={() => goto('/sources?kind=novels')} />
    <IconButton icon="upload" label="Import an EPUB or PDF" onclick={() => void importEpubs()} />
    <IconButton icon="sort" label="Sort" onclick={sortMenu} />
    <UpdateErrorsMenu scope="novels" />
  {/snippet}

  {#if novelStore.loaded && novelStore.entries.length}
    <div class="filters" role="group" aria-label="Quick filters">
      {#each novelChips as c (c.id)}
        <Chip selected={chips.includes(c.id)} onclick={() => toggleChip(c.id)}>{c.label}</Chip>
      {/each}
      {#if chips.length}
        <Chip onclick={() => (chips = [])}>Clear</Chip>
      {/if}
    </div>
  {/if}

  {#if !novelStore.loaded}
    <div class="sk">
      {#each Array.from({ length: 12 }, (_, i) => i) as i (i)}
        <div class="skc"><Skeleton ratio="2 / 3" radius="var(--radius-md)" /><Skeleton width="70%" /></div>
      {/each}
    </div>
  {:else if novelStore.error && !novelStore.entries.length}
    <EmptyState icon="alert" title="The library didn't load" message={novelStore.error}>
      {#snippet actions()}<Button variant="primary" onclick={() => novelStore.load()}>
          Try again
        </Button>{/snippet}
    </EmptyState>
  {:else if !novelStore.entries.length}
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
  {:else if searching || novelStore.categories.length === 0}
    {@render grid(items)}
  {:else}
    <CategoryView categories={tabs} bind:current={category} {layout} label="Book categories">
      {#snippet trailing()}
        <IconButton icon="pencil" label="Edit categories" size="sm" onclick={() => (categoriesOpen = true)} />
      {/snippet}
      {#snippet body(key)}
        {@render grid(key === category ? items : itemsIn(key))}
      {/snippet}
    </CategoryView>
  {/if}
  {#if novelStore.loaded && novelStore.entries.length && !novelStore.categories.length && !searching}
    <p class="t-footnote t-3 cat-hint">
      <button type="button" class="link" onclick={() => (categoriesOpen = true)}>Add a category</button>
      to sort your novels into shelves.
    </p>
  {/if}
</Page>

{#snippet grid(list: NovelLibraryEntry[])}
  {#if !list.length}
    <EmptyState
      icon={searching ? 'search' : chips.length ? 'filter' : 'novels'}
      title={searching
        ? `Nothing matches “${query.trim()}”`
        : chips.length
          ? 'No novels match the filters'
          : 'Nothing here yet'}
      message={searching
        ? 'Library search looks at titles and authors.'
        : chips.length
          ? 'Loosen a filter to see more.'
          : 'Set a novel’s categories from its right-click menu.'}
    />
  {:else}
    <div class="grid" style:--cover="150px">
      {#each list as e (e.id)}
        <MangaCard
          id={e.id}
          kind="novels"
          title={e.title}
          thumbnailUrl={covers.cover(e.id, e.sourceId, e.coverUrl)}
          onvisible={() => covers.visible(e.id, e.sourceId)}
          oncoverfail={() => covers.fail(e.id, e.sourceId)}
          href={novelHref(e.id)}
          subtitle={libraryBadge(e)}
          unread={e.newChapters}
          pinned={(e.pinnedAt ?? 0) > 0}
          progress={e.progress}
          downloaded={downloaded.has(e.id)}
          playLabel={continueLabel(e)}
          onplay={() => void continueReading(e)}
          menu={() => menuFor(e)}
        />
      {/each}
    </div>
  {/if}
{/snippet}

<NovelCategoriesSheet bind:open={categoriesOpen} />
<NovelCategoryPicker
  bind:open={pickOpen}
  title="Set categories"
  initial={pickFor?.categoryIds ?? []}
  onsave={(ids) => {
    const e = pickFor;
    if (!e) return;
    void novelsApi
      .setCategories([e.id], ids)
      .then(() => novelStore.load())
      .catch((err) => ui.toast({ title: "Couldn't save", detail: errorText(err), tone: 'danger' }));
  }}
/>

<style>
  .search {
    width: 280px;
  }
  .filters {
    display: flex;
    flex-wrap: wrap;
    gap: 8px;
  }
  .grid,
  .sk {
    display: grid;
    grid-template-columns: repeat(auto-fill, minmax(var(--cover, 150px), 1fr));
    gap: 26px 22px;
  }
  .skc {
    display: flex;
    flex-direction: column;
    gap: 8px;
  }
  .cat-hint {
    margin-top: -8px;
  }
  .link {
    border: none;
    background: none;
    padding: 0;
    color: var(--mode-accent);
    font: inherit;
    font-weight: 600;
    cursor: pointer;
  }
  .link:hover {
    text-decoration: underline;
  }
</style>
