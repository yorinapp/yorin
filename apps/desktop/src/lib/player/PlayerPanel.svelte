<script lang="ts">
  import X from '@lucide/svelte/icons/x';
  import type { Snippet } from 'svelte';
  import { fly } from 'svelte/transition';
  import { keys } from '$lib/keys/scopes.svelte';
  import { panelTabs, reducedMotion, visibleTab, type PanelAvailable, type PanelTab } from './chrome';

  /**
   * The one right panel of the player (400 px, inset 16, glass): a segmented control for Episodes | Audio & subs |
   * Sources and a close button. The bars end at its left edge (the player reads `--panel-space`). E, C and the
   * source chip switch its tab (PlayerView); Esc closes it. Not modal: the playback keys keep working.
   */
  let {
    tab = $bindable(null),
    available,
    episodes,
    tracks,
    sources,
  }: {
    tab: PanelTab | null;
    available: PanelAvailable;
    episodes?: Snippet;
    tracks: Snippet;
    sources?: Snippet;
  } = $props();

  const tabs = $derived(panelTabs(available));
  const shown = $derived(tab ? visibleTab(tab, available) : null);
  let tablist = $state<HTMLDivElement>();
  let aside = $state<HTMLElement>();

  $effect(() => {
    if (!tab) return;
    return keys.push('player-panel', [{ combo: 'Escape', run: () => (tab = null), inInputs: true }]);
  });

  $effect(() => {
    const el = aside;
    if (!el) return;
    el.addEventListener('keydown', keepRowKeys);
    return () => el.removeEventListener('keydown', keepRowKeys);
  });

  /** Space, K and ↑/↓ belong to the focused row (choose it, move between rows), not to play/pause and volume. */
  function keepRowKeys(e: KeyboardEvent) {
    if (e.ctrlKey || e.metaKey || e.altKey) return;
    if ([' ', 'k', 'K', 'ArrowUp', 'ArrowDown'].includes(e.key)) e.stopPropagation();
  }

  /** ←/→ move between the tabs, as a tab list does. */
  function onkey(e: KeyboardEvent) {
    if (e.key !== 'ArrowLeft' && e.key !== 'ArrowRight') return;
    const i = tabs.findIndex((t) => t.id === shown);
    const next = tabs[(i + (e.key === 'ArrowRight' ? 1 : -1) + tabs.length) % tabs.length];
    if (!next) return;
    e.preventDefault();
    e.stopPropagation();
    tab = next.id;
    void Promise.resolve().then(() => tablist?.querySelector<HTMLElement>('[aria-selected="true"]')?.focus());
  }
</script>

{#if shown}
  <aside
    class="panel"
    aria-label="Player panel"
    bind:this={aside}
    transition:fly={{ x: 24, duration: reducedMotion() ? 0 : 220 }}
  >
    <div class="top">
      <div class="tabs" role="tablist" aria-label="Panel" tabindex="-1" bind:this={tablist} onkeydown={onkey}>
        {#each tabs as t (t.id)}
          <button
            role="tab"
            id="ptab-{t.id}"
            aria-selected={t.id === shown}
            aria-controls="ppanel"
            tabindex={t.id === shown ? 0 : -1}
            onclick={() => (tab = t.id)}
          >
            {t.label}
          </button>
        {/each}
      </div>
      <button class="close" aria-label="Close panel" onclick={() => (tab = null)}>
        <X size={16} strokeWidth={2.4} />
      </button>
    </div>
    <div class="body" id="ppanel" role="tabpanel" aria-labelledby="ptab-{shown}">
      {#if shown === 'episodes'}
        {@render episodes?.()}
      {:else if shown === 'sources'}
        {@render sources?.()}
      {:else}
        {@render tracks()}
      {/if}
    </div>
  </aside>
{/if}

<style>
  .panel {
    position: absolute;
    top: var(--panel-inset);
    right: var(--panel-inset);
    bottom: var(--panel-inset);
    width: var(--panel-width);
    z-index: 5;
    display: flex;
    flex-direction: column;
    overflow: hidden;
    border-radius: var(--radius-lg);
    /* Glass without backdrop-filter: the video is a native layer the page can't sample, and big backdrop blurs
       flicker in WebKit. A deep tint plus the hairline reads the same over moving video. */
    background: rgb(22 22 26 / 0.92);
    border: 1px solid rgb(255 255 255 / 0.1);
    box-shadow: 0 24px 60px rgb(0 0 0 / 0.5);
    color: #fff;
  }
  .top {
    display: flex;
    align-items: center;
    gap: 10px;
    padding: 14px 14px 10px;
  }
  .tabs {
    flex: 1;
    display: flex;
    padding: 2px;
    border-radius: 10px;
    background: rgb(118 118 128 / 0.24);
  }
  .tabs button {
    flex: 1;
    height: 30px;
    border: 0;
    border-radius: 8px;
    background: transparent;
    color: rgb(235 235 245 / 0.72);
    font: 600 13px/1 var(--font-sans);
    cursor: pointer;
  }
  .tabs button:hover {
    color: #fff;
  }
  .tabs button[aria-selected='true'] {
    background: rgb(255 255 255 / 0.2);
    color: #fff;
  }
  .close {
    display: grid;
    place-items: center;
    flex: none;
    width: 32px;
    height: 32px;
    border: 0;
    border-radius: 50%;
    background: rgb(255 255 255 / 0.1);
    color: #fff;
    cursor: pointer;
  }
  .close:hover {
    background: rgb(255 255 255 / 0.18);
  }
  .tabs button:focus-visible,
  .close:focus-visible {
    outline: 2px solid #fff;
    outline-offset: 1px;
  }
  .body {
    flex: 1;
    min-height: 0;
    overflow-y: auto;
    padding-top: 4px;
  }
  @media (prefers-reduced-motion: reduce) {
    .panel {
      transition: none;
    }
  }
</style>
