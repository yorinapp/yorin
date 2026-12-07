<script lang="ts">
  import type { Snippet } from 'svelte';
  import Icon from '$lib/ds/components/Icon.svelte';

  /**
   * A collapsible section on Manage sources: a header with the name and count (shown of total while
   * searching), trailing actions, then the rows in one grouped card.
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
</script>

<section class="sec">
  <div class="head">
    <button type="button" class="toggle" aria-expanded={open} onclick={() => (open = !open)}>
      <span class="chev" class:closed={!open}><Icon name="chevron-down" size={14} stroke={2.4} /></span>
      <span class="t-overline">{title}</span>
      <span class="count tabular">{count === total ? count : `${count} of ${total}`}</span>
    </button>
    {#if actions && open}<span class="actions">{@render actions()}</span>{/if}
  </div>
  {#if open}{@render children()}{/if}
</section>

<style>
  .sec {
    display: flex;
    flex-direction: column;
    gap: 8px;
    max-width: 920px;
  }
  .head {
    display: flex;
    align-items: center;
    gap: 8px;
    min-height: 30px;
  }
  .toggle {
    display: flex;
    align-items: center;
    gap: 6px;
    padding: 4px 8px 4px 4px;
    border: none;
    border-radius: 8px;
    background: none;
    color: var(--color-text-2);
  }
  .toggle:hover {
    background: var(--color-hover);
  }
  .chev {
    display: grid;
    place-items: center;
    transition: transform var(--dur-fast);
  }
  .chev.closed {
    transform: rotate(-90deg);
  }
  .count {
    padding: 0 7px;
    border-radius: 9px;
    background: var(--color-fill);
    font-size: 11.5px;
    font-weight: 600;
    color: var(--color-text-2);
  }
  .actions {
    margin-left: auto;
    display: flex;
    align-items: center;
    gap: 6px;
  }
</style>
