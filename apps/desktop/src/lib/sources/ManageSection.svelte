<script lang="ts">
  import type { Snippet } from 'svelte';
  import { slide } from 'svelte/transition';
  import Icon from '$lib/ds/components/Icon.svelte';
  import { reducedMotion } from '$lib/ds/components/motion';

  /**
   * A collapsible section on Manage sources: a header with the name and count (shown of total while
   * searching), trailing actions, then the rows in one grouped card. Folding animates the height.
   */
  let {
    title,
    count,
    total = count,
    open = $bindable(true),
    actions,
    children,
  }: {
    title: string;
    count: number;
    total?: number;
    open?: boolean;
    actions?: Snippet;
    children: Snippet;
  } = $props();
  const fold = (node: Element) => slide(node, { duration: reducedMotion() ? 0 : 280 });
</script>

<section class="sec">
  <div class="head">
    <button type="button" class="toggle" aria-expanded={open} onclick={() => (open = !open)}>
      <span class="chev" class:closed={!open}><Icon name="chevron-down" size={14} stroke={2.4} /></span>
      <span class="title">{title}</span>
      <span class="count tabular">{count === total ? count : `${count} of ${total}`}</span>
    </button>
    {#if actions && open}<span class="actions">{@render actions()}</span>{/if}
  </div>
  {#if open}
    <div class="body" transition:fold>{@render children()}</div>
  {/if}
</section>

<style>
  .sec {
    display: flex;
    flex-direction: column;
    gap: 10px;
  }
  .head {
    display: flex;
    align-items: center;
    gap: 8px;
    min-height: 32px;
  }
  .toggle {
    display: flex;
    align-items: center;
    gap: 8px;
    padding: 4px 10px 4px 4px;
    border: none;
    border-radius: 10px;
    background: none;
    color: var(--color-text);
  }
  .toggle:hover {
    background: var(--color-hover);
  }
  .title {
    font-size: 18px;
    font-weight: 700;
    letter-spacing: -0.01em;
  }
  .chev {
    display: grid;
    place-items: center;
    color: var(--color-text-3);
    transition: transform var(--dur-slow) var(--ease-lift);
  }
  .chev.closed {
    transform: rotate(-90deg);
  }
  .count {
    font-size: 12px;
    font-weight: 600;
    color: var(--color-text-3);
  }
  .body {
    display: flex;
    flex-direction: column;
    gap: 10px;
  }
  .actions {
    margin-left: auto;
    display: flex;
    align-items: center;
    gap: 6px;
  }
</style>
