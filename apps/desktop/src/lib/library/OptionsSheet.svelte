<script lang="ts" module>
  export type OptionsTab = 'filter' | 'sort' | 'display';
</script>

<script lang="ts">
  import type { Snippet } from 'svelte';
  import Button from '$lib/ds/components/Button.svelte';
  import IconButton from '$lib/ds/components/IconButton.svelte';
  import Segmented from '$lib/ds/components/Segmented.svelte';
  import Sheet from '$lib/ds/components/Sheet.svelte';

  /**
   * The libraries' Filter · Sort · Display sheet, sized for desktop screens: tabs on top, a roomy body of grouped
   * cards (`.panel`, styled here for both libraries), and a footer with the tab's summary and Done. Choices save
   * as they change.
   */
  let {
    open = $bindable(false),
    tab = $bindable<OptionsTab>('filter'),
    subtitle,
    oncustomize,
    footer,
    children,
  }: {
    open?: boolean;
    tab?: OptionsTab;
    subtitle?: string;
    /** Opens the Customize sheet (quick filters, panels, Home rows). */
    oncustomize?: () => void;
    /** The footer's left side (e.g. "3 filters on · Clear"). */
    footer?: Snippet;
    children: Snippet;
  } = $props();
</script>

<Sheet bind:open label="Library: filter, sort and display" width={1000} height="80vh" padded={false}>
  <div class="lsheet">
    <header>
      <div class="titles">
        <h2 class="t-title3">Library</h2>
        {#if subtitle}<p class="t-footnote t-2">{subtitle}</p>{/if}
      </div>
      <div class="tabs">
        <Segmented
          label="Section"
          bind:value={tab}
          options={[
            { value: 'filter', label: 'Filter', icon: 'filter' },
            { value: 'sort', label: 'Sort', icon: 'sort' },
            { value: 'display', label: 'Display', icon: 'grid' },
          ]}
        />
      </div>
      <div class="end">
        {#if oncustomize}
          <Button size="sm" variant="ghost" icon="sliders" onclick={oncustomize}>Customize</Button>
        {/if}
        <IconButton icon="close" label="Close" onclick={() => (open = false)} />
      </div>
    </header>
    <div class="body" data-tab={tab}>
      {@render children()}
    </div>
    <footer>
      <div class="left">{@render footer?.()}</div>
      <Button variant="primary" onclick={() => (open = false)}>Done</Button>
    </footer>
  </div>
</Sheet>

<style>
  .lsheet {
    display: flex;
    flex-direction: column;
    height: 100%;
    min-height: 0;
  }
  header {
    display: grid;
    grid-template-columns: 1fr auto 1fr;
    align-items: center;
    gap: 16px;
    padding: 18px 20px 14px 26px;
    border-bottom: 0.5px solid var(--color-separator);
  }
  .titles {
    display: flex;
    flex-direction: column;
    min-width: 0;
  }
  .titles p {
    white-space: nowrap;
    overflow: hidden;
    text-overflow: ellipsis;
  }
  .tabs {
    min-width: 320px;
  }
  .end {
    display: flex;
    align-items: center;
    justify-content: flex-end;
    gap: 6px;
  }
  .body {
    flex: 1;
    min-height: 0;
    overflow-y: auto;
    padding: 20px 26px 24px;
  }
  footer {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 12px;
    padding: 12px 20px 14px 26px;
    border-top: 0.5px solid var(--color-separator);
  }
  .left {
    display: flex;
    align-items: center;
    gap: 10px;
    min-width: 0;
    font-size: 13px;
    color: var(--color-text-2);
  }
  @media (max-width: 760px) {
    header {
      grid-template-columns: 1fr auto;
    }
    .tabs {
      grid-column: 1 / -1;
      grid-row: 2;
      min-width: 0;
    }
  }

  /* ── Shared by both libraries' tabs ── */
  .lsheet :global(.cols) {
    display: grid;
    gap: 16px;
    align-items: start;
  }
  .lsheet :global(.cols.filter) {
    grid-template-columns: minmax(320px, 1.15fr) minmax(280px, 1.1fr) minmax(290px, 1fr);
    height: 100%;
    align-items: stretch;
  }
  .lsheet :global(.cols.filter.duo) {
    grid-template-columns: repeat(2, minmax(0, 1fr));
  }
  .lsheet :global(.cols.two) {
    grid-template-columns: repeat(2, minmax(0, 1fr));
  }
  .lsheet :global(.cols.three) {
    grid-template-columns: repeat(3, minmax(0, 1fr));
  }
  @media (max-width: 900px) {
    .lsheet :global(.cols.filter),
    .lsheet :global(.cols.three) {
      grid-template-columns: repeat(2, minmax(0, 1fr));
      height: auto;
    }
  }
  @media (max-width: 640px) {
    .lsheet :global(.cols.filter),
    .lsheet :global(.cols.two),
    .lsheet :global(.cols.three) {
      grid-template-columns: 1fr;
    }
  }
  .lsheet :global(.panel) {
    display: flex;
    flex-direction: column;
    min-height: 0;
    border-radius: var(--radius-lg);
    background: var(--color-card);
    box-shadow: 0 0 0 0.5px var(--color-hairline);
    overflow: hidden;
  }
  .lsheet :global(.panel-head) {
    display: flex;
    align-items: center;
    gap: 8px;
    min-height: 46px;
    padding: 10px 14px 8px 16px;
  }
  .lsheet :global(.panel-head h3) {
    flex: 1;
    margin: 0;
    font-size: 14px;
    font-weight: 700;
  }
  .lsheet :global(.panel-head .count) {
    font-size: 12px;
    color: var(--color-text-3);
  }
  .lsheet :global(.panel-body) {
    display: flex;
    flex-direction: column;
    min-height: 0;
    overflow-y: auto;
    padding: 0 6px 6px;
  }
  .lsheet :global(.panel-note) {
    padding: 2px 16px 14px;
    font-size: 12px;
    color: var(--color-text-3);
  }
  .lsheet :global(.prow) {
    display: flex;
    align-items: center;
    gap: 12px;
    min-height: 44px;
    padding: 4px 10px;
    border: none;
    border-radius: 10px;
    background: none;
    text-align: left;
    font-size: 14px;
    color: var(--color-text);
  }
  .lsheet :global(button.prow:hover) {
    background: var(--color-hover);
  }
  .lsheet :global(.prow .lbl) {
    flex: 1;
    min-width: 6.6em;
    white-space: nowrap;
    overflow: hidden;
    text-overflow: ellipsis;
  }
  .lsheet :global(.prow .n) {
    font-size: 12px;
    color: var(--color-text-3);
    font-variant-numeric: tabular-nums;
  }
  .lsheet :global(.box) {
    width: 18px;
    height: 18px;
    flex: none;
    border-radius: 5px;
    display: grid;
    place-items: center;
    box-shadow: inset 0 0 0 1.5px var(--color-text-3);
    color: var(--mode-on, #fff);
  }
  .lsheet :global(.box.round) {
    border-radius: 50%;
  }
  .lsheet :global(.box.on) {
    background: var(--mode-accent, var(--color-primary));
    box-shadow: none;
  }
  .lsheet :global(.opts) {
    display: grid;
    grid-template-columns: repeat(auto-fill, minmax(170px, 1fr));
    gap: 8px;
    padding: 0 12px 12px;
  }
  .lsheet :global(.opt) {
    display: flex;
    align-items: center;
    gap: 10px;
    min-height: 54px;
    padding: 0 14px;
    border: none;
    border-radius: 14px;
    background: var(--color-fill);
    text-align: left;
    font-size: 14px;
    font-weight: 600;
    color: var(--color-text);
    transition:
      background var(--dur-fast),
      transform var(--dur-lift) var(--ease-lift);
  }
  .lsheet :global(.opt:hover) {
    background: var(--color-fill-2);
  }
  .lsheet :global(.opt:active) {
    transform: scale(0.98);
  }
  .lsheet :global(.opt.on) {
    background: color-mix(in srgb, var(--mode-accent, var(--color-primary)) 16%, var(--color-card));
    box-shadow: inset 0 0 0 1.5px var(--mode-accent, var(--color-primary));
  }
  .lsheet :global(.opt .lbl) {
    flex: 1;
  }
  .lsheet :global(.opt .dir) {
    display: inline-flex;
    align-items: center;
    gap: 4px;
    font-size: 12px;
    color: var(--mode-accent, var(--color-accent-text));
  }
  .lsheet :global(.trow) {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 12px;
    min-height: 48px;
    padding: 4px 16px;
    border-top: 0.5px solid var(--color-separator);
    font-size: 14px;
  }
  .lsheet :global(.pad) {
    display: flex;
    flex-direction: column;
    gap: 12px;
    padding: 0 16px 16px;
  }
</style>
