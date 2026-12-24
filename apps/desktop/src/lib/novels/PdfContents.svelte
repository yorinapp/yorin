<script lang="ts">
  import { onMount, tick } from 'svelte';
  import { fly } from 'svelte/transition';
  import Icon from '$lib/ds/components/Icon.svelte';
  import { reducedMotion } from '$lib/ds/components/motion';
  import PdfLeaf from './PdfLeaf.svelte';
  import { FULL, type OutlineEntry } from './pdf';
  import type { PdfDocLike } from './pdfDoc';

  /**
   * The PDF's left side sheet: its outline (when it has one) and a grid of page thumbnails. A row or a thumbnail
   * opens that page. Esc is handled by the view that owns the sheet.
   */
  let {
    doc,
    total,
    outline,
    current,
    size,
    tab = $bindable('outline'),
    onpick,
    onclose,
  }: {
    doc: PdfDocLike;
    total: number;
    /** null while the outline is being read. */
    outline: OutlineEntry[] | null;
    /** The page being read (0-based). */
    current: number;
    /** The first page's size in points, which the thumbnails assume for every page. */
    size: { w: number; h: number };
    tab?: 'outline' | 'pages';
    onpick: (page: number) => void;
    onclose: () => void;
  } = $props();

  const THUMB = 124;
  let root = $state<HTMLElement>();
  let scroller = $state<HTMLElement>();
  const thumbScale = $derived(THUMB / Math.max(1, size.w));
  const thumbH = $derived(Math.round(size.h * thumbScale));
  // The outline row that holds the current page: the last one that starts at or before it.
  const here = $derived.by(() => {
    let at = -1;
    (outline ?? []).forEach((e, i) => {
      if (e.page <= current) at = i;
    });
    return at;
  });

  onMount(() => {
    const from = document.activeElement as HTMLElement | null;
    root?.focus({ preventScroll: true });
    return () => {
      if (from && from !== document.body && from.isConnected) from.focus({ preventScroll: true });
    };
  });
  $effect(() => {
    void tab;
    void tick().then(() => {
      const cur = scroller?.querySelector('[aria-current="true"]');
      cur?.scrollIntoView({ block: 'center' });
    });
  });
</script>

<aside
  bind:this={root}
  class="sheet"
  aria-label="Contents"
  tabindex="-1"
  transition:fly={{ x: -24, duration: reducedMotion() ? 0 : 160 }}
>
  <header>
    <div class="tabs" role="tablist" aria-label="Contents">
      <button type="button" role="tab" aria-selected={tab === 'outline'} onclick={() => (tab = 'outline')}>
        Outline
      </button>
      <button type="button" role="tab" aria-selected={tab === 'pages'} onclick={() => (tab = 'pages')}>
        Pages
      </button>
    </div>
    <button type="button" class="x" aria-label="Close contents" onclick={onclose}>
      <Icon name="close" size={18} stroke={2} />
    </button>
  </header>

  <div class="body" bind:this={scroller}>
    {#if tab === 'outline'}
      {#if outline === null}
        <p class="none">Reading the outline…</p>
      {:else if !outline.length}
        <p class="none">This PDF has no outline. Pick a page from Pages.</p>
      {:else}
        <ul class="out">
          {#each outline as e, i (i)}
            <li>
              <button
                type="button"
                style:padding-left="{12 + Math.min(e.depth, 4) * 16}px"
                aria-current={i === here ? 'true' : undefined}
                onclick={() => onpick(e.page)}
              >
                <span class="t">{e.title}</span>
                <span class="n tabular">{e.page + 1}</span>
              </button>
            </li>
          {/each}
        </ul>
      {/if}
    {:else}
      <div class="grid" style:--w="{THUMB}px">
        {#each Array.from({ length: total }, (_, i) => i) as i (i)}
          <button
            type="button"
            class="thumb"
            aria-label="Page {i + 1}"
            aria-current={i === current ? 'true' : undefined}
            onclick={() => onpick(i)}
          >
            <PdfLeaf
              {doc}
              index={i}
              scale={thumbScale}
              rect={FULL}
              width={THUMB}
              height={thumbH}
              text={false}
              lazy
              root={scroller}
            />
            <span class="n tabular">{i + 1}</span>
          </button>
        {/each}
      </div>
    {/if}
  </div>
</aside>

<style>
  .sheet {
    position: absolute;
    top: 0;
    bottom: 0;
    left: 0;
    z-index: 6;
    width: min(340px, 86vw);
    display: flex;
    flex-direction: column;
    background: color-mix(in srgb, var(--bg) 96%, var(--ink));
    color: var(--ink);
    font-family: var(--font-sans);
    border-right: 1px solid color-mix(in srgb, var(--ink) 14%, transparent);
    box-shadow: 0 0 40px rgba(0, 0, 0, 0.18);
    outline: none;
  }
  header {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 8px;
    /* Under the window's traffic lights on macOS (the view sets --pdf-top). */
    padding: var(--pdf-top, 12px) 12px 8px 12px;
  }
  .tabs {
    display: flex;
    gap: 4px;
    padding: 3px;
    border-radius: var(--radius-md);
    background: color-mix(in srgb, var(--ink) 8%, transparent);
  }
  .tabs button {
    padding: 6px 14px;
    border: none;
    border-radius: calc(var(--radius-md) - 2px);
    background: transparent;
    color: inherit;
    font: 600 13px var(--font-sans);
    opacity: 0.7;
  }
  .tabs button[aria-selected='true'] {
    background: var(--bg);
    opacity: 1;
    box-shadow: 0 1px 2px rgba(0, 0, 0, 0.12);
  }
  .x {
    display: grid;
    place-items: center;
    width: 36px;
    height: 36px;
    border: none;
    border-radius: var(--radius-md);
    background: transparent;
    color: inherit;
  }
  .x:hover {
    background: color-mix(in srgb, var(--ink) 10%, transparent);
  }
  .body {
    flex: 1;
    overflow: auto;
    padding: 4px 8px 20px;
  }
  .none {
    margin: 24px 12px;
    font: 500 14px/1.5 var(--font-sans);
    opacity: 0.65;
  }
  .out {
    list-style: none;
    margin: 0;
    padding: 0;
  }
  .out button {
    display: flex;
    align-items: baseline;
    gap: 12px;
    width: 100%;
    padding: 9px 12px;
    border: none;
    border-radius: var(--radius-md);
    background: transparent;
    color: inherit;
    font: 500 14px/1.35 var(--font-sans);
    text-align: left;
  }
  .out button:hover,
  .thumb:hover {
    background: color-mix(in srgb, var(--ink) 8%, transparent);
  }
  .out button[aria-current='true'] {
    background: color-mix(in srgb, var(--color-primary) 22%, transparent);
    font-weight: 650;
  }
  .t {
    flex: 1;
    min-width: 0;
  }
  .n {
    font: 600 12px var(--font-sans);
    opacity: 0.6;
  }
  .grid {
    display: grid;
    grid-template-columns: repeat(2, 1fr);
    gap: 10px;
    justify-items: center;
  }
  .thumb {
    display: flex;
    flex-direction: column;
    align-items: center;
    gap: 6px;
    padding: 8px;
    border: none;
    border-radius: var(--radius-md);
    background: transparent;
    color: inherit;
  }
  .thumb[aria-current='true'] {
    background: color-mix(in srgb, var(--color-primary) 22%, transparent);
  }
</style>
