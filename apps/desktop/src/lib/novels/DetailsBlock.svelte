<script lang="ts">
  import { api } from '$lib/api';
  import Button from '$lib/ds/components/Button.svelte';
  import Icon from '$lib/ds/components/Icon.svelte';
  import Skeleton from '$lib/ds/components/Skeleton.svelte';
  import type { NovelDetails } from './api';
  import type { Merged } from './details';

  /**
   * The title page's side "Details" card: rating stars, pages, first published, publisher, series, ISBN, and where it
   * comes from (a link to the catalog). The quiet states are a short card: no match yet ("Find details"), unlinked,
   * offline ("Retry"). Everything is optional: only the rows the catalog has are shown.
   */
  let {
    phase,
    merged,
    details,
    manual = false,
    onfind,
    onretry,
  }: {
    phase: 'loading' | 'linked' | 'none' | 'unlinked' | 'error';
    merged: Merged | null;
    details: NovelDetails | null;
    manual?: boolean;
    onfind: () => void;
    onretry: () => void;
  } = $props();
</script>

{#if phase === 'loading'}
  <section class="details" aria-label="Details" aria-busy="true">
    <h2>Details</h2>
    <div class="skel">
      <Skeleton width="120px" height="16px" />
      <Skeleton width="220px" height="14px" />
      <Skeleton width="180px" height="14px" />
      <Skeleton width="140px" height="14px" />
    </div>
  </section>
{:else if phase === 'linked' && merged && details}
  <section class="details" aria-label="Details">
    <h2>Details</h2>
    {#if merged.stars}
      <div class="stars" role="img" aria-label="{details.rating?.toFixed(1)} out of 5">
        {#each [0, 1, 2, 3, 4] as i (i)}
          <span
            class="star"
            class:on={i < merged.stars.full}
            class:half={i === merged.stars.full && merged.stars.half}
          >
            <Icon name="star" size={16} stroke={1.8} />
          </span>
        {/each}
      </div>
    {/if}
    {#if merged.rows.length}
      <dl>
        {#each merged.rows as r (r.label)}
          <dt>{r.label}</dt>
          <dd class="tabular">{r.value}</dd>
        {/each}
      </dl>
    {/if}
    <p class="src">
      {#if details.linkUrl}
        <button type="button" class="from" onclick={() => void api.openExternal(details.linkUrl!)}>
          {merged.source}<Icon name="external" size={12} stroke={2} />
        </button>
      {:else}
        {merged.source}
      {/if}
      <span class="t-3">· {manual ? 'your match' : 'matched automatically'}: “{details.title}”</span>
    </p>
  </section>
{:else if phase === 'error'}
  <section class="quiet" aria-label="Details">
    <h2>Details</h2>
    <span class="t-2">Details from catalogs are unavailable right now.</span>
    <Button size="sm" variant="ghost" icon="refresh" onclick={onretry}>Retry</Button>
  </section>
{:else}
  <section class="quiet" aria-label="Details">
    <h2>Details</h2>
    <span class="t-2">
      {phase === 'unlinked' ? 'Details are unlinked.' : 'No details from catalogs yet.'}
    </span>
    <Button size="sm" variant="secondary" icon="search" onclick={onfind}>Find details</Button>
  </section>
{/if}

<style>
  .details,
  .quiet {
    display: flex;
    flex-direction: column;
    gap: 12px;
    padding: 18px 20px;
    border-radius: var(--radius-lg, 14px);
    background: var(--color-fill);
    box-shadow: 0 0 0 1px var(--color-hairline);
  }
  h2 {
    margin: 0;
    font-size: 16px;
    font-weight: 600;
  }
  .skel {
    display: flex;
    flex-direction: column;
    gap: 10px;
  }
  .stars {
    display: flex;
    gap: 2px;
    color: var(--color-text-3);
  }
  .star.on {
    color: var(--mode-novels, var(--color-accent));
  }
  .star.on :global(svg) {
    fill: currentColor;
  }
  .star.half {
    color: var(--mode-novels, var(--color-accent));
  }
  .star.half :global(svg) {
    fill: color-mix(in srgb, currentColor 45%, transparent);
  }
  dl {
    margin: 0;
    display: grid;
    grid-template-columns: max-content 1fr;
    gap: 8px 18px;
    font-size: 14px;
  }
  dt {
    color: var(--color-text-2);
    font-weight: 600;
  }
  dd {
    margin: 0;
    color: var(--color-text);
    overflow-wrap: anywhere;
  }
  .src {
    margin: 2px 0 0;
    font-size: 12px;
    color: var(--color-text-2);
  }
  .from {
    display: inline-flex;
    align-items: center;
    gap: 4px;
    border: none;
    background: none;
    padding: 0;
    font: inherit;
    font-weight: 700;
    color: var(--mode-text, var(--color-accent-text));
    cursor: pointer;
  }
  .quiet {
    align-items: flex-start;
    font-size: 14px;
  }
  .t-2 {
    color: var(--color-text-2);
  }
  .t-3 {
    color: var(--color-text-3);
  }
</style>
