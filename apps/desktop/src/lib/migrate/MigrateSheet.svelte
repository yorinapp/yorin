<script lang="ts">
  import Button from '$lib/ds/components/Button.svelte';
  import Icon from '$lib/ds/components/Icon.svelte';
  import Sheet from '$lib/ds/components/Sheet.svelte';
  import Toggle from '$lib/ds/components/Toggle.svelte';
  import { settings } from '$lib/settings/settings.svelte';
  import type { CandidateChapters } from './search.svelte';
  import {
    hasFlag,
    summaryText,
    withFlag,
    MIGRATE_CATEGORIES,
    MIGRATE_CHAPTERS,
    MIGRATE_TRACKING,
    type ChapterSummary,
  } from './logic';

  /** The migration options: From and To with chapter counts, what to carry over, then Migrate or Copy. */
  let {
    open = $bindable(false),
    fromTitle,
    toTitle,
    toSource,
    current,
    target,
    busy = false,
    error = null,
    onconfirm,
  }: {
    open?: boolean;
    fromTitle: string;
    toTitle: string;
    toSource: string;
    current: ChapterSummary | null;
    target: CandidateChapters | undefined;
    busy?: boolean;
    error?: string | null;
    onconfirm: (replace: boolean) => void;
  } = $props();

  const flags = $derived(settings.value.migrateFlags);
  const rows = [
    { bit: MIGRATE_CHAPTERS, label: 'Chapters' },
    { bit: MIGRATE_CATEGORIES, label: 'Categories' },
    { bit: MIGRATE_TRACKING, label: 'Tracking' },
  ];
  const targetDetail = $derived(
    target?.state === 'loaded'
      ? summaryText(target.summary)
      : target?.state === 'failed'
        ? 'Chapters unavailable'
        : 'Counting chapters…',
  );
</script>

<Sheet bind:open label="Migration" width={460} dismissible={!busy}>
  <div class="c">
    <h2 class="t-title3">Migration</h2>

    <dl class="fromto">
      <div>
        <dt class="t-2">From</dt>
        <dd>
          <strong>{fromTitle}</strong>
          {#if current}<span class="t-2">{summaryText(current)}</span>{/if}
        </dd>
      </div>
      <div>
        <dt class="t-2">To</dt>
        <dd>
          <strong>{toTitle}</strong>
          <span class="t-2">{toSource}</span>
          <span class="t-2">{targetDetail}</span>
        </dd>
      </div>
    </dl>

    <h3 class="sub">Carry over</h3>
    <div class="flags">
      {#each rows as r (r.bit)}
        <div class="flag">
          <span>{r.label}</span>
          <Toggle
            label={r.label}
            disabled={busy}
            checked={hasFlag(flags, r.bit)}
            onchange={(on) => settings.set('migrateFlags', withFlag(flags, r.bit, on))}
          />
        </div>
      {/each}
    </div>

    {#if error}
      <p class="err" role="alert"><Icon name="alert" size={16} stroke={2} /> {error}</p>
    {/if}

    <div class="buttons">
      <Button variant="primary" loading={busy} disabled={busy} data-autofocus onclick={() => onconfirm(true)}>
        {busy ? 'Migrating…' : 'Migrate'}
      </Button>
      <Button variant="secondary" disabled={busy} onclick={() => onconfirm(false)}>Copy</Button>
      <Button variant="ghost" disabled={busy} onclick={() => (open = false)}>Cancel</Button>
    </div>
    <p class="t-2 foot">Migrate removes the old entry from your library; Copy keeps both.</p>
  </div>
</Sheet>

<style>
  .c {
    display: flex;
    flex-direction: column;
    gap: 12px;
  }
  .fromto {
    margin: 0;
    display: flex;
    flex-direction: column;
    gap: 10px;
  }
  .fromto div {
    display: grid;
    grid-template-columns: 52px 1fr;
    gap: 10px;
  }
  dt {
    margin: 0;
  }
  dd {
    margin: 0;
    display: flex;
    flex-direction: column;
  }
  .sub {
    margin: 4px 0 0;
    font-size: 13px;
    font-weight: 700;
    color: var(--color-text-2);
  }
  .flags {
    border-radius: var(--radius-md);
    box-shadow: inset 0 0 0 1px var(--color-hairline);
  }
  .flag {
    display: flex;
    justify-content: space-between;
    align-items: center;
    padding: 9px 14px;
  }
  .err {
    display: flex;
    gap: 8px;
    align-items: center;
    margin: 0;
    color: var(--sys-red, var(--color-danger, #d33));
    font-size: 13px;
  }
  .buttons {
    display: flex;
    gap: 8px;
    justify-content: flex-end;
  }
  .foot {
    margin: 0;
  }
</style>
