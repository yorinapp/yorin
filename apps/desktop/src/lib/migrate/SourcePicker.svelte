<script lang="ts">
  import { goto } from '$app/navigation';
  import type { SourceInfo } from '$lib/api/types';
  import Button from '$lib/ds/components/Button.svelte';
  import EmptyState from '$lib/ds/components/EmptyState.svelte';
  import Group from '$lib/ds/components/Group.svelte';
  import IconButton from '$lib/ds/components/IconButton.svelte';
  import Segmented from '$lib/ds/components/Segmented.svelte';
  import Skeleton from '$lib/ds/components/Skeleton.svelte';
  import Toggle from '$lib/ds/components/Toggle.svelte';
  import Page from '$lib/components/Page.svelte';
  import { langName, plural } from '$lib/manga/format';
  import { openMenu } from '$lib/manga/menu';
  import SourceIcon from '$lib/manga/SourceIcon.svelte';
  import { sources } from '$lib/manga/stores.svelte';
  import { settings } from '$lib/settings/settings.svelte';
  import {
    encodeOrder,
    hasFlag,
    matchEntries,
    moveEntry,
    sourceEntries,
    withFlag,
    MIGRATE_CATEGORIES,
    MIGRATE_CHAPTERS,
    MIGRATE_TRACKING,
    type SourceEntry,
  } from './logic';

  /**
   * Choose and order the sources migration searches; the choice is saved (`migrationSources`) and preselected next
   * time. For a batch (`batchCount`) the carry-over options are set here too.
   */
  let {
    excluding = null,
    title,
    batchCount,
    onstart,
  }: {
    /** The series' own source, left out of the list. */
    excluding?: string | null;
    title: string;
    batchCount?: number;
    onstart: (sources: SourceInfo[]) => void;
  } = $props();

  let entries = $state<SourceEntry[]>([]);
  let ready = $state(false);

  $effect(() => {
    void sources.load().then(() => {
      if (ready) return;
      entries = sourceEntries({
        sources: sources.list,
        saved: settings.value.migrationSources,
        excluding,
      });
      ready = true;
    });
  });

  const enabledCount = $derived(entries.filter((e) => e.enabled).length);
  const count = $derived(plural(enabledCount, 'source'));

  function start() {
    settings.set('migrationSources', encodeOrder(entries));
    onstart(entries.filter((e) => e.enabled).map((e) => e.source));
  }

  function setAll(on: boolean) {
    entries = entries.map((e) => ({ ...e, enabled: on }));
  }

  function selectionMenu(e: MouseEvent) {
    openMenu(e, [
      { label: 'Select all', icon: 'check-circle', run: () => setAll(true) },
      { label: 'Select none', icon: 'circle-x', run: () => setAll(false) },
      { label: 'Match the previous choice', icon: 'history', run: () => matchSaved() },
    ]);
  }

  /** Enables exactly the sources saved last time and moves them to the top (J2K's "Match …"). */
  function matchSaved() {
    const saved = new Set(settings.value.migrationSources.split('/'));
    entries = matchEntries(entries, (s) => saved.has(s.id));
  }

  const flags = $derived(settings.value.migrateFlags);
  const flagRows = [
    { bit: MIGRATE_CHAPTERS, label: 'Chapters and read progress' },
    { bit: MIGRATE_CATEGORIES, label: 'Categories' },
    { bit: MIGRATE_TRACKING, label: 'Tracking' },
  ];
  let replace = $state<'migrate' | 'copy'>(settings.value.migrateReplace ? 'migrate' : 'copy');
</script>

<Page {title} eyebrow="Migration · sources" width="narrow">
  {#snippet actions()}
    <IconButton icon="more" label="Selection" onclick={selectionMenu} />
  {/snippet}

  {#if !ready}
    <div class="stack">
      {#each [0, 1, 2, 3] as i (i)}<Skeleton height="54px" radius="14px" />{/each}
    </div>
  {:else if !entries.length}
    <EmptyState
      icon="discover"
      title="No other sources"
      message="Install another manga source to find your series on it."
    >
      {#snippet actions()}
        <Button variant="primary" onclick={() => goto('/sources')}>Open Sources</Button>
      {/snippet}
    </EmptyState>
  {:else}
    <Group
      header="Sources to search"
      footer={batchCount === undefined
        ? 'Use the arrows to change the order sources are searched in. Your choice is remembered.'
        : 'Use the arrows to change the order. Each series takes the first good title match, from the top down.'}
    >
      {#each entries as entry, i (entry.source.id)}
        <div class="row">
          <SourceIcon src={entry.source.iconUrl} name={entry.source.name} size={30} />
          <span class="text">
            <span class="name">{entry.source.name}</span>
            <span class="t-2 sub">{langName(entry.source.lang)}</span>
          </span>
          <IconButton
            icon="arrow-up"
            label="Move {entry.source.name} up"
            disabled={i === 0}
            onclick={() => (entries = moveEntry(entries, i, i - 1))}
          />
          <IconButton
            icon="arrow-down"
            label="Move {entry.source.name} down"
            disabled={i === entries.length - 1}
            onclick={() => (entries = moveEntry(entries, i, i + 1))}
          />
          <Toggle
            label="Search {entry.source.name}"
            checked={entry.enabled}
            onchange={(on) => (entries[i] = { ...entry, enabled: on })}
          />
        </div>
      {/each}
    </Group>

    {#if batchCount !== undefined}
      <Group header="Carry over">
        {#each flagRows as f (f.bit)}
          <div class="row">
            <span class="text"><span class="name">{f.label}</span></span>
            <Toggle
              label={f.label}
              checked={hasFlag(flags, f.bit)}
              onchange={(on) => settings.set('migrateFlags', withFlag(flags, f.bit, on))}
            />
          </div>
        {/each}
      </Group>
      <Group
        header="When migrating"
        footer={replace === 'migrate'
          ? 'Migrate removes the old entries from your library; Copy keeps both.'
          : 'Copy keeps the old entries in your library next to the new ones.'}
      >
        <div class="row">
          <Segmented
            label="When migrating"
            options={[
              { value: 'migrate', label: 'Migrate' },
              { value: 'copy', label: 'Copy' },
            ]}
            bind:value={replace}
            onchange={(v) => settings.set('migrateReplace', v === 'migrate')}
          />
        </div>
      </Group>
    {/if}

    <div class="go">
      <Button variant="primary" size="lg" disabled={!enabledCount} onclick={start}>
        {batchCount !== undefined
          ? `Find ${plural(batchCount, 'series', 'series')} on ${count}`
          : `Search ${count}`}
      </Button>
    </div>
  {/if}
</Page>

<style>
  .stack {
    display: flex;
    flex-direction: column;
    gap: 8px;
  }
  .row {
    display: flex;
    align-items: center;
    gap: 10px;
    padding: 9px 14px;
    position: relative;
  }
  .row:not(:last-child)::after {
    content: '';
    position: absolute;
    left: 56px;
    right: 0;
    bottom: 0;
    height: 0.5px;
    background: var(--color-separator);
  }
  .text {
    flex: 1;
    min-width: 0;
    display: flex;
    flex-direction: column;
  }
  .name {
    font-weight: 600;
    font-size: 14px;
  }
  .go {
    display: flex;
    justify-content: center;
    padding-top: 8px;
  }
</style>
