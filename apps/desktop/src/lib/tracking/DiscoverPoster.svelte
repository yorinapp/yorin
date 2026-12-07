<script lang="ts">
  import Poster from '$lib/ds/components/Poster.svelte';
  import { openDiscover } from './open';
  import { displayTitle } from './titles';
  import type { DiscoverCard } from './types';

  /**
   * A Discover cover with one quiet caption (or why it's there). It lifts on hover with a glow in the section's
   * colour; `badge` is a small glass pill on the art (a time, "New"), `meta` replaces the caption.
   */
  let {
    item,
    width = 150,
    rank,
    badge,
    meta,
  }: { item: DiscoverCard; width?: number; rank?: number; badge?: string; meta?: string } = $props();
</script>

<button
  type="button"
  class="poster"
  style:width="{width}px"
  onclick={() => openDiscover(item)}
  data-grid-item
>
  <span class="cover">
    <Poster src={item.cover} title={displayTitle(item)} kind={item.kind} rounded={false} />
    {#if badge}<span class="badge">{badge}</span>{/if}
    {#if rank}<span class="rank">{rank}</span>{/if}
  </span>
  <span class="name clamp-2">{displayTitle(item)}</span>
  {#if meta}
    <span class="sub clamp-1">{meta}</span>
  {:else if item.because}
    <span class="sub clamp-1">Because you liked {item.because}</span>
  {:else if item.caption}
    <span class="sub clamp-1">{item.caption}</span>
  {/if}
</button>

<style>
  .poster {
    flex: none;
    display: flex;
    flex-direction: column;
    gap: 7px;
    padding: 0;
    border: none;
    background: none;
    color: inherit;
    text-align: left;
    cursor: pointer;
  }
  .poster:focus-visible {
    outline: none;
  }
  .cover {
    position: relative;
    display: block;
    aspect-ratio: 2 / 3;
    border-radius: var(--radius-md);
    overflow: hidden;
    background: var(--color-fill);
    box-shadow: var(--shadow-1);
    transition:
      transform var(--dur-lift) var(--ease-lift),
      box-shadow var(--dur-slow) var(--ease-out);
  }
  .poster:hover .cover,
  .poster:focus-visible .cover {
    transform: var(--lift);
    box-shadow: var(--glow);
  }
  .poster:focus-visible .cover {
    outline: 2px solid var(--color-focus);
    outline-offset: 2px;
  }
  .badge {
    position: absolute;
    top: 10px;
    left: 10px;
    padding: 3px 9px;
    border-radius: 999px;
    background: var(--scrim-glass-strong);
    backdrop-filter: var(--glass-blur);
    -webkit-backdrop-filter: var(--glass-blur);
    color: #fff;
    font-size: 11px;
    font-weight: 700;
  }
  .rank {
    position: absolute;
    left: 10px;
    bottom: 6px;
    font-size: 34px;
    font-weight: 900;
    letter-spacing: -0.04em;
    color: #fff;
    text-shadow: 0 2px 12px rgb(0 0 0 / 0.55);
  }
  .name {
    font-size: 14px;
    font-weight: 700;
    line-height: 1.25;
  }
  .sub {
    margin-top: -3px;
    font-size: 12px;
    font-weight: 500;
    color: var(--color-text-2);
  }
</style>
