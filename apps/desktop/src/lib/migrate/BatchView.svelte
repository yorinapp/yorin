<script lang="ts">
  import { goto } from '$app/navigation';
  import { onDestroy, onMount } from 'svelte';
  import type { SourceInfo } from '$lib/api/types';
  import Button from '$lib/ds/components/Button.svelte';
  import Icon from '$lib/ds/components/Icon.svelte';
  import ProgressBar from '$lib/ds/components/ProgressBar.svelte';
  import Sheet from '$lib/ds/components/Sheet.svelte';
  import Page from '$lib/components/Page.svelte';
  import ConfirmSheet from '$lib/manga/ConfirmSheet.svelte';
  import Cover from '$lib/manga/Cover.svelte';
  import { plural } from '$lib/manga/format';
  import { BatchModel, SEARCH_CONCURRENCY } from './batch.svelte';
  import { summaryText } from './logic';
  import Results from './Results.svelte';
  import type { Item, Series } from './queue';
  import { batchServices } from './runner';

  /** One row per series with the best match found, then "Migrate all" with progress and a summary. */
  let { series, sources }: { series: Series[]; sources: SourceInfo[] } = $props();

  // svelte-ignore state_referenced_locally
  const model = new BatchModel(series, sources, batchServices());
  let manual = $state<Item | null>(null);
  let manualOpen = $state(false);
  let confirmingCancel = $state(false);

  onMount(() => void model.startSearching());
  onDestroy(() => {
    model.stopSearching();
    model.cancelMigration();
  });

  const migrating = $derived(model.phase === 'migrating');
  const readyCount = $derived(model.ready.length);
  const skippedCount = $derived(model.items.filter((i) => i.skipped).length);
  const missing = $derived(model.total - model.found);

  function pick(item: Item) {
    manual = item;
    manualOpen = true;
  }
</script>

<Page title="Batch migration" eyebrow="Migration" width="narrow">
  <section class="head" aria-live="polite">
    {#if model.phase === 'finished'}
      {@const s = model.summary}
      <h2 class="t-title3">{model.cancelled ? 'Migration stopped' : 'Migration finished'}</h2>
      <div class="stats">
        <div><strong class="ok">{s.migrated}</strong><span class="t-2">Migrated</span></div>
        <div><strong>{s.skipped}</strong><span class="t-2">Skipped</span></div>
        <div><strong class:bad={s.failed > 0}>{s.failed}</strong><span class="t-2">Failed</span></div>
      </div>
      <div class="btns">
        {#if s.failed > 0}
          <Button
            variant="secondary"
            onclick={() => {
              model.retryFailed();
              void model.migrateAll();
            }}
          >
            Retry {s.failed} failed
          </Button>
        {/if}
        <Button variant="secondary" onclick={() => model.backToList()}>Back to list</Button>
      </div>
    {:else}
      <h2 class="t-title3">Found {model.found} of {model.total}</h2>
      {#if model.searching}
        <ProgressBar value={model.searched / Math.max(model.total, 1)} label="Searching" />
        <p class="t-2">
          Searching {plural(sources.length, 'source')} in order, {SEARCH_CONCURRENCY} series at a time…
        </p>
      {:else}
        <p class="t-2">
          {[
            missing > 0 ? `${missing} without a match` : null,
            skippedCount > 0 ? `${skippedCount} skipped` : null,
            'change a series’ match or skip it before you migrate',
          ]
            .filter(Boolean)
            .join(' · ')}
        </p>
      {/if}
    {/if}
  </section>

  <ul class="list">
    {#each model.items as item (item.series.id)}
      <li class="row" class:skipped={item.skipped}>
        <div class="side">
          <span class="cv"><Cover src={item.series.thumbnailUrl} title={item.series.title} /></span>
          <span class="text">
            <span class="ti">{item.series.title}</span>
            {#if item.series.chapters !== undefined}
              <span class="t-2 sm">{plural(item.series.chapters, 'chapter')}</span>
            {/if}
          </span>
        </div>
        <span class="arrow" aria-hidden="true"><Icon name="forward" size={16} stroke={2.2} /></span>
        <div class="side match">
          {#if item.search === 'waiting'}
            <span class="t-2">Waiting…</span>
          {:else if item.search === 'searching'}
            <span class="t-2">Searching…</span>
          {:else if item.search === 'found' && item.candidate}
            <span class="cv"><Cover src={item.candidate.thumbnailUrl} title={item.candidate.title} /></span>
            <span class="text">
              <span class="ti">Match: {item.candidate.title} on {item.candidate.sourceName}</span>
              <span class="t-2 sm">
                {item.candidate.chapters ? summaryText(item.candidate.chapters) : 'counting chapters…'}
              </span>
              {#if item.outcome === 'failed' && item.error}
                <span class="sm bad" role="alert">{item.error}</span>
              {/if}
            </span>
          {:else}
            <button
              type="button"
              class="nomatch"
              disabled={migrating || item.outcome === 'migrated'}
              onclick={() => pick(item)}
            >
              <strong>No match</strong>
              <span class="t-2 sm">click to search manually</span>
            </button>
          {/if}
        </div>
        <div class="state">
          {#if item.skipped}
            <span class="t-2 mark">Skipped</span>
          {:else if item.outcome === 'migrating'}
            <span class="t-2 mark">Migrating…</span>
          {:else if item.outcome === 'migrated'}
            <span class="ok" title="Migrated"><Icon name="check-circle" size={20} stroke={2} /></span>
            <span class="sr">Migrated</span>
          {:else if item.outcome === 'failed'}
            <span class="bad" title="Failed"><Icon name="alert" size={20} stroke={2} /></span>
            <span class="sr">Failed</span>
          {/if}
        </div>
        {#if item.outcome !== 'migrated'}
          <div class="acts">
            <Button size="sm" variant="ghost" disabled={migrating} onclick={() => pick(item)}>
              {item.candidate ? 'Change match' : 'Search manually'}
            </Button>
            <Button
              size="sm"
              variant="ghost"
              disabled={migrating}
              onclick={() => model.setSkipped(item.series.id, !item.skipped)}
            >
              {item.skipped ? 'Unskip' : 'Skip'}
            </Button>
          </div>
        {/if}
      </li>
    {/each}
  </ul>
</Page>

<div class="dock">
  {#if model.phase === 'matching'}
    {#if model.searching}
      <Button variant="secondary" onclick={() => model.stopSearching()}>Stop searching</Button>
    {/if}
    <Button
      variant="primary"
      size="lg"
      disabled={readyCount === 0 || model.searching}
      onclick={() => void model.migrateAll()}
    >
      {readyCount === 1 ? 'Migrate 1 series' : `Migrate all ${readyCount}`}
    </Button>
  {:else if model.phase === 'finished'}
    <Button variant="primary" size="lg" onclick={() => goto('/migrate')}>Done</Button>
  {/if}
</div>

<Sheet open={migrating} label="Migrating" width={380} dismissible={false}>
  <div class="prog">
    <h2 class="t-title3 tabular">
      Migrating {Math.min(model.migratedInRun + 1, model.runTotal)} of {model.runTotal}
    </h2>
    <ProgressBar value={model.migratedInRun / Math.max(model.runTotal, 1)} label="Migrating" />
    <p class="t-2">Keep Yorin open until it finishes.</p>
    <Button variant="secondary" disabled={model.cancelled} onclick={() => (confirmingCancel = true)}>
      {model.cancelled ? 'Stopping…' : 'Cancel'}
    </Button>
  </div>
</Sheet>

<ConfirmSheet
  bind:open={confirmingCancel}
  title="Stop migrating?"
  message="Series already migrated stay migrated. The ones running now finish first."
  confirm="Stop"
  onconfirm={() => model.cancelMigration()}
/>

<Sheet bind:open={manualOpen} label="Search manually" width={960} height="80vh">
  {#if manual}
    {@const target = manual}
    <Results
      series={target.series}
      {sources}
      onpick={(card, source) => {
        manualOpen = false;
        void model.choose(target.series.id, card, source);
      }}
    />
  {/if}
</Sheet>

<style>
  .head {
    display: flex;
    flex-direction: column;
    gap: 8px;
    padding: 16px 18px;
    border-radius: var(--radius-lg);
    background: var(--color-card);
    box-shadow: inset 0 0 0 1px var(--color-hairline);
  }
  .head h2,
  .head p {
    margin: 0;
  }
  .stats {
    display: flex;
    gap: 28px;
  }
  .stats div {
    display: flex;
    flex-direction: column;
  }
  .stats strong {
    font-size: 24px;
  }
  .btns {
    display: flex;
    gap: 8px;
  }
  .ok {
    color: var(--sys-green, #2a9d4a);
  }
  .bad {
    color: var(--sys-red, #d33);
  }
  .list {
    list-style: none;
    margin: 0;
    padding: 0 0 88px;
    display: flex;
    flex-direction: column;
    gap: 6px;
  }
  .row {
    display: grid;
    grid-template-columns: minmax(0, 1fr) 16px minmax(0, 1.2fr) 84px auto;
    align-items: center;
    gap: 12px;
    padding: 8px 12px;
    border-radius: var(--radius-lg);
    background: var(--color-card);
    box-shadow: inset 0 0 0 1px var(--color-hairline);
  }
  .row.skipped .side,
  .row.skipped .arrow {
    opacity: 0.45;
  }
  .side {
    display: flex;
    align-items: center;
    gap: 10px;
    min-width: 0;
  }
  .cv {
    width: 34px;
    flex: none;
  }
  .text {
    display: flex;
    flex-direction: column;
    min-width: 0;
  }
  .ti {
    font-size: 13px;
    font-weight: 600;
  }
  .sm {
    font-size: 11.5px;
  }
  .arrow {
    color: var(--color-text-3);
  }
  .state {
    display: flex;
    align-items: center;
    justify-content: center;
  }
  .mark {
    font-weight: 600;
  }
  .acts {
    display: flex;
    gap: 2px;
  }
  .nomatch {
    display: flex;
    flex-direction: column;
    text-align: left;
    border: none;
    background: none;
    color: inherit;
    padding: 2px 4px;
    border-radius: 8px;
  }
  .nomatch strong {
    color: var(--sys-orange, #e58a00);
    font-size: 13px;
  }
  .sr {
    position: absolute;
    width: 1px;
    height: 1px;
    overflow: hidden;
    clip-path: inset(50%);
  }
  .dock {
    position: fixed;
    z-index: 120;
    left: 0;
    right: 0;
    bottom: 22px;
    display: flex;
    justify-content: center;
    gap: 10px;
    pointer-events: none;
  }
  .dock :global(button) {
    pointer-events: auto;
  }
  .prog {
    display: flex;
    flex-direction: column;
    gap: 12px;
    text-align: center;
  }
  .prog h2,
  .prog p {
    margin: 0;
  }
</style>
