<script lang="ts">
  import Icon from '$lib/ds/components/Icon.svelte';
  import { tooltip } from '$lib/ds/components/tooltip.svelte';
  import { setMode } from '$lib/commands';
  import { modes } from '$lib/nav';
  import { settings } from '$lib/settings/settings.svelte';
  import { library } from '$lib/manga/stores.svelte';
  import { mediaLibrary } from '$lib/media/library.svelte';
  import { novelStore } from '$lib/novels/store.svelte';
  import type { ModeId } from '$lib/ds/tokens/tokens.ts';

  /** Manga · Anime · Movies & TV. Each tile glows in its mode's colour; the highlight slides between them. */
  let { collapsed = false, vertical = false }: { collapsed?: boolean; vertical?: boolean } = $props();
  /** Titles in each library, as the Tiles style shows them. */
  const showCounts = $derived(
    settings.value.sectionCounts === 'always' || (settings.value.sectionCounts === 'auto' && vertical),
  );
  const count = (id: ModeId) =>
    id === 'manga'
      ? library.entries.length
      : id === 'novels'
        ? novelStore.entries.length
        : mediaLibrary.entries(id).length;
  const visible = $derived(modes.filter((m) => settings.value.enabledModes[m.id]));
  const index = $derived(
    Math.max(
      0,
      visible.findIndex((m) => m.id === settings.value.mode),
    ),
  );
</script>

{#if visible.length > 1}
  <div
    class="modes"
    class:collapsed
    class:vertical={vertical && !collapsed}
    style:--tile-h={showCounts ? '60px' : '50px'}
    role="radiogroup"
    aria-label="Mode"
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
        class:on={m.id === settings.value.mode}
        style:--mc="var(--mode-{m.id})"
        use:tooltip={{
          text: m.label,
          shortcut: `Alt+${i + 1}`,
          side: collapsed || vertical ? 'right' : 'bottom',
        }}
        onclick={() => setMode(m.id)}
      >
        <Icon name={m.id} size={collapsed ? 18 : 17} stroke={2} />
        {#if !collapsed}<span>{m.short}</span>{#if showCounts}<span class="n tabular">
              {count(m.id)}
            </span>{/if}{/if}
      </button>
    {/each}
  </div>
{/if}

<style>
  .modes {
    position: relative;
    display: grid;
    grid-template-columns: repeat(var(--n), 1fr);
    gap: 2px;
    padding: 3px;
    border-radius: 13px;
    background: var(--color-fill);
    isolation: isolate;
  }
  .hl {
    position: absolute;
    z-index: -1;
    top: 3px;
    bottom: 3px;
    left: 3px;
    width: calc((100% - 6px - (var(--n) - 1) * 2px) / var(--n));
    border-radius: 10px;
    background: var(--color-elevated);
    box-shadow:
      0 1px 3px rgb(0 0 0 / 0.1),
      0 0 0 0.5px color-mix(in srgb, var(--c) 30%, transparent),
      0 6px 18px -8px color-mix(in srgb, var(--c) 70%, transparent);
    transform: translateX(calc(var(--i) * (100% + 2px)));
    transition:
      transform var(--dur-page) var(--ease-spring),
      box-shadow var(--dur-slow);
  }
  button {
    display: flex;
    flex-direction: column;
    align-items: center;
    justify-content: center;
    gap: 3px;
    height: var(--tile-h, 50px);
    padding: 0 2px;
    border: none;
    border-radius: 10px;
    background: none;
    color: var(--color-text-2);
    font-size: 11px;
    font-weight: 600;
    white-space: nowrap;
    transition: color var(--dur-base);
  }
  button:hover {
    color: var(--color-text);
  }
  button.on {
    color: var(--mc);
  }
  button.on span:not(.n) {
    color: var(--color-text);
  }
  .collapsed {
    grid-template-columns: 1fr;
    grid-template-rows: repeat(var(--n), 1fr);
  }
  .collapsed .hl {
    width: auto;
    right: 3px;
    height: calc((100% - 6px - (var(--n) - 1) * 2px) / var(--n));
    bottom: auto;
    transform: translateY(calc(var(--i) * (100% + 2px)));
  }
  .collapsed button {
    height: 40px;
  }
  /* Vertical: the same bar as a list, icon and name side by side. */
  .vertical {
    grid-template-columns: 1fr;
    grid-template-rows: repeat(var(--n), 1fr);
  }
  .vertical .hl {
    width: auto;
    right: 3px;
    height: calc((100% - 6px - (var(--n) - 1) * 2px) / var(--n));
    bottom: auto;
    transform: translateY(calc(var(--i) * (100% + 2px)));
  }
  .n {
    font-size: 10px;
    font-weight: 600;
    color: var(--color-text-3);
    line-height: 1;
  }
  .vertical .n {
    margin-left: auto;
    font-size: 11.5px;
  }
  .vertical button {
    flex-direction: row;
    justify-content: flex-start;
    gap: 10px;
    height: 38px;
    padding: 0 12px;
    font-size: 13px;
  }
</style>
