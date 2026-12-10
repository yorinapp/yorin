<script lang="ts">
  import { onMount, tick } from 'svelte';
  import { fly } from 'svelte/transition';
  import IconButton from '$lib/ds/components/IconButton.svelte';
  import Icon from '$lib/ds/components/Icon.svelte';
  import { reducedMotion } from '$lib/ds/components/motion';
  import { HIGHLIGHT_COLOURS, HIGHLIGHT_NAMES } from './readerModel';
  import type { Annotation } from './annotations';
  import type { NovelChapter, NovelKind } from './api';
  import type { ReaderLocator } from './frame';
  import { chapterLabel } from './format';
  import ContentsList from './ContentsList.svelte';
  import type { ContentsNode } from './contents';

  /**
   * The reader's left side sheet: Contents, Bookmarks and Highlights. Bookmarks and highlights are the reader's
   * own (`annotations.ts`); a click opens the book at that place and Delete removes it.
   */
  let {
    tab = $bindable('contents'),
    chapters,
    tree,
    kind,
    currentId,
    annotations,
    onopen,
    ondelete,
    onclose,
  }: {
    tab?: 'contents' | 'bookmarks' | 'highlights';
    chapters: NovelChapter[];
    /** The contents rows: a book's table of contents, a web novel's chapters. */
    tree: ContentsNode[];
    kind: NovelKind;
    currentId: number;
    annotations: Annotation[];
    onopen: (chapterId: number, locator: ReaderLocator | null) => void;
    ondelete: (id: number) => void;
    onclose: () => void;
  } = $props();

  const tabs = [
    { id: 'contents', label: 'Contents' },
    { id: 'bookmarks', label: 'Bookmarks' },
    { id: 'highlights', label: 'Highlights' },
  ] as const;

  let root = $state<HTMLElement>();
  let tabEls: HTMLButtonElement[] = $state([]);
  const nameOf = (id: number) => {
    const c = chapters.find((x) => x.id === id);
    return c ? chapterLabel(c, kind) : '';
  };
  const bookmarks = $derived(annotations.filter((a) => a.kind === 'bookmark'));
  const highlights = $derived(annotations.filter((a) => a.kind === 'highlight'));
  const when = (ms: number) =>
    new Date(ms).toLocaleDateString([], { day: 'numeric', month: 'short', year: 'numeric' });

  onMount(() => {
    const from = document.activeElement as HTMLElement | null;
    root?.focus({ preventScroll: true });
    void tick().then(() => root?.querySelector('[aria-current="true"]')?.scrollIntoView({ block: 'center' }));
    return () => {
      if (from && from !== document.body && from.isConnected) from.focus({ preventScroll: true });
    };
  });

  function onTabKey(e: KeyboardEvent, i: number) {
    const d = e.key === 'ArrowRight' ? 1 : e.key === 'ArrowLeft' ? -1 : 0;
    if (!d) return;
    e.preventDefault();
    const n = (i + d + tabs.length) % tabs.length;
    tab = tabs[n]!.id;
    tabEls[n]?.focus();
  }
</script>

<!-- Only Escape is handled here: it closes the sheet from anywhere inside it. -->
<!-- svelte-ignore a11y_no_noninteractive_element_interactions -->
<aside
  bind:this={root}
  class="sheet"
  tabindex="-1"
  aria-label="Contents, bookmarks and highlights"
  onkeydown={(e) => {
    if (e.key === 'Escape') {
      e.stopPropagation();
      onclose();
    }
  }}
  transition:fly={{ x: -24, duration: reducedMotion() ? 0 : 200 }}
>
  <header>
    <div class="tabs" role="tablist" aria-label="Sections">
      {#each tabs as t, i (t.id)}
        <button
          bind:this={tabEls[i]}
          type="button"
          role="tab"
          id="rc-tab-{t.id}"
          aria-selected={tab === t.id}
          aria-controls="rc-panel"
          tabindex={tab === t.id ? 0 : -1}
          onclick={() => (tab = t.id)}
          onkeydown={(e) => onTabKey(e, i)}
        >
          {t.label}
          {#if t.id === 'bookmarks' && bookmarks.length}<span class="n">{bookmarks.length}</span>{/if}
          {#if t.id === 'highlights' && highlights.length}<span class="n">{highlights.length}</span>{/if}
        </button>
      {/each}
    </div>
    <IconButton icon="close" label="Close" size="sm" onclick={onclose} />
  </header>

  <div class="body" role="tabpanel" id="rc-panel" aria-labelledby="rc-tab-{tab}">
    {#if tab === 'contents'}
      {#if tree.length === 0}
        <p class="empty">No contents in this book.</p>
      {:else}
        <ContentsList
          {tree}
          current={currentId}
          onopen={(n) => n.chapterId !== null && onopen(n.chapterId, null)}
        />
      {/if}
    {:else if tab === 'bookmarks'}
      {#if bookmarks.length === 0}
        <p class="empty">
          No bookmarks yet. Press <kbd>B</kbd> or the bookmark button to keep your place on this page.
        </p>
      {:else}
        <ul class="rows">
          {#each bookmarks as a (a.id)}
            <li class="item">
              <button type="button" class="row two" onclick={() => onopen(a.chapterId, a.locator)}>
                <Icon name="bookmark" size={16} fill />
                <span class="text">
                  <span class="snip">{a.text || 'Bookmark'}</span>
                  <span class="meta">{nameOf(a.chapterId)} · {when(a.createdAt)}</span>
                </span>
              </button>
              <IconButton icon="trash" label="Delete bookmark" size="sm" onclick={() => ondelete(a.id)} />
            </li>
          {/each}
        </ul>
      {/if}
    {:else if highlights.length === 0}
      <p class="empty">No highlights yet. Select some text in the book to highlight it or add a note.</p>
    {:else}
      <ul class="rows">
        {#each highlights as a (a.id)}
          <li class="item">
            <button type="button" class="row two" onclick={() => onopen(a.chapterId, a.locator)}>
              <span
                class="dot"
                style:background={HIGHLIGHT_COLOURS[a.color]}
                role="img"
                aria-label={HIGHLIGHT_NAMES[a.color]}
              ></span>
              <span class="text">
                <span class="snip quote">{a.text}</span>
                {#if a.note}<span class="note">{a.note}</span>{/if}
                <span class="meta">{nameOf(a.chapterId)} · {when(a.createdAt)}</span>
              </span>
            </button>
            <IconButton icon="trash" label="Delete highlight" size="sm" onclick={() => ondelete(a.id)} />
          </li>
        {/each}
      </ul>
    {/if}
  </div>
</aside>

<style>
  .sheet {
    position: absolute;
    z-index: 5;
    top: 56px;
    left: 12px;
    bottom: 12px;
    width: 372px;
    max-width: calc(100% - 24px);
    display: flex;
    flex-direction: column;
    border-radius: var(--radius-xl);
    background: var(--color-card);
    color: var(--color-text);
    box-shadow:
      0 0 0 0.5px var(--color-hairline),
      var(--shadow-3);
    overflow: hidden;
  }
  .sheet:focus-visible {
    outline: none;
  }
  header {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 8px;
    padding: 10px 12px 0 16px;
    border-bottom: 1px solid var(--color-separator);
  }
  .tabs {
    display: flex;
    gap: 16px;
  }
  .tabs button {
    height: 36px;
    padding: 0 2px;
    border: none;
    border-bottom: 2px solid transparent;
    margin-bottom: -1px;
    background: none;
    color: var(--color-text-2);
    font-size: 13px;
    font-weight: 700;
    white-space: nowrap;
  }
  .tabs button:hover {
    color: var(--color-text);
  }
  .tabs button[aria-selected='true'] {
    color: var(--color-text);
    border-bottom-color: var(--mode-accent, var(--color-primary));
  }
  .n {
    margin-left: 4px;
    padding: 1px 6px;
    border-radius: 999px;
    background: var(--color-fill);
    color: var(--color-text-2);
    font-size: 11px;
  }
  .body {
    flex: 1;
    min-height: 0;
    overflow: auto;
    padding: 6px 8px 12px;
  }
  .rows {
    list-style: none;
    margin: 0;
    padding: 0;
    display: flex;
    flex-direction: column;
    gap: 2px;
  }
  .item {
    display: flex;
    align-items: flex-start;
    gap: 2px;
  }
  .row {
    flex: 1;
    min-width: 0;
    display: flex;
    align-items: center;
    gap: 10px;
    width: 100%;
    padding: 9px 10px;
    border: none;
    border-radius: var(--radius-md);
    background: none;
    color: inherit;
    text-align: left;
    font: 500 14px/1.35 var(--font-sans);
  }
  .row.two {
    align-items: flex-start;
  }
  .row:hover {
    background: var(--color-fill);
  }
  .text {
    display: flex;
    flex-direction: column;
    gap: 3px;
    min-width: 0;
  }
  .snip {
    display: -webkit-box;
    -webkit-box-orient: vertical;
    -webkit-line-clamp: 3;
    line-clamp: 3;
    overflow: hidden;
  }
  .quote {
    font-family: Newsreader, Georgia, serif;
    font-size: 15px;
  }
  .note {
    color: var(--color-text-2);
    font-size: 13px;
    font-style: italic;
  }
  .meta {
    color: var(--color-text-3);
    font-size: 12px;
  }
  .dot {
    flex: none;
    width: 12px;
    height: 12px;
    margin-top: 5px;
    border-radius: 50%;
  }
  .empty {
    margin: 24px 16px;
    color: var(--color-text-2);
    font-size: 14px;
    line-height: 1.5;
    text-align: center;
  }
  kbd {
    padding: 1px 6px;
    border-radius: 5px;
    background: var(--color-fill);
    font: 600 11px var(--font-sans);
  }
</style>
