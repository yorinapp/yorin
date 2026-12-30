<script lang="ts">
  import Poster from '$ds/components/Poster.svelte';
  import type { Card } from './api';

  let { items, source, row = false }: { items: Card[]; source: string; row?: boolean } = $props();
  const href = (c: Card) => `/title?${new URLSearchParams({ source, url: c.url })}`;
</script>

<div class={row ? 'row' : 'grid'}>
  {#each items as card (card.url)}
    <a class="card" href={href(card)}>
      <div class="art"><Poster src={card.cover} title={card.title} kind="anime" /></div>
      <span class="name clamp-2">{card.title}</span>
      {#if card.caption}<span class="t-caption t-3">{card.caption}</span>{/if}
    </a>
  {/each}
</div>

<style>
  .row {
    display: grid;
    grid-auto-flow: column;
    grid-auto-columns: clamp(120px, 30vw, 176px);
    gap: var(--space-4);
    overflow-x: auto;
    padding: 6px 2px 12px;
    scroll-snap-type: x proximity;
  }
  .card {
    display: flex;
    flex-direction: column;
    gap: 4px;
    min-width: 0;
    scroll-snap-align: start;
  }
  .art {
    margin-bottom: 4px;
    border-radius: var(--radius-md);
    transition: transform var(--dur-lift) var(--ease-lift);
  }
  .card:hover .art {
    transform: var(--lift);
  }
  .name {
    font-size: var(--text-footnote);
    font-weight: 600;
    line-height: 1.3;
  }
</style>
