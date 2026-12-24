<script lang="ts">
  import { onMount } from 'svelte';
  import { fade } from 'svelte/transition';
  import Icon from '$lib/ds/components/Icon.svelte';
  import { reducedMotion } from '$lib/ds/components/motion';
  import { keys } from '$lib/keys/scopes.svelte';
  import { trackingApi } from '$lib/tracking';
  import type { TrackLink } from '$lib/tracking';
  import { NOVEL_TRACK_OWNER } from './api';

  /**
   * "You finished <book>": rate it through the linked tracker (when there is one), mark it finished, read it again,
   * or go back to the book. Shown when the last chapter of a book ends.
   */
  let {
    novelId,
    title,
    finished,
    onfinish,
    onagain,
    onback,
    onclose,
  }: {
    novelId: number;
    title: string;
    /** Every chapter is already read. */
    finished: boolean;
    onfinish: () => void | Promise<void>;
    onagain: () => void;
    onback: () => void;
    onclose: () => void;
  } = $props();

  const trackerName: Record<string, string> = {
    anilist: 'AniList',
    myanimelist: 'MyAnimeList',
    hardcover: 'Hardcover',
    novellist: 'NovelList',
  };
  let link = $state<TrackLink | null>(null);
  let marked = $state(false);
  let busy = $state(false);
  let saved = $state(false);
  let root = $state<HTMLElement>();

  onMount(() => {
    root?.focus({ preventScroll: true });
    let off = true;
    void trackingApi
      .get(NOVEL_TRACK_OWNER, novelId)
      .then((t) => {
        if (off) link = t.links.find((l) => l.scores.length > 0) ?? null;
      })
      .catch(() => {});
    const pop = keys.push('reader-end', [{ combo: 'Escape', run: onclose, inInputs: true }], { modal: true });
    return () => {
      off = false;
      pop();
    };
  });

  async function rate(value: number) {
    if (!link) return;
    try {
      const t = await trackingApi.update(NOVEL_TRACK_OWNER, novelId, { ...link.entry, score: value });
      link = t.links.find((l) => l.tracker === link?.tracker) ?? link;
      saved = true;
    } catch {
      saved = false;
    }
  }

  async function finish() {
    busy = true;
    try {
      await onfinish();
      marked = true;
    } finally {
      busy = false;
    }
  }
</script>

<div class="scrim" transition:fade={{ duration: reducedMotion() ? 0 : 180 }}>
  <div bind:this={root} class="card" role="dialog" aria-label="You finished {title}" tabindex="-1">
    <span class="seal" aria-hidden="true"><Icon name="check" size={26} stroke={2.4} /></span>
    <p class="k">The end</p>
    <h2>You finished {title}</h2>

    {#if link}
      <label class="rate">
        <span>Rate it on {trackerName[link.tracker] ?? link.tracker}</span>
        <select value={link.entry.score} onchange={(e) => void rate(Number(e.currentTarget.value))}>
          {#each link.scores as s (s.value)}<option value={s.value}>{s.label}</option>{/each}
        </select>
        {#if saved}<small aria-live="polite">Saved</small>{/if}
      </label>
    {/if}

    <div class="acts">
      <button
        type="button"
        class="b primary"
        disabled={marked || finished || busy}
        onclick={() => void finish()}
      >
        <Icon name="check" size={16} stroke={2.4} />
        {marked || finished ? 'Marked finished' : 'Mark finished'}
      </button>
      <button type="button" class="b" onclick={onagain}>
        <Icon name="retry" size={16} stroke={2.2} /> Read again
      </button>
      <button type="button" class="b" onclick={onback}>Back to the book</button>
    </div>
  </div>
</div>

<style>
  .scrim {
    position: absolute;
    inset: 0;
    z-index: 6;
    display: grid;
    place-items: center;
    padding: 24px;
    background: color-mix(in srgb, var(--bg) 82%, transparent);
    backdrop-filter: blur(14px);
    color: var(--ink);
  }
  .card {
    width: min(440px, 100%);
    display: flex;
    flex-direction: column;
    align-items: center;
    gap: 10px;
    padding: 34px 28px 26px;
    border-radius: var(--radius-xl);
    background: color-mix(in srgb, var(--ink) 6%, var(--bg));
    box-shadow: 0 0 0 1px color-mix(in srgb, var(--ink) 14%, transparent);
    text-align: center;
    font-family: var(--font-sans);
  }
  .card:focus-visible {
    outline: none;
  }
  .seal {
    display: grid;
    place-items: center;
    width: 56px;
    height: 56px;
    border-radius: 50%;
    background: var(--color-primary);
    color: var(--color-on-primary);
  }
  .k {
    margin: 8px 0 0;
    font: 700 11px var(--font-sans);
    letter-spacing: 0.22em;
    text-transform: uppercase;
    opacity: 0.6;
  }
  h2 {
    margin: 0 0 6px;
    font:
      500 26px/1.2 Newsreader,
      Georgia,
      serif;
    text-wrap: balance;
  }
  .rate {
    display: flex;
    flex-wrap: wrap;
    align-items: center;
    justify-content: center;
    gap: 8px;
    margin: 6px 0;
    font-size: 13px;
  }
  select {
    padding: 6px 10px;
    border-radius: var(--radius-sm);
    border: 1px solid color-mix(in srgb, var(--ink) 28%, transparent);
    background: transparent;
    color: inherit;
    font: 600 13px var(--font-sans);
  }
  small {
    color: var(--color-accent-text);
    font-weight: 700;
  }
  .b {
    display: inline-flex;
    align-items: center;
    gap: 6px;
    height: 40px;
    padding: 0 16px;
    border: 1px solid color-mix(in srgb, var(--ink) 24%, transparent);
    border-radius: var(--radius-md);
    background: transparent;
    color: inherit;
    font: 600 14px var(--font-sans);
  }
  .b:hover:not(:disabled) {
    background: color-mix(in srgb, var(--ink) 10%, transparent);
  }
  .b:disabled {
    opacity: 0.6;
  }
  .b.primary {
    border-color: transparent;
    background: var(--color-primary);
    color: var(--color-on-primary);
  }
  .b.primary:hover:not(:disabled) {
    background: color-mix(in srgb, var(--color-primary) 80%, white);
  }
  .acts {
    display: flex;
    flex-wrap: wrap;
    justify-content: center;
    gap: 8px;
    margin-top: 10px;
  }
</style>
