<script lang="ts">
  import Poster from '$lib/ds/components/Poster.svelte';
  import { contextMenu, type MenuItem } from '$lib/ds/components/contextmenu.svelte';

  /**
   * One cover in a Suggestions row or See all: the cover (it fades in once loaded), the title, the provider marks of a
   * recommendation and the In library mark. Reachable by keyboard (Enter opens, the menu key or right-click opens the
   * title's menu), with the same lift and focus ring as every other title row.
   */
  let {
    title,
    cover,
    kind = 'manga',
    width = 118,
    marks = '',
    inLibrary = false,
    menu,
    onclick,
  }: {
    title: string;
    cover: string | null;
    kind?: 'manga' | 'anime';
    width?: number;
    marks?: string;
    inLibrary?: boolean;
    /** The right-click menu (and the keyboard's menu key). */
    menu?: () => MenuItem[];
    onclick: (ev: MouseEvent) => void;
  } = $props();
</script>

<button
  type="button"
  class="card"
  style:width="{width}px"
  {onclick}
  use:contextMenu={menu ?? []}
  data-grid-item
  title={marks ? `${title} · ${marks}` : title}
>
  <span class="cover" style:height="{Math.round(width * 1.44)}px">
    <Poster src={cover} {title} {kind} rounded={false} />
    {#if inLibrary}<span class="lib">In library</span>{/if}
  </span>
  <span class="name">{title}</span>
  {#if marks}<span class="marks">{marks}</span>{/if}
</button>

<style>
  .card {
    flex: none;
    display: flex;
    flex-direction: column;
    gap: 5px;
    padding: 0;
    border: none;
    background: none;
    color: inherit;
    text-align: left;
    cursor: pointer;
  }
  .card:focus-visible {
    outline: none;
  }
  .cover {
    position: relative;
    display: block;
    border-radius: var(--radius-md);
    overflow: hidden;
    background: var(--color-fill);
    box-shadow: var(--shadow-1);
    transition:
      transform var(--dur-lift) var(--ease-lift),
      box-shadow var(--dur-slow) var(--ease-out);
  }
  .card:hover .cover,
  .card:focus-visible .cover {
    transform: var(--lift);
    box-shadow: var(--glow);
  }
  .card:focus-visible .cover {
    outline: 2px solid var(--color-focus);
    outline-offset: 2px;
  }
  .card:active .cover {
    transform: scale(0.98);
  }
  .lib {
    position: absolute;
    top: 6px;
    left: 6px;
    padding: 2px 6px;
    border-radius: 6px;
    background: rgb(0 0 0 / 0.6);
    color: #fff;
    font-size: 10px;
    font-weight: 600;
  }
  .name {
    font-size: 13px;
    font-weight: 500;
    white-space: nowrap;
    overflow: hidden;
    text-overflow: ellipsis;
  }
  .marks {
    font-size: 11px;
    font-weight: 600;
    color: var(--color-accent, var(--mode-accent));
  }
</style>
