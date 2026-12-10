<script lang="ts">
  import { goto } from '$app/navigation';
  import { errorText } from '$lib/api';
  import Page from '$lib/components/Page.svelte';
  import Button from '$lib/ds/components/Button.svelte';
  import EmptyState from '$lib/ds/components/EmptyState.svelte';
  import Icon from '$lib/ds/components/Icon.svelte';
  import IconButton from '$lib/ds/components/IconButton.svelte';
  import SearchField from '$lib/ds/components/SearchField.svelte';
  import Skeleton from '$lib/ds/components/Skeleton.svelte';
  import { contextMenu } from '$lib/ds/components/contextmenu.svelte';
  import { gridNav } from '$lib/ds/components/gridnav';
  import ConfirmSheet from '$lib/manga/ConfirmSheet.svelte';
  import Cover from '$lib/manga/Cover.svelte';
  import { groupByDay } from '$lib/manga/days';
  import { clock } from '$lib/manga/format';
  import { ui } from '$lib/stores/ui.svelte';
  import { novelHref, openNovel, readChapter } from './actions';
  import type { NovelKind } from './api';
  import { chapterLabel } from './format';
  import { rowEntry } from './pageState';
  import { novelsApi } from './index';
  import { novelStore } from './store.svelte';

  /**
   * Updates and History for the Novels section, the lists of the other sections: new chapters from your library
   * (newest first, by day) and what you read last, with resume, mark read and remove.
   */
  let { kind }: { kind: 'updates' | 'history' } = $props();

  type Row = {
    novelId: number;
    chapterId: number;
    title: string;
    coverUrl: string | null;
    chapterName: string;
    number: number | null;
    kind: NovelKind;
    when: number;
    read: boolean;
    bookmark: boolean;
    progress: number;
  };

  let rows = $state<Row[] | null>(null);
  let error = $state<string | null>(null);
  let query = $state('');
  let confirmClear = $state(false);

  async function load() {
    try {
      if (kind === 'history') {
        const h = await novelsApi.history(200);
        rows = h.map((x) => ({
          novelId: x.novelId,
          chapterId: x.chapterId,
          title: x.title,
          coverUrl: x.coverUrl,
          chapterName: x.chapterName,
          number: x.chapterNumber,
          kind: rowEntry(x),
          when: x.lastRead,
          read: x.chapterRead,
          bookmark: false,
          progress: x.chapterProgress,
        }));
      } else {
        const u = await novelsApi.updates(60, 300);
        rows = u.map((x) => ({
          novelId: x.novelId,
          chapterId: x.chapterId,
          title: x.title,
          coverUrl: x.coverUrl,
          chapterName: x.chapterName,
          number: x.chapterNumber,
          kind: x.kind,
          when: x.dateFetch,
          read: x.read,
          bookmark: x.bookmark,
          progress: 0,
        }));
      }
      error = null;
    } catch (e) {
      error = errorText(e);
    }
  }
  $effect(() => {
    void kind;
    void load();
    let off: (() => void) | undefined;
    let gone = false;
    void novelsApi.onChanged(() => void load()).then((u) => (gone ? u() : (off = u)));
    return () => {
      gone = true;
      off?.();
    };
  });

  const shown = $derived(
    (rows ?? []).filter((r) => !query.trim() || r.title.toLowerCase().includes(query.trim().toLowerCase())),
  );
  const groups = $derived(groupByDay(shown, (r) => r.when));

  async function setRead(r: Row, read: boolean) {
    rows = rows?.map((x) => (x.chapterId === r.chapterId ? { ...x, read } : x)) ?? null;
    try {
      await novelsApi.setChaptersRead([r.chapterId], read);
      void novelStore.load();
    } catch (e) {
      ui.toast({ title: 'Could not save', detail: errorText(e), tone: 'danger' });
      void load();
    }
  }
  async function markGroupRead(items: Row[]) {
    const ids = items.filter((r) => !r.read).map((r) => r.chapterId);
    if (!ids.length) return;
    try {
      await novelsApi.setChaptersRead(ids, true);
      void load();
      void novelStore.load();
      ui.toast({
        title: `Marked ${ids.length} ${ids.length === 1 ? 'chapter' : 'chapters'} read`,
        tone: 'success',
        action: { label: 'Undo', run: () => void novelsApi.setChaptersRead(ids, false).then(load) },
      });
    } catch (e) {
      ui.toast({ title: 'Could not save', detail: errorText(e), tone: 'danger' });
    }
  }
  async function removeHistory(r: Row) {
    rows = rows?.filter((x) => x.novelId !== r.novelId) ?? null;
    await novelsApi.removeHistory(r.novelId).catch(() => void load());
    void novelStore.load();
  }
  async function clearAll() {
    rows = [];
    await novelsApi.clearHistory().catch(() => void load());
    void novelStore.load();
  }
  const label = (r: Row) => chapterLabel({ number: r.number, name: r.chapterName }, r.kind);
</script>

<Page
  title={kind === 'history' ? 'History' : 'Updates'}
  eyebrow="Novels"
  subtitle={kind === 'history' ? 'Pick up where you left off' : 'New chapters from your library'}
>
  {#snippet actions()}
    {#if kind === 'history'}
      <div class="search"><SearchField bind:value={query} placeholder="Search history" /></div>
      <Button variant="secondary" disabled={!rows?.length} onclick={() => (confirmClear = true)}>
        Clear
      </Button>
    {/if}
  {/snippet}

  {#if error}
    <EmptyState icon="alert" title="Couldn't load the list" message={error}>
      {#snippet actions()}<Button variant="mode" onclick={load}>Try again</Button>{/snippet}
    </EmptyState>
  {:else if !rows}
    <div class="groups">
      {#each [0, 1, 2, 3] as i (i)}<Skeleton height="58px" radius="14px" />{/each}
    </div>
  {:else if !shown.length}
    <EmptyState
      icon={kind === 'history' ? 'history' : 'updates'}
      title={query.trim()
        ? `Nothing matches “${query.trim()}”`
        : kind === 'history'
          ? 'Nothing read yet'
          : 'No new chapters'}
      message={kind === 'history'
        ? 'Chapters you open show up here, newest first, so you can pick up where you left off.'
        : 'When novels in your library get new chapters, they show up here. Open a novel and refresh to check now.'}
    >
      {#snippet actions()}
        <Button variant="mode" icon="library" onclick={() => goto('/library')}>Open your library</Button>
      {/snippet}
    </EmptyState>
  {:else}
    <div class="groups" use:gridNav>
      {#each groups as g (g.key)}
        <section>
          <div class="gh">
            <h2 class="t-overline">{g.label}</h2>
            {#if kind === 'updates' && g.items.some((r) => !r.read)}
              <button type="button" class="link" onclick={() => markGroupRead(g.items)}>Mark all read</button>
            {/if}
          </div>
          <div class="list">
            {#each g.items as r (r.chapterId)}
              <div
                class="row"
                class:read={kind === 'updates' && r.read}
                use:contextMenu={[
                  {
                    label: kind === 'history' ? 'Resume' : 'Read',
                    icon: 'novels',
                    run: () => readChapter(r.chapterId),
                  },
                  { label: 'Open title', icon: 'forward', run: () => openNovel(r.novelId) },
                  { separator: true },
                  {
                    label: r.read ? 'Mark unread' : 'Mark read',
                    icon: 'check-circle',
                    run: () => void setRead(r, !r.read),
                  },
                  ...(kind === 'history'
                    ? [
                        {
                          label: 'Remove from history',
                          icon: 'trash',
                          danger: true,
                          run: () => void removeHistory(r),
                        },
                      ]
                    : []),
                ]}
              >
                <a class="hit" href={novelHref(r.novelId)} data-grid-item>
                  <span class="thumb">
                    <Cover src={r.coverUrl} seed={String(r.novelId)} title={r.title} kind="novels" />
                  </span>
                  <span class="main">
                    <span class="name">{r.title}</span>
                    <span class="lbl">
                      {#if kind === 'updates' && !r.read}<i class="dot"
                        ></i>{/if}{r.chapterName}{#if kind === 'history' && !r.read && r.progress > 0}<span
                          class="sep"
                        >
                          &nbsp;·&nbsp;
                        </span>{Math.round(r.progress * 100)}%{/if}
                    </span>
                  </span>
                </a>
                {#if r.bookmark}<span class="bm"><Icon name="bookmark" size={14} fill /></span>{/if}
                <span class="when tabular">{clock(r.when)}</span>
                <span class="acts">
                  {#if kind === 'history'}
                    <IconButton
                      icon="trash"
                      label="Remove from history"
                      size="sm"
                      onclick={() => removeHistory(r)}
                    />
                  {:else}
                    <IconButton
                      icon={r.read ? 'circle-x' : 'check-circle'}
                      label={r.read ? 'Mark unread' : 'Mark read'}
                      size="sm"
                      onclick={() => setRead(r, !r.read)}
                    />
                  {/if}
                </span>
                <Button size="sm" variant="secondary" icon="novels" onclick={() => readChapter(r.chapterId)}>
                  {kind === 'history' ? label(r) : 'Read'}
                </Button>
              </div>
            {/each}
          </div>
        </section>
      {/each}
    </div>
  {/if}
</Page>

<ConfirmSheet
  bind:open={confirmClear}
  title="Clear all history?"
  message="Your read chapters and progress stay. Only the list of when you read them is removed."
  confirm="Clear history"
  onconfirm={clearAll}
/>

<style>
  .search {
    width: 260px;
  }
  .groups {
    display: flex;
    flex-direction: column;
    gap: 28px;
    max-width: 920px;
  }
  section {
    display: flex;
    flex-direction: column;
    gap: 8px;
  }
  .gh {
    display: flex;
    align-items: center;
    justify-content: space-between;
    padding-left: 4px;
  }
  .link {
    border: none;
    background: none;
    font-size: 12.5px;
    font-weight: 600;
    color: var(--mode-text, var(--color-accent-text));
    cursor: pointer;
  }
  .list {
    display: flex;
    flex-direction: column;
    gap: 2px;
  }
  .row {
    display: flex;
    align-items: center;
    gap: 14px;
    padding: 8px 12px 8px 8px;
    border-radius: 14px;
    transition: background var(--dur-fast);
  }
  .row:hover {
    background: var(--color-hover);
  }
  .row.read {
    opacity: 0.6;
  }
  .hit {
    flex: 1;
    min-width: 0;
    display: flex;
    align-items: center;
    gap: 14px;
    border-radius: 10px;
    outline-offset: 2px;
  }
  .thumb {
    width: 42px;
    flex: none;
    --art-radius: 7px;
  }
  .main {
    flex: 1;
    min-width: 0;
    display: flex;
    flex-direction: column;
  }
  .name {
    font-weight: 600;
    white-space: nowrap;
    overflow: hidden;
    text-overflow: ellipsis;
  }
  .lbl {
    font-size: 13px;
    color: var(--color-text-2);
  }
  .dot {
    display: inline-block;
    width: 7px;
    height: 7px;
    margin-right: 7px;
    border-radius: 50%;
    background: var(--mode-accent);
  }
  .bm {
    color: var(--mode-accent);
    display: grid;
  }
  .when {
    font-size: 12.5px;
    color: var(--color-text-2);
  }
  .acts {
    opacity: 0;
    transition: opacity var(--dur-fast);
  }
  .row:hover .acts,
  .row:focus-within .acts {
    opacity: 1;
  }
</style>
