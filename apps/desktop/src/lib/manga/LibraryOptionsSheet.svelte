<script lang="ts">
  import type { LibraryEntry } from '$lib/api/types';
  import Button from '$lib/ds/components/Button.svelte';
  import Icon from '$lib/ds/components/Icon.svelte';
  import SearchField from '$lib/ds/components/SearchField.svelte';
  import Segmented from '$lib/ds/components/Segmented.svelte';
  import Slider from '$lib/ds/components/Slider.svelte';
  import Toggle from '$lib/ds/components/Toggle.svelte';
  import OptionsSheet, { type OptionsTab } from '$lib/library/OptionsSheet.svelte';
  import TriPick from '$lib/library/TriPick.svelte';
  import { categoryLayouts, viewFor, withView } from '$lib/library/layout';
  import { settings } from '$lib/settings/settings.svelte';
  import { quickFilterLabels } from '$lib/settings/layout';
  import SourceIcon from './SourceIcon.svelte';
  import {
    COVER_MAX,
    COVER_MIN,
    activeFilterCount,
    isCompleted,
    libraryDefaults,
    sortOptions,
    triFilterKeys,
    type LibraryFilters,
    type LibrarySort,
    type LibrarySourceRow,
    type Tri,
    type TriFilterKey,
  } from './library';
  import { libraryPrefs, setLibraryPrefs } from './stores.svelte';

  /**
   * Filter · Sort · Display for the manga library (as Mihon's library sheet), saved as you change them. Filter is
   * three columns: Status (tri-state), Sources (search, all / none, icons and counts) and Trackers.
   */
  let {
    open = $bindable(false),
    tab = $bindable<OptionsTab>('filter'),
    sources,
    trackers,
    entries,
    downloadedIds,
    categoryKey = '',
    categoryName = '',
    oncustomize,
  }: {
    open?: boolean;
    tab?: OptionsTab;
    /** Sources of the library's titles, named (`librarySources`). */
    sources: LibrarySourceRow[];
    /** Trackers the library's titles are on (`libraryTrackers`). */
    trackers: { id: string; name: string; count: number }[];
    /** The whole library, for the counts. */
    entries: LibraryEntry[];
    downloadedIds: ReadonlySet<number>;
    /** The category whose sort and filters change while "Remember per category" is on. */
    categoryKey?: string;
    categoryName?: string;
    oncustomize?: () => void;
  } = $props();

  const prefs = $derived(libraryPrefs());
  const base = $derived({ sort: prefs.sort, ascending: prefs.ascending, filters: prefs.filters });
  const view = $derived(viewFor(base, prefs.perCategory, prefs.views, categoryKey));
  const filters = $derived(view.filters);
  const filterCount = $derived(activeFilterCount(filters));
  function setView(patch: Partial<typeof base>) {
    const r = withView(base, prefs.perCategory, prefs.views, categoryKey, patch);
    setLibraryPrefs({ ...r.base, views: r.views });
  }
  function setFilter(patch: Partial<LibraryFilters>) {
    setView({ filters: { ...filters, ...patch } });
  }
  function setTracker(id: string, t: Tri) {
    const next = { ...filters.trackers };
    if (t === 0) delete next[id];
    else next[id] = t;
    setFilter({ trackers: next });
  }
  function pickSort(s: LibrarySort) {
    if (view.sort === s) setView({ ascending: !view.ascending });
    else setView({ sort: s, ascending: s === 'title' });
  }

  const triTests: Record<TriFilterKey, (e: LibraryEntry) => boolean> = {
    unread: (e) => e.unread > 0,
    started: (e) => e.readCount > 0,
    completed: isCompleted,
    bookmarked: (e) => e.bookmarks > 0,
    downloaded: (e) => downloadedIds.has(e.id),
    tracked: (e) => (e.tracks ?? []).length > 0,
  };
  const triCounts = $derived(
    Object.fromEntries(triFilterKeys.map((k) => [k, entries.filter(triTests[k]).length])) as Record<
      TriFilterKey,
      number
    >,
  );

  let sourceQuery = $state('');
  const shownSources = $derived.by(() => {
    const q = sourceQuery.trim().toLowerCase();
    return q ? sources.filter((s) => `${s.name} ${s.lang}`.toLowerCase().includes(q)) : sources;
  });
  const hidden = $derived(new Set(filters.hiddenSources));
  const visibleCount = $derived(sources.filter((s) => !hidden.has(s.id)).length);
  function toggleSource(id: string) {
    setFilter({
      hiddenSources: hidden.has(id)
        ? filters.hiddenSources.filter((s) => s !== id)
        : [...filters.hiddenSources, id],
    });
  }
  const subtitle = $derived(
    prefs.perCategory && categoryName && categoryKey
      ? `Sort and filters for ${categoryName}`
      : 'Sort and filters for the whole library',
  );
  const langLabel = (l: string) => (l === 'all' || l === 'multi' ? 'Multi' : l.toUpperCase());
</script>

<OptionsSheet bind:open bind:tab {subtitle} {oncustomize}>
  {#if tab === 'filter'}
    <div class="cols filter">
      <section class="panel" aria-labelledby="lf-status">
        <div class="panel-head"><h3 id="lf-status">Status</h3></div>
        <div class="panel-body">
          {#each triFilterKeys as k (k)}
            <div class="prow">
              <span class="lbl" class:struck={filters[k] === 2}>{quickFilterLabels[k]}</span>
              <span class="n">{triCounts[k]}</span>
              <TriPick
                label={quickFilterLabels[k]}
                value={filters[k]}
                onchange={(v) => setFilter({ [k]: v })}
              />
            </div>
          {/each}
        </div>
        <p class="panel-note">Include shows only those titles; Exclude hides them.</p>
      </section>

      <section class="panel" aria-labelledby="lf-sources">
        <div class="panel-head">
          <h3 id="lf-sources">Sources</h3>
          <span class="count tabular">{visibleCount} of {sources.length} shown</span>
        </div>
        {#if sources.length > 6}
          <div class="tools">
            <SearchField bind:value={sourceQuery} placeholder="Find a source" />
          </div>
        {/if}
        <div class="tools links">
          <Button
            size="sm"
            variant="ghost"
            disabled={!filters.hiddenSources.length}
            onclick={() => setFilter({ hiddenSources: [] })}
          >
            Select all
          </Button>
          <Button
            size="sm"
            variant="ghost"
            disabled={visibleCount === 0}
            onclick={() => setFilter({ hiddenSources: sources.map((s) => s.id) })}
          >
            Select none
          </Button>
        </div>
        <div class="panel-body">
          {#each shownSources as s (s.id)}
            {@const on = !hidden.has(s.id)}
            <button
              type="button"
              class="prow"
              role="checkbox"
              aria-checked={on}
              onclick={() => toggleSource(s.id)}
            >
              <span class="box" class:on>
                {#if on}<Icon name="check" size={12} stroke={3} />{/if}
              </span>
              <SourceIcon src={s.iconUrl} name={s.name} local={s.local} size={26} />
              <span class="lbl" class:dim={s.missing} title={s.missing ? 'Not installed' : s.name}>
                {s.name}
              </span>
              {#if s.lang && !s.local && s.lang !== 'other'}<span class="lang">{langLabel(s.lang)}</span>{/if}
              <span class="n">{s.count}</span>
            </button>
          {:else}
            <p class="panel-note">
              {sources.length
                ? `No source matches “${sourceQuery.trim()}”.`
                : 'No titles in the library yet.'}
            </p>
          {/each}
        </div>
      </section>

      <section class="panel" aria-labelledby="lf-trackers">
        <div class="panel-head"><h3 id="lf-trackers">Trackers</h3></div>
        <div class="panel-body">
          {#each trackers as t (t.id)}
            <div class="prow">
              <span class="lbl">{t.name}</span>
              <span class="n">{t.count}</span>
              <TriPick
                label={t.name}
                value={filters.trackers[t.id] ?? 0}
                onchange={(v) => setTracker(t.id, v)}
              />
            </div>
          {:else}
            <p class="panel-note">No titles are on a tracker yet. Track a title from its page.</p>
          {/each}
        </div>
      </section>
    </div>
  {:else if tab === 'sort'}
    <div class="cols two">
      <section class="panel" aria-labelledby="ls-by">
        <div class="panel-head"><h3 id="ls-by">Order by</h3></div>
        <div class="opts">
          {#each sortOptions as o (o.value)}
            {@const on = view.sort === o.value}
            <button type="button" class="opt" class:on aria-pressed={on} onclick={() => pickSort(o.value)}>
              <span class="lbl">{o.label}</span>
              {#if on}
                <span class="dir">
                  <Icon name={view.ascending ? 'arrow-up' : 'arrow-down'} size={14} stroke={2.4} />
                </span>
              {/if}
            </button>
          {/each}
        </div>
        <p class="panel-note">Choose the selected order again to flip it.</p>
      </section>
      <section class="panel" aria-labelledby="ls-dir">
        <div class="panel-head"><h3 id="ls-dir">Direction</h3></div>
        <div class="pad">
          <Segmented
            label="Direction"
            value={view.ascending ? 'asc' : 'desc'}
            onchange={(v) => setView({ ascending: v === 'asc' })}
            options={[
              { value: 'asc', label: 'Ascending', icon: 'arrow-up' },
              { value: 'desc', label: 'Descending', icon: 'arrow-down' },
            ]}
          />
        </div>
        <div class="trow">
          <span>Remember sort and filters per category</span>
          <Toggle
            label="Remember sort and filters per category"
            checked={prefs.perCategory}
            onchange={(v) => setLibraryPrefs({ perCategory: v })}
          />
        </div>
        <p class="panel-note">
          {prefs.perCategory && categoryName
            ? `Sort and filters apply to ${categoryName} only.`
            : 'One sort and set of filters for every category.'}
        </p>
      </section>
    </div>
  {:else}
    <div class="cols three">
      <section class="panel" aria-labelledby="ld-layout">
        <div class="panel-head"><h3 id="ld-layout">Layout</h3></div>
        <div class="pad">
          <Segmented
            label="Layout"
            value={prefs.display}
            onchange={(v) => setLibraryPrefs({ display: v })}
            options={[
              { value: 'comfortable', label: 'Grid', icon: 'grid' },
              { value: 'compact', label: 'Compact', icon: 'layers' },
              { value: 'list', label: 'List', icon: 'list' },
            ]}
          />
          {#if prefs.display !== 'list'}
            <span class="t-footnote t-2">Cover size</span>
            <Slider
              label="Cover size"
              min={COVER_MIN}
              max={COVER_MAX}
              step={2}
              value={prefs.coverSize}
              format={(v) => `${Math.round(v)} px`}
              onchange={(v) => setLibraryPrefs({ coverSize: Math.round(v) })}
            />
          {/if}
        </div>
      </section>
      <section class="panel" aria-labelledby="ld-badges">
        <div class="panel-head"><h3 id="ld-badges">Badges</h3></div>
        {#each [['unreadBadge', 'Unread count'], ['sourceBadge', 'Source'], ['languageBadge', 'Language'], ['downloadedBadge', 'Downloaded']] as const as [key, label] (key)}
          <div class="trow">
            <span>{label}</span>
            <Toggle
              label="{label} badge"
              checked={prefs[key]}
              onchange={(v) => setLibraryPrefs({ [key]: v })}
            />
          </div>
        {/each}
      </section>
      <section class="panel" aria-labelledby="ld-cats">
        <div class="panel-head"><h3 id="ld-cats">Categories</h3></div>
        <div class="pad">
          <span class="t-footnote t-2">Category layout (every library)</span>
          <Segmented
            label="Category layout"
            size="sm"
            value={settings.value.categoryLayout}
            onchange={(v) => settings.set('categoryLayout', v)}
            options={categoryLayouts}
          />
        </div>
        {#if oncustomize}
          <div class="trow">
            <span>Quick filters, panels and Home</span>
            <Button size="sm" variant="secondary" icon="sliders" onclick={oncustomize}>Customize…</Button>
          </div>
        {/if}
      </section>
    </div>
  {/if}

  {#snippet footer()}
    {#if tab === 'filter'}
      <span>{filterCount ? `${filterCount} filter${filterCount === 1 ? '' : 's'} on` : 'No filters on'}</span>
      {#if filterCount}
        <Button
          size="sm"
          variant="ghost"
          onclick={() => setView({ filters: structuredClone(libraryDefaults.filters) })}
        >
          Clear filters
        </Button>
      {/if}
    {:else if tab === 'sort'}
      <span>
        {sortOptions.find((o) => o.value === view.sort)?.label} · {view.ascending
          ? 'ascending'
          : 'descending'}
      </span>
    {:else}
      <span>Changes save as you make them.</span>
    {/if}
  {/snippet}
</OptionsSheet>

<style>
  .tools {
    padding: 0 12px 8px;
  }
  .tools.links {
    display: flex;
    gap: 4px;
    padding-top: 0;
  }
  .struck {
    text-decoration: line-through;
    color: var(--color-text-2);
  }
  .dim {
    color: var(--color-text-2);
  }
  .lang {
    flex: none;
    padding: 1px 6px;
    border-radius: 6px;
    background: var(--color-fill);
    color: var(--color-text-2);
    font-size: 10.5px;
    font-weight: 700;
    letter-spacing: 0.04em;
  }
</style>
