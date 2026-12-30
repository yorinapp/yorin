<script lang="ts">
  import type { Snippet } from 'svelte';
  import Icon from '$lib/ds/components/Icon.svelte';

  /**
   * One row of the Suggestions section: its name and one quiet caption, See all, and the body for its state. Loading
   * is skeleton covers (the real ones fade in), never a spinner; an empty row says why in one line; a failed row says
   * what failed with Retry, and the other row is left alone.
   */
  let {
    title,
    caption = '',
    phase,
    emptyText,
    failedText = '',
    note = '',
    onretry,
    onseeall,
    children,
  }: {
    title: string;
    caption?: string;
    phase: 'loading' | 'ready' | 'empty' | 'failed';
    emptyText: string;
    /** What failed, for a row with nothing to show ("The source didn't answer"). */
    failedText?: string;
    /** A one-line note under a row that did load: "MangaUpdates didn't answer". */
    note?: string;
    onretry: () => void;
    onseeall: () => void;
    children: Snippet;
  } = $props();
</script>

<div class="row" aria-busy={phase === 'loading'}>
  <div class="head">
    <h3 class="title">{title}</h3>
    {#if caption}<span class="caption">{caption}</span>{/if}
    {#if phase === 'ready'}
      <button type="button" class="all" onclick={onseeall}>
        See all<Icon name="forward" size={13} stroke={2.4} />
      </button>
    {/if}
  </div>
  {#if phase === 'loading'}
    <div class="cards" aria-label="Loading">
      {#each [0, 1, 2, 3, 4, 5] as n (n)}
        <span class="sk"><span class="sk-cover"></span><span class="sk-line"></span></span>
      {/each}
    </div>
  {:else if phase === 'ready'}
    <div class="cards" role="list">{@render children()}</div>
    {#if note}
      <p class="msg">
        <Icon name="alert" size={14} stroke={2} />{note} ·
        <button type="button" class="retry" onclick={onretry}>Retry</button>
      </p>
    {/if}
  {:else if phase === 'empty'}
    <p class="empty">{emptyText}</p>
  {:else}
    <p class="msg">
      <Icon name="alert" size={14} stroke={2} />{failedText} ·
      <button type="button" class="retry" onclick={onretry}>Retry</button>
    </p>
  {/if}
</div>

<style>
  .row {
    min-width: 0;
  }
  .head {
    display: flex;
    align-items: baseline;
    gap: 10px;
    margin: 0 0 10px;
  }
  .title {
    margin: 0;
    font-size: 15px;
    font-weight: 600;
  }
  .caption {
    font-size: 12px;
    color: var(--color-text-2);
    min-width: 0;
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
  }
  .all {
    margin-left: auto;
    flex: none;
    display: inline-flex;
    align-items: center;
    gap: 2px;
    border: none;
    background: none;
    padding: 2px 4px;
    border-radius: var(--radius-sm);
    font: inherit;
    font-size: 13px;
    color: var(--mode-accent, var(--color-accent));
    cursor: pointer;
  }
  .all:hover {
    text-decoration: underline;
  }
  .all:focus-visible,
  .retry:focus-visible {
    outline: 2px solid var(--color-focus);
    outline-offset: 2px;
  }
  .cards {
    display: flex;
    gap: 16px;
    overflow-x: auto;
    padding: 4px 4px 8px;
    margin: -4px -4px 0;
  }
  .sk {
    flex: none;
    width: 118px;
    display: flex;
    flex-direction: column;
    gap: 8px;
  }
  .sk-cover,
  .sk-line {
    display: block;
    background: linear-gradient(90deg, var(--color-fill) 25%, var(--color-fill-2) 37%, var(--color-fill) 63%);
    background-size: 400% 100%;
    animation: yorin-shimmer 1.6s ease infinite;
  }
  .sk-cover {
    height: 170px;
    border-radius: var(--radius-md);
  }
  .sk-line {
    height: 10px;
    width: 80px;
    border-radius: 5px;
  }
  .empty {
    margin: 0;
    font-size: 14px;
    color: var(--color-text-2);
  }
  .msg {
    margin: 4px 0 0;
    display: flex;
    align-items: center;
    gap: 8px;
    font-size: 13px;
    color: var(--color-text-2);
  }
  .retry {
    border: none;
    background: none;
    padding: 0;
    font: inherit;
    font-weight: 600;
    color: var(--mode-accent, var(--color-accent));
    cursor: pointer;
    border-radius: var(--radius-sm);
  }
  .retry:hover {
    text-decoration: underline;
  }
</style>
