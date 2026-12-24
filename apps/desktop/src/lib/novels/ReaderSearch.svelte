<script lang="ts">
  import { onMount } from 'svelte';
  import { fly } from 'svelte/transition';
  import IconButton from '$lib/ds/components/IconButton.svelte';
  import { reducedMotion } from '$lib/ds/components/motion';
  import type { ChapterHits, Hit } from './bookSearch';

  /**
   * Search in the book (Mod+F). The results are grouped by chapter with the match in context; Enter and the arrows
   * step through the matches (the page marks them and scrolls to the current one). A web novel searches the
   * downloaded chapters and the open one, and says so.
   */
  let {
    query = $bindable(''),
    results,
    searching,
    done,
    total,
    failed,
    scope,
    current,
    count,
    openId,
    onstep,
    onpick,
    onclose,
  }: {
    query?: string;
    results: ChapterHits[];
    searching: boolean;
    done: number;
    total: number;
    failed: number;
    /** One line naming what is searched. */
    scope: string;
    /** The open chapter's current match (0-based, -1 none) and how many it has. */
    current: number;
    count: number;
    openId: number | null;
    onstep: (dir: 1 | -1) => void;
    onpick: (chapterId: number, hit: Hit) => void;
    onclose: () => void;
  } = $props();

  let input = $state<HTMLInputElement>();
  const hits = $derived(results.reduce((n, r) => n + r.hits.length, 0));
  const short = $derived(query.trim().length < 2);

  onMount(() => {
    const from = document.activeElement as HTMLElement | null;
    input?.focus();
    input?.select();
    return () => {
      if (from && from !== document.body && from.isConnected) from.focus({ preventScroll: true });
    };
  });

  /** Mod+F again, from inside the field, selects the query. */
  function onKey(e: KeyboardEvent) {
    if (e.key === 'Escape') {
      e.stopPropagation();
      onclose();
    } else if (e.key === 'Enter') {
      e.preventDefault();
      onstep(e.shiftKey ? -1 : 1);
    } else if (e.key === 'ArrowDown' || e.key === 'ArrowUp') {
      e.preventDefault();
      onstep(e.key === 'ArrowDown' ? 1 : -1);
    }
  }
</script>

<aside
  class="panel"
  aria-label="Search in the book"
  transition:fly={{ x: 24, duration: reducedMotion() ? 0 : 200 }}
>
  <header>
    <h2 class="t-headline">Search</h2>
    <IconButton icon="close" label="Close search" size="sm" onclick={onclose} />
  </header>
  <div class="field">
    <input
      bind:this={input}
      bind:value={query}
      type="search"
      placeholder="Search the text"
      aria-label="Search the text"
      autocomplete="off"
      spellcheck="false"
      onkeydown={onKey}
    />
    <span class="count tabular" aria-live="polite">
      {#if count > 0}{current + 1} of {count}{:else if !short && !searching}0{/if}
    </span>
    <IconButton
      icon="back"
      label="Previous match"
      size="sm"
      disabled={count === 0}
      onclick={() => onstep(-1)}
    />
    <IconButton
      icon="forward"
      label="Next match"
      size="sm"
      disabled={count === 0}
      onclick={() => onstep(1)}
    />
  </div>
  <p class="scope">{scope}</p>

  <div class="results" role="list" aria-busy={searching}>
    {#if short}
      <p class="empty">Type at least two letters.</p>
    {:else}
      {#each results as r (r.chapterId)}
        <section role="listitem">
          <h3>
            {r.name}
            {#if r.chapterId === openId}<span class="here">open</span>{/if}
            <span class="n">{r.hits.length}</span>
          </h3>
          {#each r.hits as h, i (`${h.block}:${h.start}`)}
            <button type="button" class="hit" onclick={() => onpick(r.chapterId, h)}>
              <span class="ctx">{h.before}<mark>{h.hit}</mark>{h.after}</span>
              <span class="sr-only">Result {i + 1} of {r.hits.length}</span>
            </button>
          {/each}
        </section>
      {:else}
        {#if !searching}
          <p class="empty">
            Nothing found{failed
              ? `, and ${failed} chapter${failed === 1 ? '' : 's'} could not be read`
              : ''}.
          </p>
        {/if}
      {/each}
      {#if searching}
        <p class="status">Searching… {done} of {total} chapters</p>
      {:else if hits > 0}
        <p class="status">
          {hits}
          {hits === 1 ? 'match' : 'matches'} in {results.length}
          {results.length === 1 ? 'chapter' : 'chapters'}{failed ? `, ${failed} unreadable` : ''}
        </p>
      {/if}
    {/if}
  </div>
</aside>

<style>
  .panel {
    position: absolute;
    z-index: 5;
    top: 56px;
    right: 12px;
    bottom: 12px;
    width: 384px;
    max-width: calc(100% - 24px);
    display: flex;
    flex-direction: column;
    gap: 10px;
    padding: 14px 16px 0;
    border-radius: var(--radius-xl);
    background: var(--color-card);
    color: var(--color-text);
    box-shadow:
      0 0 0 0.5px var(--color-hairline),
      var(--shadow-3);
    overflow: hidden;
  }
  header {
    display: flex;
    align-items: center;
    justify-content: space-between;
  }
  .field {
    display: flex;
    align-items: center;
    gap: 4px;
  }
  input {
    flex: 1;
    min-width: 0;
    height: 36px;
    padding: 0 12px;
    border: 1px solid var(--color-hairline);
    border-radius: var(--radius-md);
    background: var(--color-fill);
    color: var(--color-text);
    font: 500 14px var(--font-sans);
  }
  input:focus-visible {
    outline: 2px solid var(--color-focus);
    outline-offset: 1px;
  }
  .count {
    min-width: 54px;
    text-align: right;
    color: var(--color-text-2);
    font-size: 12px;
    font-weight: 600;
  }
  .scope {
    margin: 0;
    color: var(--color-text-3);
    font-size: 12px;
    line-height: 1.4;
  }
  .results {
    flex: 1;
    min-height: 0;
    overflow: auto;
    margin: 0 -16px;
    padding: 0 8px 14px;
  }
  section {
    margin-bottom: 6px;
  }
  h3 {
    display: flex;
    align-items: center;
    gap: 8px;
    margin: 8px 8px 2px;
    color: var(--color-text-2);
    font: 700 12px var(--font-sans);
    letter-spacing: 0.02em;
  }
  .n {
    margin-left: auto;
    padding: 1px 6px;
    border-radius: 999px;
    background: var(--color-fill);
    font-size: 11px;
  }
  .here {
    padding: 1px 6px;
    border-radius: 999px;
    background: color-mix(in srgb, var(--color-primary) 22%, transparent);
    color: var(--color-accent-text);
    font-size: 11px;
  }
  .hit {
    display: block;
    width: 100%;
    padding: 7px 10px;
    border: none;
    border-radius: var(--radius-md);
    background: none;
    color: var(--color-text);
    text-align: left;
    font: 400 14px/1.4 var(--font-sans);
  }
  .hit:hover {
    background: var(--color-fill);
  }
  mark {
    padding: 0 1px;
    border-radius: 3px;
    background: color-mix(in srgb, var(--color-primary) 55%, transparent);
    color: inherit;
    font-weight: 700;
  }
  .empty,
  .status {
    margin: 16px 10px;
    color: var(--color-text-2);
    font-size: 13px;
    text-align: center;
  }
  .sr-only {
    position: absolute;
    width: 1px;
    height: 1px;
    overflow: hidden;
    clip: rect(0 0 0 0);
  }
</style>
