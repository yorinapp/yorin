<script lang="ts">
  import type { Snippet } from 'svelte';
  import { slide } from 'svelte/transition';
  import Icon from '$lib/ds/components/Icon.svelte';
  import { reducedMotion } from '$lib/ds/components/motion';
  import { keys } from '$lib/keys/scopes.svelte';
  import { ui } from '$lib/stores/ui.svelte';
  import { checkItem, openMenu } from '$lib/manga/menu';
  import { SwipeSteps, stepKey, type CategoryLayout } from './layout';

  /**
   * A library's categories in the chosen layout (Settings › Library › Category layout), shared by the Manga, Anime
   * and Movies & TV libraries:
   *
   * - Tabs: a row of category pills with counts (the active one slides), sticky under the title bar.
   * - Sections: each category as a collapsible section with a sticky header.
   * - Title only: a sticky header with the category's name and count (a dropdown switches) and `trailing` on the
   *   right; ←/→ and a horizontal trackpad swipe go to the previous or next category.
   *
   * `body(key)` draws one category's titles. Whatever comes before this component (Continue watching) scrolls away.
   */
  let {
    categories,
    current = $bindable(),
    layout,
    collapsed = [],
    oncollapse,
    trailing,
    body,
    label = 'Categories',
  }: {
    categories: { key: string; label: string; count: number }[];
    current: string;
    layout: CategoryLayout;
    collapsed?: string[];
    oncollapse?: (key: string) => void;
    /** Beside the tabs (an edit button) or on the right of the Title only header (sort). */
    trailing?: Snippet;
    body: Snippet<[string]>;
    label?: string;
  } = $props();

  const cur = $derived(categories.find((c) => c.key === current) ?? categories[0]);
  const ordered = $derived(categories.map((c) => c.key));
  const swipe = new SwipeSteps();

  function step(dir: 1 | -1) {
    current = stepKey(ordered, current, dir);
  }

  // ←/→ switch categories in Title only, unless a grid item or field has focus (the grid moves between titles).
  $effect(() => {
    if (layout !== 'title' || categories.length < 2) return;
    const free = () =>
      !(document.activeElement as HTMLElement | null)?.closest?.('[data-grid-item], [role="tab"]');
    return keys.push('library-categories', [
      { combo: 'ArrowLeft', run: () => free() && step(-1), label: 'Previous category' },
      { combo: 'ArrowRight', run: () => free() && step(1), label: 'Next category' },
    ]);
  });

  function wheel(e: WheelEvent) {
    if (layout !== 'title' || categories.length < 2) return;
    const dir = swipe.push(e.deltaX, e.deltaY, e.timeStamp || performance.now());
    if (dir) step(dir);
  }

  // The pills: one highlight that slides to the active pill; arrow keys move between them (roving tabindex).
  let pills: HTMLButtonElement[] = $state([]);
  let hl = $state<{ x: number; y: number; w: number; h: number } | null>(null);
  $effect(() => {
    void ui.width;
    const i = categories.findIndex((c) => c.key === current);
    const el = pills[i];
    hl = el ? { x: el.offsetLeft, y: el.offsetTop, w: el.offsetWidth, h: el.offsetHeight } : null;
  });
  function pillKey(e: KeyboardEvent, i: number) {
    const d = e.key === 'ArrowRight' ? 1 : e.key === 'ArrowLeft' ? -1 : 0;
    if (!d) return;
    e.preventDefault();
    e.stopPropagation();
    const n = (i + d + categories.length) % categories.length;
    current = categories[n]!.key;
    pills[n]?.focus();
  }
  const fold = (node: Element) => slide(node, { duration: reducedMotion() ? 0 : 300 });

  function pick(e: MouseEvent) {
    openMenu(
      e,
      categories.map((c) =>
        checkItem(`${c.label}  ·  ${c.count}`, c.key === current, () => (current = c.key)),
      ),
    );
  }
  // Sections layout: picking a category (the sidebar's links) scrolls to its section and opens it.
  let sectionsEl = $state<HTMLDivElement>();
  let seenCurrent: string | undefined;
  $effect(() => {
    const key = current;
    if (layout !== 'sections' || !sectionsEl) return;
    if (seenCurrent === undefined) {
      seenCurrent = key;
      return;
    }
    seenCurrent = key;
    if (collapsed.includes(key)) oncollapse?.(key);
    const el = sectionsEl.querySelector<HTMLElement>(`[data-key="${CSS.escape(key)}"]`);
    el?.scrollIntoView({ behavior: 'smooth', block: 'start' });
  });
</script>

{#if layout === 'sections'}
  <div class="sections" bind:this={sectionsEl}>
    {#each categories as c (c.key)}
      {@const open = !collapsed.includes(c.key)}
      <section data-key={c.key}>
        <button type="button" class="shead" aria-expanded={open} onclick={() => oncollapse?.(c.key)}>
          <span class="chev" class:open><Icon name="forward" size={14} stroke={2.4} /></span>
          <span class="sname">{c.label}</span>
          <span class="scount tabular">{c.count}</span>
        </button>
        {#if open}<div class="sbody" transition:fold>{@render body(c.key)}</div>{/if}
      </section>
    {/each}
  </div>
{:else}
  <div class="wrap" onwheel={wheel}>
    {#if layout === 'title' && cur}
      <div class="sticky title">
        <button
          type="button"
          class="pick"
          aria-haspopup="menu"
          title={categories.length > 1 ? 'Switch category (← →)' : undefined}
          onclick={pick}
        >
          <span class="tname">{cur.label}</span>
          <span class="tcount tabular">{cur.count}</span>
          {#if categories.length > 1}<Icon name="chevron-down" size={14} stroke={2.4} />{/if}
        </button>
        {#if trailing}<div class="trail">{@render trailing()}</div>{/if}
      </div>
    {:else if layout === 'tabs' && categories.length > 1}
      <div class="sticky tabs">
        <div class="tabrow" role="tablist" aria-label={label}>
          {#if hl}
            <span
              class="hl"
              aria-hidden="true"
              style:transform="translate({hl.x}px, {hl.y}px)"
              style:width="{hl.w}px"
              style:height="{hl.h}px"
            ></span>
          {/if}
          {#each categories as c, i (c.key)}
            <button
              bind:this={pills[i]}
              type="button"
              role="tab"
              class="pill"
              class:on={c.key === current}
              aria-selected={c.key === current}
              tabindex={c.key === current ? 0 : -1}
              onclick={() => (current = c.key)}
              onkeydown={(e) => pillKey(e, i)}
            >
              {c.label}<span class="n tabular">{c.count}</span>
            </button>
          {/each}
        </div>
        {#if trailing}{@render trailing()}{/if}
      </div>
    {/if}
    {@render body(current)}
  </div>
{/if}

<style>
  .wrap {
    display: flex;
    flex-direction: column;
    gap: 22px;
  }
  .sticky {
    position: sticky;
    top: var(--layout-titlebar);
    z-index: 20;
    display: flex;
    align-items: center;
    gap: 8px;
    margin: -8px calc(-1 * var(--page-x)) 0;
    padding: 8px var(--page-x) 0;
    background: var(--glass-bg-strong);
    backdrop-filter: var(--glass-blur);
    -webkit-backdrop-filter: var(--glass-blur);
  }
  .tabs {
    padding-bottom: 10px;
  }
  .tabrow {
    position: relative;
    flex: 1;
    min-width: 0;
    display: flex;
    flex-wrap: wrap;
    gap: 8px;
    isolation: isolate;
  }
  .pill {
    display: inline-flex;
    align-items: center;
    gap: 8px;
    height: 34px;
    padding: 0 14px;
    border: none;
    border-radius: var(--radius-pill);
    background: var(--color-fill);
    color: var(--color-text-2);
    font-size: 13px;
    font-weight: 700;
    white-space: nowrap;
    transition:
      color var(--dur-base),
      background var(--dur-base);
  }
  .pill:hover:not(.on) {
    background: var(--color-fill-2);
    color: var(--color-text);
  }
  .pill.on {
    background: transparent;
    color: var(--mode-on, #fff);
  }
  .pill .n {
    font-size: 11px;
    opacity: 0.65;
  }
  /* The active pill's colour, one element sliding under the row. */
  .hl {
    position: absolute;
    z-index: -1;
    top: 0;
    left: 0;
    border-radius: var(--radius-pill);
    background: var(--mode-accent, var(--color-primary));
    box-shadow: var(--glow-soft);
    transition:
      transform var(--dur-page) var(--ease-lift),
      width var(--dur-slow) var(--ease-out);
  }
  .title {
    justify-content: space-between;
    padding-bottom: 8px;
    border-bottom: 0.5px solid var(--color-separator);
  }
  .pick {
    display: inline-flex;
    align-items: baseline;
    gap: 8px;
    padding: 4px 8px;
    margin-left: -8px;
    border: none;
    border-radius: var(--radius-sm);
    background: none;
    color: var(--color-text);
    cursor: pointer;
  }
  .pick:hover {
    background: var(--color-hover);
  }
  .pick :global(.yorin-icon) {
    align-self: center;
    color: var(--color-text-2);
  }
  .tname {
    font-size: 20px;
    font-weight: 700;
    letter-spacing: -0.01em;
  }
  .tcount {
    font-size: 14px;
    font-weight: 600;
    color: var(--color-text-2);
  }
  .trail {
    display: flex;
    align-items: center;
    gap: 6px;
  }
  .sections {
    display: flex;
    flex-direction: column;
    gap: 18px;
  }
  .shead {
    position: sticky;
    top: var(--layout-titlebar);
    z-index: 20;
    display: flex;
    align-items: center;
    gap: 8px;
    width: calc(100% + 2 * var(--page-x));
    margin: 0 calc(-1 * var(--page-x));
    padding: 8px var(--page-x);
    border: none;
    border-bottom: 0.5px solid var(--color-separator);
    background: var(--glass-bg-strong);
    backdrop-filter: var(--glass-blur);
    -webkit-backdrop-filter: var(--glass-blur);
    color: var(--color-text);
    text-align: left;
    cursor: pointer;
  }
  .chev {
    display: grid;
    color: var(--color-text-2);
    transition: transform var(--dur-slow) var(--ease-lift);
  }
  .chev.open {
    transform: rotate(90deg);
  }
  .sname {
    font-size: 16px;
    font-weight: 700;
  }
  .scount {
    font-size: 13px;
    font-weight: 600;
    color: var(--color-text-2);
  }
  .sbody {
    padding-top: 14px;
  }
</style>
