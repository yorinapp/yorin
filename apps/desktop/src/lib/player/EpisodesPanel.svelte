<script lang="ts">
  import ChevronDown from '@lucide/svelte/icons/chevron-down';
  import Pause from '@lucide/svelte/icons/pause';
  import Play from '@lucide/svelte/icons/play';
  import { tick } from 'svelte';
  import type { Episode } from '$lib/media/types';
  import {
    episodeProgress,
    episodeRuntime,
    episodeStatus,
    episodeSummary,
    openingSeason,
    panelSeasons,
    seasonEpisodes,
  } from './episode-panel';

  /**
   * The "Episodes" tab of the player panel: the season picker with "3 episodes · 1 left", then that season's
   * episodes with a still (or a tinted tile with E<n>), progress, "Now playing" on the current one, and Watched / New /
   * time left, the playing one scrolled into view.
   */
  let {
    episodes,
    playingId,
    paused = false,
    onplay,
  }: { episodes: Episode[]; playingId: number; paused?: boolean; onplay: (id: number) => void } = $props();

  const seasons = $derived(panelSeasons(episodes));
  let picked = $state<number | null>(null);
  const season = $derived(
    picked !== null && seasons.some((s) => s.number === picked)
      ? picked
      : openingSeason(episodes, playingId, seasons),
  );
  const list = $derived(seasonEpisodes(episodes, season));
  let listEl = $state<HTMLDivElement>();
  let broken = $state<Record<number, true>>({});

  const num = (n: number) => (n < 0 ? '?' : Number.isInteger(n) ? String(n) : n.toFixed(1));

  // The playing episode in view when the panel opens or its season is picked again.
  $effect(() => {
    void list;
    const el = listEl;
    if (!el) return;
    void tick().then(() =>
      el.querySelector('[data-playing]')?.scrollIntoView({ block: 'center', behavior: 'instant' }),
    );
  });
</script>

<div class="head">
  {#if seasons.length}
    <label class="pick">
      <span class="sr">Season</span>
      <select value={season} onchange={(e) => (picked = Number(e.currentTarget.value))}>
        {#each seasons as s (s.number)}
          <option value={s.number}>{s.label}</option>
        {/each}
      </select>
      <ChevronDown size={16} strokeWidth={2.4} />
    </label>
  {/if}
  <span class="count">{episodeSummary(list)}</span>
</div>

<div class="list" bind:this={listEl}>
  {#each list as e (e.id)}
    {@const playing = e.id === playingId}
    {@const progress = episodeProgress(e)}
    {@const runtime = episodeRuntime(e)}
    {@const status = episodeStatus(e)}
    <button
      class="row"
      class:on={playing}
      data-playing={playing || undefined}
      aria-current={playing ? 'true' : undefined}
      onclick={() => !playing && onplay(e.id)}
    >
      <span class="still">
        {#if e.previewUrl && !broken[e.id]}
          <img src={e.previewUrl} alt="" loading="lazy" onerror={() => (broken[e.id] = true)} />
        {/if}
        <span class="tag">E{num(e.number)}</span>
        {#if playing}
          <span class="state">
            {#if paused}<Play size={20} fill="currentColor" strokeWidth={0} />{:else}<Pause
                size={20}
                fill="currentColor"
                strokeWidth={0}
              />{/if}
          </span>
        {/if}
        {#if progress !== null || (playing && e.durationMs > 0)}
          <span class="bar"><span style:width="{(progress ?? 0) * 100}%"></span></span>
        {:else if e.seen}
          <span class="bar"><span style:width="100%"></span></span>
        {/if}
      </span>
      <span class="text">
        {#if playing}<span class="now">Now playing</span>{/if}
        <span class="name">{num(e.number)} · {e.name}</span>
        {#if runtime || status}
          <span class="meta">{[runtime, status].filter(Boolean).join(' · ')}</span>
        {/if}
      </span>
    </button>
  {:else}
    <p class="empty">Loading episodes…</p>
  {/each}
</div>

<style>
  .head {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 10px;
    padding: 0 18px 10px;
  }
  .pick {
    position: relative;
    display: flex;
    align-items: center;
    color: rgb(235 235 245 / 0.64);
  }
  .pick select {
    appearance: none;
    height: 32px;
    padding: 0 32px 0 12px;
    border: 0;
    border-radius: 9px;
    background: rgb(255 255 255 / 0.1);
    color: #fff;
    color-scheme: dark;
    font: 600 15px/1 var(--font-sans);
    cursor: pointer;
  }
  .pick select:focus-visible {
    outline: 2px solid #fff;
    outline-offset: 2px;
  }
  .pick :global(svg) {
    position: absolute;
    right: 9px;
    pointer-events: none;
  }
  .count {
    margin-left: auto;
    font: 500 13px/1 var(--font-sans);
    color: rgb(235 235 245 / 0.64);
  }
  .sr {
    position: absolute;
    width: 1px;
    height: 1px;
    overflow: hidden;
    clip-path: inset(50%);
  }
  .list {
    display: grid;
    gap: 4px;
    padding: 0 14px 14px;
    --accent: var(--mode-accent, #0a84ff);
  }
  .row {
    display: flex;
    align-items: center;
    gap: 12px;
    width: 100%;
    padding: 8px;
    border: 0;
    border-radius: 12px;
    background: transparent;
    color: #fff;
    text-align: left;
    cursor: pointer;
    font: 500 15px/1.3 var(--font-sans);
  }
  .row:hover {
    background: rgb(255 255 255 / 0.07);
  }
  .row:focus-visible {
    outline: 2px solid #fff;
    outline-offset: -2px;
  }
  .row.on {
    background: color-mix(in srgb, var(--accent) 16%, transparent);
    cursor: default;
  }
  .still {
    position: relative;
    flex: none;
    width: 128px;
    height: 72px;
    border-radius: 8px;
    overflow: hidden;
    /* The tinted tile when there is no still. */
    background: linear-gradient(
      160deg,
      color-mix(in srgb, var(--accent) 38%, #1d2129),
      color-mix(in srgb, var(--accent) 12%, #1d2129) 70%,
      #1d2129
    );
  }
  .still img {
    position: absolute;
    inset: 0;
    width: 100%;
    height: 100%;
    object-fit: cover;
  }
  .tag {
    position: absolute;
    left: 8px;
    top: 6px;
    font: 700 13px/1 var(--font-sans);
    text-shadow: 0 1px 3px #000;
  }
  .state {
    position: absolute;
    inset: 0;
    display: grid;
    place-items: center;
    background: rgb(0 0 0 / 0.35);
  }
  .bar {
    position: absolute;
    left: 0;
    right: 0;
    bottom: 0;
    height: 3px;
    background: rgb(0 0 0 / 0.5);
  }
  .bar span {
    display: block;
    height: 100%;
    background: var(--accent);
  }
  .text {
    display: flex;
    flex-direction: column;
    gap: 3px;
    min-width: 0;
    flex: 1;
  }
  .now {
    font: 700 12px/1 var(--font-sans);
    letter-spacing: 0.06em;
    text-transform: uppercase;
    color: color-mix(in srgb, var(--accent) 70%, #fff);
  }
  .name {
    display: -webkit-box;
    -webkit-line-clamp: 2;
    line-clamp: 2;
    -webkit-box-orient: vertical;
    overflow: hidden;
    font-weight: 600;
  }
  .meta {
    font-size: 13px;
    color: rgb(235 235 245 / 0.64);
  }
  .empty {
    padding: 8px 10px;
    color: rgb(235 235 245 / 0.64);
    font-size: 13px;
  }
</style>
