<script lang="ts">
  import type { Snippet } from 'svelte';
  import IconButton from '$lib/ds/components/IconButton.svelte';

  /** A titled horizontal row that scrolls by page with the arrows (or trackpad); arrow keys move focus. */
  let {
    title,
    subtitle,
    href,
    linkLabel = 'See all',
    onall,
    children,
    gap = 18,
  }: {
    title: string;
    subtitle?: string;
    href?: string;
    linkLabel?: string;
    /** Runs when the link is clicked, before the page opens (a shelf that sets how the next page looks). */
    onall?: () => void;
    children: Snippet;
    gap?: number;
  } = $props();

  let track = $state<HTMLDivElement>();
  let atStart = $state(true);
  let atEnd = $state(false);

  function update() {
    if (!track) return;
    atStart = track.scrollLeft < 4;
    atEnd = track.scrollLeft + track.clientWidth >= track.scrollWidth - 4;
  }

  function page(d: number) {
    track?.scrollBy({ left: d * track.clientWidth * 0.85, behavior: 'smooth' });
  }

  function key(e: KeyboardEvent) {
    if (e.key !== 'ArrowRight' && e.key !== 'ArrowLeft') return;
    const items = [...(track?.querySelectorAll<HTMLElement>('[data-grid-item]') ?? [])];
    const i = items.indexOf(document.activeElement as HTMLElement);
    if (i < 0) return;
    e.preventDefault();
    const next = items[i + (e.key === 'ArrowRight' ? 1 : -1)];
    next?.focus();
    next?.scrollIntoView({ block: 'nearest', inline: 'nearest', behavior: 'smooth' });
  }

  $effect(() => {
    update();
  });
</script>

<section class="shelf">
  <header>
    <div class="titles">
      <h2 class="t-title3">{title}</h2>
      {#if subtitle}<span class="t-footnote t-2">{subtitle}</span>{/if}
    </div>
    <div class="nav">
      {#if href}<a class="all" {href} onclick={onall}>{linkLabel}</a>{/if}
      <IconButton
        icon="back"
        label="Scroll back"
        size="sm"
        variant="filled"
        disabled={atStart}
        onclick={() => page(-1)}
      />
      <IconButton
        icon="forward"
        label="Scroll forward"
        size="sm"
        variant="filled"
        disabled={atEnd}
        onclick={() => page(1)}
      />
    </div>
  </header>
  <!-- svelte-ignore a11y_no_static_element_interactions -->
  <div class="track" bind:this={track} onscroll={update} onkeydown={key} style:gap="{gap}px">
    {@render children()}
  </div>
</section>

<style>
  .shelf {
    display: flex;
    flex-direction: column;
    gap: 14px;
    min-width: 0;
  }
  header {
    display: flex;
    align-items: flex-end;
    justify-content: space-between;
    gap: 16px;
  }
  .titles {
    display: flex;
    align-items: baseline;
    gap: 10px;
  }
  .nav {
    display: flex;
    align-items: center;
    gap: 6px;
  }
  .shelf h2 {
    font-size: 22px;
    font-weight: 700;
  }
  .all {
    margin-right: 4px;
    padding: 6px 14px;
    border-radius: 999px;
    background: var(--color-fill);
    box-shadow: inset 0 0 0 1px var(--color-separator);
    font-size: 13px;
    font-weight: 600;
    color: var(--color-text);
    transition: background var(--dur-fast);
  }
  .all:hover {
    background: var(--color-fill-2);
  }
  .all:focus-visible {
    outline: 2px solid var(--color-primary);
    outline-offset: 2px;
  }
  .track {
    display: flex;
    overflow-x: auto;
    scroll-snap-type: x proximity;
    scrollbar-width: none;
    /* Room for hover lift, glow and focus rings without clipping. */
    margin: -14px calc(var(--page-x) * -1) -22px;
    padding: 14px var(--page-x) 22px;
    scroll-padding: 0 var(--page-x);
  }
  .track::-webkit-scrollbar {
    display: none;
  }
  .track > :global(*) {
    scroll-snap-align: start;
    flex: none;
  }
</style>
