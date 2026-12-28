<script lang="ts">
  import X from '@lucide/svelte/icons/x';
  import { fade } from 'svelte/transition';
  import { keys } from '$lib/keys/scopes.svelte';
  import { isMac } from '$lib/platform';
  import { reducedMotion, shortcutGroups } from './chrome';

  /** The player's keyboard shortcuts (`?`), in two columns; ⌘ on macOS, Ctrl elsewhere. Esc and `?` close it. */
  let { open = $bindable(false) }: { open: boolean } = $props();

  const groups = $derived(shortcutGroups(isMac));
  let closeButton = $state<HTMLButtonElement>();

  $effect(() => {
    if (!open) return;
    queueMicrotask(() => closeButton?.focus());
    return keys.push(
      'player-shortcuts',
      [
        { combo: 'Escape', run: () => (open = false), inInputs: true },
        { combo: '?', run: () => (open = false) },
      ],
      { modal: true },
    );
  });
</script>

{#if open}
  <div class="backdrop" transition:fade={{ duration: reducedMotion() ? 0 : 140 }}>
    <button class="away" aria-label="Close shortcuts" tabindex="-1" onclick={() => (open = false)}></button>
    <div class="sheet" role="dialog" aria-modal="true" aria-labelledby="shortcuts-title">
      <header>
        <h2 id="shortcuts-title">Keyboard shortcuts</h2>
        <button class="close" bind:this={closeButton} aria-label="Close" onclick={() => (open = false)}>
          <X size={16} strokeWidth={2.4} />
        </button>
      </header>
      <div class="cols">
        {#each groups as g (g.title)}
          <section aria-label={g.title}>
            <h3>{g.title}</h3>
            {#each g.rows as r (r.label)}
              <div class="row">
                <span class="label">
                  {r.label}
                  {#if r.isNew}<span class="new">New</span>{/if}
                </span>
                <span class="keys">
                  {#each r.keys as k (k)}<kbd>{k}</kbd>{/each}
                </span>
              </div>
            {/each}
          </section>
        {/each}
      </div>
      <p class="foot">On Windows and Linux, Ctrl takes the place of ⌘.</p>
    </div>
  </div>
{/if}

<style>
  .backdrop {
    position: absolute;
    inset: 0;
    z-index: 8;
    display: grid;
    place-items: center;
    background: rgb(0 0 0 / 0.45);
  }
  .away {
    position: absolute;
    inset: 0;
    border: 0;
    background: transparent;
    cursor: default;
  }
  .sheet {
    position: relative;
    width: min(820px, calc(100vw - 48px));
    box-sizing: border-box;
    padding: 24px;
    border-radius: var(--radius-lg);
    background: rgb(22 22 26 / 0.96);
    border: 1px solid rgb(255 255 255 / 0.1);
    box-shadow: 0 24px 60px rgb(0 0 0 / 0.5);
    color: #fff;
  }
  header {
    display: flex;
    align-items: center;
    justify-content: space-between;
    margin-bottom: 14px;
  }
  h2 {
    margin: 0;
    font: 650 22px/1.2 var(--font-sans);
  }
  .close {
    display: grid;
    place-items: center;
    width: 32px;
    height: 32px;
    border: 0;
    border-radius: 50%;
    background: rgb(255 255 255 / 0.1);
    color: #fff;
    cursor: pointer;
  }
  .close:focus-visible {
    outline: 2px solid #fff;
    outline-offset: 2px;
  }
  .cols {
    display: grid;
    grid-template-columns: 1fr 1fr;
    gap: 0 40px;
  }
  h3 {
    margin: 0 0 6px 4px;
    font: 650 12px/1 var(--font-sans);
    letter-spacing: 0.06em;
    text-transform: uppercase;
    color: rgb(235 235 245 / 0.64);
  }
  .row {
    display: flex;
    align-items: center;
    justify-content: space-between;
    min-height: 36px;
    font: 500 15px/1.2 var(--font-sans);
  }
  .label {
    display: flex;
    align-items: center;
    gap: 8px;
  }
  .new {
    padding: 3px 6px;
    border-radius: 5px;
    background: color-mix(in srgb, var(--mode-accent, #0a84ff) 28%, transparent);
    color: color-mix(in srgb, var(--mode-accent, #0a84ff) 55%, #fff);
    font: 700 10px/1 var(--font-sans);
    letter-spacing: 0.05em;
    text-transform: uppercase;
  }
  .keys {
    display: flex;
    gap: 4px;
  }
  kbd {
    display: inline-grid;
    place-items: center;
    min-width: 24px;
    height: 24px;
    padding: 0 6px;
    box-sizing: border-box;
    border-radius: 6px;
    background: rgb(255 255 255 / 0.14);
    font: 700 12px/1 var(--font-sans);
  }
  .foot {
    margin: 16px 4px 0;
    font: 500 13px/1.3 var(--font-sans);
    color: rgb(235 235 245 / 0.64);
  }
  @media (max-width: 700px) {
    .cols {
      grid-template-columns: 1fr;
    }
  }
</style>
