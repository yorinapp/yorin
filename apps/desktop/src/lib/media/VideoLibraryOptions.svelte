<script lang="ts">
  import Button from '$lib/ds/components/Button.svelte';
  import Icon from '$lib/ds/components/Icon.svelte';
  import Segmented from '$lib/ds/components/Segmented.svelte';
  import Slider from '$lib/ds/components/Slider.svelte';
  import Toggle from '$lib/ds/components/Toggle.svelte';
  import OptionsSheet, { type OptionsTab } from '$lib/library/OptionsSheet.svelte';
  import { COVER_MAX, COVER_MIN, categoryLayouts } from '$lib/library/layout';
  import { settings } from '$lib/settings/settings.svelte';
  import { setVideoPrefs, videoPrefs } from './library-prefs.svelte';
  import { serverLook, type ServerType } from './library-sources';
  import {
    videoSorts,
    type MediaSection,
    type StatusFilter,
    type VideoLibraryPrefs,
    type VideoView,
  } from './library-view';

  /**
   * The Anime or Movies & TV library's Filter · Sort · Display sheet: status, kind (Movies & TV) and source on
   * Filter; the order on Sort; layout, poster size, badges and categories on Display. Saved as you change them.
   */
  let {
    open = $bindable(false),
    tab = $bindable<OptionsTab>('display'),
    section,
    view,
    setView,
    statuses,
    kind = $bindable<'all' | 'tv' | 'movie'>('all'),
    sourceOptions = [],
    sourceFilter = 'all',
    onsource,
    categoryName = '',
    perCategoryOn = false,
    oncustomize,
  }: {
    open?: boolean;
    tab?: OptionsTab;
    section: MediaSection;
    /** The current category's sort and status. */
    view: VideoView;
    setView: (patch: Partial<VideoView>) => void;
    /** All, then the statuses as the chips show them, with counts in the current category. */
    statuses: { value: StatusFilter; label: string; count: number | null }[];
    kind?: 'all' | 'tv' | 'movie';
    sourceOptions?: { value: string; label: string; type?: ServerType }[];
    sourceFilter?: string;
    onsource?: (value: string) => void;
    categoryName?: string;
    perCategoryOn?: boolean;
    oncustomize?: () => void;
  } = $props();

  const p = $derived(videoPrefs(section));
  const set = (patch: Partial<VideoLibraryPrefs>) => setVideoPrefs(section, patch);
  const layout = $derived(p.view === 'list' ? 'list' : p.display);
  const badges: { key: keyof VideoLibraryPrefs['badges']; label: string }[] = [
    { key: 'unwatched', label: 'Unwatched count' },
    { key: 'downloaded', label: 'Downloaded' },
    { key: 'server', label: 'Server' },
    { key: 'language', label: 'Language (sub or dub)' },
  ];
  const filterCount = $derived(
    (view.status !== 'all' ? 1 : 0) + (kind !== 'all' ? 1 : 0) + (sourceFilter !== 'all' ? 1 : 0),
  );
  const subtitle = $derived(
    perCategoryOn && categoryName
      ? `Sort and status for ${categoryName}`
      : 'Sort and status for the whole library',
  );
</script>

<OptionsSheet bind:open bind:tab {subtitle} {oncustomize}>
  {#if tab === 'filter'}
    <div class="cols filter" class:duo={section !== 'movies'}>
      <section class="panel" aria-labelledby="vf-status">
        <div class="panel-head"><h3 id="vf-status">Status</h3></div>
        <div class="panel-body" role="radiogroup" aria-labelledby="vf-status">
          {#each statuses as s (s.value)}
            {@const on = view.status === s.value}
            <button
              type="button"
              class="prow"
              role="radio"
              aria-checked={on}
              onclick={() => setView({ status: s.value })}
            >
              <span class="box round" class:on>
                {#if on}<Icon name="check" size={11} stroke={3} />{/if}
              </span>
              <span class="lbl">{s.label}</span>
              {#if s.count !== null}<span class="n">{s.count}</span>{/if}
            </button>
          {/each}
        </div>
        <p class="panel-note">Which statuses show as chips is up to you in Customize.</p>
      </section>

      <section class="panel" aria-labelledby="vf-source">
        <div class="panel-head"><h3 id="vf-source">Sources</h3></div>
        {#if sourceOptions.length}
          <div class="panel-body" role="radiogroup" aria-labelledby="vf-source">
            {#each sourceOptions as o (o.value)}
              {@const on = sourceFilter === o.value}
              <button
                type="button"
                class="prow"
                role="radio"
                aria-checked={on}
                onclick={() => onsource?.(o.value)}
              >
                <span class="box round" class:on>
                  {#if on}<Icon name="check" size={11} stroke={3} />{/if}
                </span>
                {#if o.type}<Icon name={serverLook[o.type].icon} size={16} stroke={2} />{/if}
                <span class="lbl">{o.label}</span>
              </button>
            {/each}
          </div>
        {:else}
          <p class="panel-note">
            Every title here comes from your sources and add-ons. Add a Jellyfin or Emby server, or a shared
            folder, to filter by where titles live.
          </p>
        {/if}
      </section>

      {#if section === 'movies'}
        <section class="panel" aria-labelledby="vf-kind">
          <div class="panel-head"><h3 id="vf-kind">Kind</h3></div>
          <div class="pad">
            <Segmented
              label="Kind"
              bind:value={kind}
              options={[
                { value: 'all', label: 'All' },
                { value: 'tv', label: 'Shows' },
                { value: 'movie', label: 'Movies' },
              ]}
            />
          </div>
        </section>
      {/if}
    </div>
  {:else if tab === 'sort'}
    <div class="cols two">
      <section class="panel" aria-labelledby="vs-by">
        <div class="panel-head"><h3 id="vs-by">Order by</h3></div>
        <div class="opts">
          {#each videoSorts as o (o.value)}
            {@const on = view.sort === o.value}
            <button
              type="button"
              class="opt"
              class:on
              aria-pressed={on}
              onclick={() => setView({ sort: o.value })}
            >
              <span class="lbl">{o.label}</span>
              {#if on}<span class="dir"><Icon name="check" size={14} stroke={2.6} /></span>{/if}
            </button>
          {/each}
        </div>
      </section>
      <section class="panel" aria-labelledby="vs-dir">
        <div class="panel-head"><h3 id="vs-dir">Direction</h3></div>
        <div class="trow">
          <span>Reverse order</span>
          <Toggle label="Reverse order" checked={view.reverse} onchange={(v) => setView({ reverse: v })} />
        </div>
        <div class="trow">
          <span>Remember sort and status per category</span>
          <Toggle
            label="Remember sort and status per category"
            checked={p.perCategory}
            onchange={(v) => set({ perCategory: v })}
          />
        </div>
        <p class="panel-note">
          {perCategoryOn && categoryName
            ? `Sort and status apply to ${categoryName} only.`
            : 'One sort and status for every category.'}
        </p>
      </section>
    </div>
  {:else}
    <div class="cols three">
      <section class="panel" aria-labelledby="vd-layout">
        <div class="panel-head"><h3 id="vd-layout">Layout</h3></div>
        <div class="pad">
          <Segmented
            label="Layout"
            value={layout}
            onchange={(v) => set(v === 'list' ? { view: 'list' } : { view: 'grid', display: v })}
            options={[
              { value: 'comfortable', label: 'Grid', icon: 'grid' },
              { value: 'compact', label: 'Compact', icon: 'layers' },
              { value: 'list', label: 'List', icon: 'list' },
            ]}
          />
          {#if p.view === 'grid'}
            <span class="t-footnote t-2">Poster size</span>
            <Slider
              label="Poster size"
              min={COVER_MIN}
              max={COVER_MAX}
              step={2}
              value={p.coverSize}
              format={(v) => `${Math.round(v)} px`}
              onchange={(v) => set({ coverSize: Math.round(v) })}
            />
          {/if}
        </div>
      </section>
      <section class="panel" aria-labelledby="vd-badges">
        <div class="panel-head"><h3 id="vd-badges">Badges</h3></div>
        {#each badges as b (b.key)}
          <div class="trow">
            <span>{b.label}</span>
            <Toggle
              label="{b.label} badge"
              checked={p.badges[b.key]}
              onchange={(v) => set({ badges: { ...p.badges, [b.key]: v } })}
            />
          </div>
        {/each}
      </section>
      <section class="panel" aria-labelledby="vd-cats">
        <div class="panel-head"><h3 id="vd-cats">Categories</h3></div>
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
            <span>Status chips, panels and Home</span>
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
          onclick={() => {
            setView({ status: 'all' });
            kind = 'all';
            onsource?.('all');
          }}
        >
          Clear filters
        </Button>
      {/if}
    {:else if tab === 'sort'}
      <span>{videoSorts.find((o) => o.value === view.sort)?.label}{view.reverse ? ' · reversed' : ''}</span>
    {:else}
      <span>Changes save as you make them.</span>
    {/if}
  {/snippet}
</OptionsSheet>
