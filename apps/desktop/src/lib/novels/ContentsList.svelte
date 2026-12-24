<script lang="ts">
  import Icon from '$lib/ds/components/Icon.svelte';
  import { contextMenu, type MenuItem } from '$lib/ds/components/contextmenu.svelte';
  import { minutesLabel, type ContentsNode } from './contents';
  import { shortDate } from './format';

  /**
   * A book's contents or a web novel's chapters as one list of rows: read-state mark, number, title, reading time (or
   * the upload date), a download mark. Nested levels are indented and collapsible; the current row has an accent bar
   * and is scrolled into view inside the list; hover or focus shows ▶ to open there. Used by the title page and the
   * reader's contents panel, so it knows nothing of either: the caller builds the tree (`contents.ts`) and gets
   * `onopen` for the rows that open a chapter.
   */
  let {
    tree,
    current = null,
    onopen,
    menu,
    forceOpen = false,
    label = 'Contents',
  }: {
    tree: ContentsNode[];
    /** The chapter to mark as the one being read. */
    current?: number | null;
    onopen: (node: ContentsNode) => void;
    /** A right-click menu for a row that opens a chapter. */
    menu?: (node: ContentsNode) => MenuItem[];
    /** Every group open and nothing windowed (while searching). */
    forceOpen?: boolean;
    label?: string;
  } = $props();

  /** A list longer than this shows a window around the current row, with the groups folded. */
  const LONG = 60;
  const BEFORE = 6;
  const AFTER = 20;
  const STEP = 12;

  let shut = $state<Record<string, boolean>>({});
  let earlier = $state(0);
  let later = $state(0);
  let all = $state(false);
  let root = $state<HTMLDivElement>();

  interface Row {
    node: ContentsNode;
    depth: number;
    open: boolean;
  }

  const has = (n: ContentsNode, id: number | null): boolean =>
    id != null && (n.chapterId === id || n.children.some((c) => has(c, id)));
  // Rows if every group the reader has not folded were open: decides whether the list is long.
  const expandedCount = $derived.by(() => {
    const walk = (list: ContentsNode[]): number =>
      list.reduce((n, x) => n + 1 + (x.children.length && !shut[x.key] ? walk(x.children) : 0), 0);
    return walk(tree);
  });
  const compact = $derived(!forceOpen && expandedCount > LONG);
  const isOpen = (n: ContentsNode) =>
    forceOpen ||
    (shut[n.key] === undefined ? !(compact && n.children.length && !has(n, current)) : !shut[n.key]);

  const rows = $derived.by(() => {
    const out: Row[] = [];
    const walk = (list: ContentsNode[], depth: number) => {
      for (const node of list) {
        const open = isOpen(node);
        out.push({ node, depth, open });
        if (node.children.length && open) walk(node.children, depth + 1);
      }
    };
    walk(tree, 0);
    return out;
  });
  const windowed = $derived(!forceOpen && !all && rows.length > LONG);
  const at = $derived(
    Math.max(
      0,
      rows.findIndex((r) => r.node.chapterId != null && r.node.chapterId === current),
    ),
  );
  const start = $derived(windowed ? Math.max(0, at - BEFORE - earlier) : 0);
  const end = $derived(windowed ? Math.min(rows.length, at + AFTER + later) : rows.length);
  const shown = $derived(rows.slice(start, end));

  /** Scrolls the page so the current row sits in the middle. */
  export function jumpToCurrent() {
    root?.querySelector<HTMLElement>('[data-current="true"]')?.scrollIntoView({
      block: 'center',
      behavior: matchMedia('(prefers-reduced-motion: reduce)').matches ? 'auto' : 'smooth',
    });
  }

  function activate(node: ContentsNode) {
    if (node.chapterId != null) onopen(node);
    else if (node.children.length) shut = { ...shut, [node.key]: isOpen(node) };
  }

  const meta = (n: ContentsNode) =>
    n.summary ?? (n.minutes != null ? minutesLabel(n.minutes) : n.date ? shortDate(n.date) : '');
</script>

<div class="list" bind:this={root} role="tree" aria-label={label}>
  {#if start > 0}
    <button type="button" class="showall" onclick={() => (earlier += STEP)}>
      Show {Math.min(STEP, start)} earlier
    </button>
  {/if}
  {#each shown as r (r.node.key)}
    {@const n = r.node}
    {@const heading = n.chapterId == null}
    {@const isCurrent = current != null && n.chapterId === current}
    <div
      class="row"
      class:heading
      class:current={isCurrent}
      class:read={n.readState === 'read' && !heading}
      style:--depth={r.depth}
      data-current={isCurrent}
      role="treeitem"
      aria-selected={isCurrent}
      aria-level={r.depth + 1}
      aria-expanded={n.children.length ? r.open : undefined}
      use:contextMenu={() => (menu && n.chapterId != null ? menu(n) : [])}
    >
      {#if n.children.length}
        <button
          type="button"
          class="chev"
          class:shut={!r.open}
          aria-label={r.open ? `Collapse ${n.title}` : `Expand ${n.title}`}
          onclick={() => (shut = { ...shut, [n.key]: r.open })}
        >
          <Icon name="chevron-down" size={13} stroke={2.4} />
        </button>
      {:else}
        <span class="chev none"></span>
      {/if}
      <button
        type="button"
        class="main"
        disabled={heading && !n.children.length}
        onclick={() => activate(n)}
        title={n.title}
      >
        <span class="mark" aria-hidden="true">
          {#if heading}
            <!-- headings carry no mark -->
          {:else if n.readState === 'read'}
            <Icon name="check" size={14} stroke={2.6} />
          {:else if n.readState === 'current' || isCurrent}
            <span class="dot"></span>
          {/if}
        </span>
        {#if n.number != null && !heading}<span class="num tabular">{n.number}</span>{/if}
        <span class="nm" class:serif={!heading}>{n.title}</span>
        <span class="meta tabular">
          {#if n.bookmark}<Icon name="bookmark" size={13} />{/if}
          {#if n.downloaded}<span class="dl" title="Downloaded">
              <Icon name="download" size={13} />
            </span>{/if}
          {#if n.readState === 'current' && n.progress > 0 && !heading}
            <span class="pct">{Math.round(n.progress * 100)}%</span>
          {/if}
          {#if meta(n)}<span>{meta(n)}</span>{/if}
        </span>
        <span class="go" aria-hidden="true">
          {#if !heading}<Icon name="play" size={12} />{/if}
        </span>
      </button>
    </div>
  {/each}
  {#if end < rows.length}
    <div class="more-row">
      <button type="button" class="showall" onclick={() => (later += STEP)}>
        Show {Math.min(STEP, rows.length - end)} more
      </button>
      <button type="button" class="showall" onclick={() => (all = true)}>Show all {rows.length}</button>
    </div>
  {/if}
</div>

<style>
  .list {
    position: relative;
    display: flex;
    flex-direction: column;
    gap: 1px;
  }
  .more-row {
    display: flex;
    gap: 16px;
  }
  .row {
    position: relative;
    display: flex;
    align-items: stretch;
    border-radius: 12px;
    padding-left: calc(var(--depth) * 18px);
    color: var(--color-text);
  }
  .row:hover,
  .row:focus-within {
    background: color-mix(in srgb, var(--color-primary) 9%, transparent);
  }
  .row.current {
    background: color-mix(in srgb, var(--color-primary) 13%, transparent);
  }
  .row.current::before {
    content: '';
    position: absolute;
    left: 0;
    top: 7px;
    bottom: 7px;
    width: 3px;
    border-radius: 3px;
    background: var(--color-primary);
  }
  .row.heading {
    margin-top: 6px;
  }
  .row.heading:first-child {
    margin-top: 0;
  }
  .chev {
    flex: none;
    width: 28px;
    display: grid;
    place-items: center;
    border: none;
    background: none;
    color: var(--color-text-2);
    cursor: pointer;
    border-radius: 10px;
    transition: transform var(--dur-base);
  }
  .chev.none {
    cursor: default;
    width: 10px;
  }
  .chev.shut :global(svg) {
    transform: rotate(-90deg);
  }
  .chev:focus-visible,
  .main:focus-visible,
  .showall:focus-visible {
    outline: 2px solid var(--color-focus, var(--color-primary));
    outline-offset: -2px;
  }
  .main {
    flex: 1;
    min-width: 0;
    display: flex;
    align-items: center;
    gap: 12px;
    padding: 10px 12px 10px 4px;
    border: none;
    background: none;
    border-radius: 12px;
    color: inherit;
    font: 500 15px var(--font-sans);
    text-align: left;
    cursor: pointer;
  }
  .main:disabled {
    cursor: default;
  }
  .mark {
    width: 16px;
    flex: none;
    display: grid;
    place-items: center;
    color: var(--color-success);
  }
  .dot {
    width: 9px;
    height: 9px;
    border-radius: 50%;
    background: var(--color-primary);
  }
  .num {
    min-width: 28px;
    flex: none;
    font: 700 12px var(--font-sans);
    color: var(--color-text-2);
  }
  .nm {
    flex: 1;
    min-width: 0;
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
  }
  .nm.serif {
    font-family: 'Newsreader', Georgia, 'Times New Roman', serif;
    font-size: 16px;
  }
  .row.heading .nm {
    font: 700 14px var(--font-sans);
    color: var(--color-text-2);
  }
  .row.read .nm {
    color: var(--color-text-3);
  }
  .row.current .nm {
    color: var(--color-text);
    font-weight: 600;
  }
  .meta {
    display: inline-flex;
    align-items: center;
    gap: 8px;
    flex: none;
    font: 600 12px var(--font-sans);
    color: var(--color-text-2);
  }
  .pct {
    color: var(--mode-text, var(--color-accent-text));
  }
  .dl {
    display: grid;
    color: var(--color-text-3);
  }
  .go {
    width: 14px;
    flex: none;
    display: grid;
    place-items: center;
    color: var(--mode-text, var(--color-accent-text));
    opacity: 0;
    transition: opacity var(--dur-base);
  }
  .row:hover .go,
  .row:focus-within .go,
  .row.current .go {
    opacity: 1;
  }
  .row.current:not(:hover):not(:focus-within) .go {
    opacity: 0;
  }
  .showall {
    align-self: flex-start;
    margin: 4px 12px 8px;
    border: none;
    background: none;
    font-weight: 700;
    font-size: 13px;
    color: var(--mode-text, var(--color-accent-text));
    cursor: pointer;
    border-radius: 8px;
  }
  @media (prefers-reduced-motion: reduce) {
    .chev,
    .go {
      transition: none;
    }
  }
</style>
