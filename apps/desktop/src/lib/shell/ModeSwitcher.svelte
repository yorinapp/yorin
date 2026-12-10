<script lang="ts">
  import Icon from '$lib/ds/components/Icon.svelte';
  import { tooltip } from '$lib/ds/components/tooltip.svelte';
  import { setMode } from '$lib/commands';
  import { library } from '$lib/manga/stores.svelte';
  import { mediaLibrary } from '$lib/media/library.svelte';
  import { novelStore } from '$lib/novels/store.svelte';
  import { modes } from '$lib/nav';
  import { settings } from '$lib/settings/settings.svelte';
  import type { ModeId } from '$lib/ds/tokens/tokens.ts';

  /**
   * The sections (Manga · Anime · Movies & TV) as coloured tiles; the current one glows in its colour and the
   * highlight slides between them. Settings › Appearance › Sections layout: one row of compact tiles (horizontal)
   * or a list with each library's count (vertical). A folded sidebar always stacks bare tiles.
   */
  let { collapsed = false }: { collapsed?: boolean } = $props();
  const visible = $derived(modes.filter((m) => settings.value.enabledModes[m.id]));
  const vertical = $derived(collapsed || settings.value.sectionsLayout === 'vertical');
  const index = $derived(
    Math.max(
      0,
      visible.findIndex((m) => m.id === settings.value.mode),
    ),
  );
  const showCounts = $derived(
    settings.value.sectionCounts === 'always' || (settings.value.sectionCounts === 'auto' && vertical),
  );
  const count = (id: ModeId) =>
    id === 'manga'
      ? library.entries.length
      : id === 'novels'
        ? novelStore.entries.length
        : mediaLibrary.entries(id).length;
  const short = (id: ModeId, label: string) => (id === 'movies' ? 'Movies' : label);
</script>

{#if visible.length > 1}
  <div
    class="modes"
    class:vertical
    class:collapsed
    role="radiogroup"
    aria-label="Sections"
    style:--n={visible.length}
    style:--i={index}
    style:--c="var(--mode-{settings.value.mode})"
  >
    <span class="hl" aria-hidden="true"></span>
    {#each visible as m, i (m.id)}
      <button
        type="button"
        role="radio"
        aria-checked={m.id === settings.value.mode}
        aria-label={m.label}
        class:on={m.id === settings.value.mode}
        style:--tile="var(--mode-{m.id})"
        use:tooltip={{
          text: m.label,
          shortcut: `Alt+${i + 1}`,
          side: collapsed ? 'right' : vertical ? 'right' : 'bottom',
        }}
        onclick={() => setMode(m.id)}
      >
        <span class="tile mode-tile"><Icon name={m.id} size={18} stroke={2} /></span>
        {#if !collapsed}
          <span class="name">{vertical ? m.label : short(m.id, m.short)}</span>
          {#if showCounts}<span class="n tabular">{count(m.id)}</span>{/if}
        {/if}
      </button>
    {/each}
  </div>
{/if}

<style>
  .modes {
    position: relative;
    display: grid;
    grid-template-columns: repeat(var(--n), minmax(0, 1fr));
    gap: 6px;
    isolation: isolate;
  }
  .hl {
    position: absolute;
    z-index: -1;
    top: 0;
    bottom: 0;
    left: 0;
    width: calc((100% - (var(--n) - 1) * 6px) / var(--n));
    border-radius: 14px;
    background: var(--color-fill-2);
    box-shadow: 0 0 0 0.5px color-mix(in srgb, var(--c) 30%, transparent);
    transform: translateX(calc(var(--i) * (100% + 6px)));
    transition:
      transform var(--dur-page) var(--ease-lift),
      box-shadow var(--dur-slow);
  }
  button {
    display: flex;
    flex-direction: column;
    align-items: center;
    justify-content: center;
    gap: 6px;
    min-width: 0;
    padding: 8px 2px 7px;
    border: none;
    border-radius: 14px;
    background: none;
    color: var(--color-text-2);
    font-size: 11px;
    font-weight: 700;
    white-space: nowrap;
    transition:
      color var(--dur-base),
      background var(--dur-base);
  }
  button:hover:not(.on) {
    background: var(--color-hover);
    color: var(--color-text);
  }
  button.on {
    color: var(--color-text);
  }
  .tile {
    display: grid;
    place-items: center;
    width: 36px;
    height: 36px;
    border-radius: 12px;
    flex: none;
    box-shadow: inset 0 0 0 1px rgb(255 255 255 / 0.14);
    opacity: 0.82;
    transition:
      transform var(--dur-lift) var(--ease-lift),
      box-shadow var(--dur-slow) var(--ease-out),
      opacity var(--dur-base);
  }
  button:hover .tile {
    transform: rotate(-6deg) scale(1.06);
    opacity: 1;
  }
  button.on .tile {
    opacity: 1;
    box-shadow:
      inset 0 0 0 1px rgb(255 255 255 / 0.18),
      0 6px 18px -4px var(--tile);
  }
  .name {
    max-width: 100%;
    overflow: hidden;
    text-overflow: ellipsis;
  }

  /* Vertical: a list of rows, tile + name + library count. */
  .vertical {
    grid-template-columns: minmax(0, 1fr);
    grid-template-rows: repeat(var(--n), auto);
    gap: 2px;
  }
  .vertical .hl {
    width: auto;
    right: 0;
    bottom: auto;
    height: calc((100% - (var(--n) - 1) * 2px) / var(--n));
    transform: translateY(calc(var(--i) * (100% + 2px)));
  }
  .vertical button {
    flex-direction: row;
    justify-content: flex-start;
    gap: 12px;
    padding: 6px 10px 6px 6px;
    font-size: 14px;
    font-weight: 600;
  }
  .vertical .tile {
    width: 32px;
    height: 32px;
    border-radius: 10px;
  }
  .vertical .name {
    flex: 1;
    text-align: left;
  }
  .n {
    font-size: 11px;
    font-weight: 700;
    color: var(--color-text-3);
  }
  .collapsed button {
    justify-content: center;
    padding: 5px 0;
  }
</style>
