<script lang="ts">
  import Icon from '$lib/ds/components/Icon.svelte';
  import IconButton from '$lib/ds/components/IconButton.svelte';
  import Kbd from '$lib/ds/components/Kbd.svelte';
  import ProgressRing from '$lib/ds/components/ProgressRing.svelte';
  import { tooltip } from '$lib/ds/components/tooltip.svelte';
  import { downloads } from '$lib/downloads/store.svelte';
  import { isMac, platform } from '$lib/platform';
  import { settings } from '$lib/settings/settings.svelte';
  import { ui } from '$lib/stores/ui.svelte';
  import WindowControls from './WindowControls.svelte';

  /** The content column's toolbar: history, the ⌘K field, quiet status on the right. Draggable. */
  let {
    scrolled = false,
    sidebarHidden = false,
    overHero = false,
  }: { scrolled?: boolean; sidebarHidden?: boolean; overHero?: boolean } = $props();
  // The real queue (it used to read the design mock, which always showed "2 downloading" at 46 %): only items
  // transferring right now, with their mean progress.
  const active = $derived(downloads.transfers);
  const dlProgress = $derived(downloads.transferProgress);
</script>

<header
  class="bar"
  class:scrolled
  class:hero={overHero && !scrolled}
  class:inset={isMac && sidebarHidden}
  data-tauri-drag-region
>
  <div class="left">
    <IconButton icon="back" label="Back" shortcut="Mod+[" onclick={() => history.back()} />
    <IconButton icon="forward" label="Forward" shortcut="Mod+]" onclick={() => history.forward()} />
  </div>

  <button type="button" class="jump" onclick={() => ui.openPalette()} aria-label="Search or jump to">
    <Icon name="search" size={15} stroke={2} />
    <span>Search or jump to…</span>
    <Kbd combo="Mod+K" />
  </button>

  <div class="right" data-tauri-drag-region>
    {#if active.length}
      <a
        href="/downloads"
        class="dl"
        aria-label="{active.length} downloading"
        use:tooltip={`${active.length} downloading`}
      >
        <ProgressRing
          value={dlProgress}
          size={22}
          stroke={2.5}
          color="var(--mode-accent, var(--color-primary))"
        >
          <Icon name="downloads" size={11} stroke={2.4} />
        </ProgressRing>
      </a>
    {/if}
    <IconButton
      icon={settings.scheme === 'dark' ? 'sun' : 'moon'}
      label={settings.scheme === 'dark' ? 'Light appearance' : 'Dark appearance'}
      shortcut="Shift+Mod+L"
      onclick={() => settings.set('themeMode', settings.scheme === 'dark' ? 'light' : 'dark')}
    />
    {#if platform !== 'macos'}<WindowControls />{/if}
  </div>
</header>

<style>
  .bar {
    --page-x-bar: 14px;
    position: sticky;
    top: 0;
    z-index: 50;
    height: var(--layout-titlebar);
    display: grid;
    grid-template-columns: 1fr minmax(240px, 460px) 1fr;
    align-items: center;
    gap: 16px;
    padding: 0 var(--page-x-bar);
    background: transparent;
    transition:
      background var(--dur-base),
      box-shadow var(--dur-base);
  }
  /* macOS with the sidebar folded: keep clear of the traffic lights that overhang it. */
  .bar.inset {
    padding-left: 24px;
  }
  .bar.scrolled {
    background: var(--glass-bg-strong);
    backdrop-filter: var(--glass-blur);
    -webkit-backdrop-filter: var(--glass-blur);
    box-shadow: 0 0.5px 0 var(--color-separator);
  }
  /* Over a hero image: light glyphs and dark glass, whatever the theme. */
  .hero {
    color: #fff;
    --color-text: #fff;
    --color-text-2: rgb(255 255 255 / 0.85);
    --color-text-3: rgb(255 255 255 / 0.72);
    --color-hover: rgb(255 255 255 / 0.14);
    --color-fill: rgb(255 255 255 / 0.14);
    --color-fill-2: rgb(255 255 255 / 0.22);
    --color-separator: rgb(255 255 255 / 0.2);
    --glass-bg: var(--scrim-glass);
    --glass-bg-strong: var(--scrim-glass-strong);
    --glass-edge: rgb(255 255 255 / 0.14);
  }
  .left,
  .right {
    display: flex;
    align-items: center;
    gap: 4px;
  }
  /* The history buttons and quiet status sit on small glass squares, as in the hero mockup. */
  .left :global(button),
  .right > :global(button) {
    border-radius: 10px;
    background: var(--glass-bg);
    backdrop-filter: var(--glass-blur);
    -webkit-backdrop-filter: var(--glass-blur);
  }
  .left :global(button:hover),
  .right > :global(button:hover) {
    background: var(--glass-bg-strong);
  }
  .scrolled .left :global(button),
  .scrolled .right > :global(button) {
    background: transparent;
    backdrop-filter: none;
    -webkit-backdrop-filter: none;
  }
  .scrolled .left :global(button:hover),
  .scrolled .right > :global(button:hover) {
    background: var(--color-hover);
  }
  .right {
    justify-content: flex-end;
    gap: 6px;
    height: 100%;
  }
  .jump {
    display: flex;
    align-items: center;
    gap: 10px;
    height: 36px;
    padding: 0 7px 0 12px;
    border: 1px solid var(--glass-edge);
    border-radius: 12px;
    background: var(--glass-bg);
    backdrop-filter: var(--glass-blur);
    -webkit-backdrop-filter: var(--glass-blur);
    color: var(--color-text-2);
    font-size: 13px;
    font-weight: 500;
    transition:
      background var(--dur-fast),
      color var(--dur-fast),
      border-color var(--dur-fast),
      transform var(--dur-lift) var(--ease-lift);
  }
  .jump:hover {
    background: var(--glass-bg-strong);
    color: var(--color-text);
  }
  .jump:active {
    transform: scale(0.99);
  }
  .jump span {
    flex: 1;
    text-align: left;
  }
  .dl {
    display: grid;
    place-items: center;
    width: 32px;
    height: 32px;
    border-radius: 10px;
    color: var(--color-text-2);
    background: var(--glass-bg);
    backdrop-filter: var(--glass-blur);
    -webkit-backdrop-filter: var(--glass-blur);
  }
  .dl:hover {
    background: var(--glass-bg-strong);
  }
</style>
