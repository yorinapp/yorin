<script lang="ts">
  import Button from '$lib/ds/components/Button.svelte';
  import IconButton from '$lib/ds/components/IconButton.svelte';
  import Segmented from '$lib/ds/components/Segmented.svelte';
  import Sheet from '$lib/ds/components/Sheet.svelte';
  import { setVideoPrefs, videoPrefs } from '$lib/media/library-prefs.svelte';
  import { orderedStatuses, statusNames, type MediaStatusName } from '$lib/media/library-view';
  import { modeInfo } from '$lib/nav';
  import {
    homeRowLabels,
    layoutDefaults,
    mangaPanelLabels,
    quickFilterLabels,
    videoPanelLabels,
    type LayoutItem,
    type LayoutPrefs,
  } from '$lib/settings/layout';
  import { settings } from '$lib/settings/settings.svelte';
  import OrderList from './OrderList.svelte';

  /**
   * Customize: which quick filters, Library panels and Home rows show, and their order. Opened from the Library
   * header, its Display tab and Settings › Library. Saved as you change it; Reset goes back to the original look.
   */
  let {
    open = $bindable(false),
    page = $bindable<'library' | 'home'>('library'),
    library,
  }: {
    open?: boolean;
    page?: 'library' | 'home';
    /** Which library the Library page edits. */
    library: 'manga' | 'anime' | 'movies';
  } = $props();

  const layout = $derived(settings.value.layout);
  function set<K extends keyof LayoutPrefs>(key: K, items: LayoutPrefs[K]) {
    settings.set('layout', { ...$state.snapshot(settings.value.layout), [key]: items });
  }

  // The Anime and Movies & TV status chips keep their own order and switches (Settings › Library › Categories).
  const vp = $derived(library === 'manga' ? null : videoPrefs(library));
  const statusItems = $derived<LayoutItem<MediaStatusName>[]>(
    vp ? orderedStatuses(vp.statusOrder).map((s) => ({ id: s, on: !vp.hiddenStatuses.includes(s) })) : [],
  );
  const statusLabels = Object.fromEntries(statusNames.map((s) => [s, s])) as Record<MediaStatusName, string>;
  function setStatuses(items: LayoutItem<MediaStatusName>[]) {
    if (library === 'manga') return;
    setVideoPrefs(library, {
      statusOrder: items.map((i) => i.id),
      hiddenStatuses: items.filter((i) => !i.on).map((i) => i.id),
    });
  }

  function reset() {
    if (page === 'home') {
      set('homeRows', structuredClone(layoutDefaults.homeRows));
    } else if (library === 'manga') {
      settings.set('layout', {
        ...$state.snapshot(settings.value.layout),
        quickFilters: structuredClone(layoutDefaults.quickFilters),
        mangaPanels: structuredClone(layoutDefaults.mangaPanels),
      });
    } else {
      set('videoPanels', structuredClone(layoutDefaults.videoPanels));
      setVideoPrefs(library, { statusOrder: [...statusNames], hiddenStatuses: [] });
    }
  }
</script>

<Sheet bind:open label="Customize" width={880} height="80vh" padded={false}>
  <div class="cz">
    <header>
      <div class="titles">
        <h2 class="t-title3">Customize</h2>
        <p class="t-footnote t-2">Choose what shows and in which order. Drag, or use the arrows.</p>
      </div>
      <Segmented
        label="Page"
        bind:value={page}
        options={[
          { value: 'library', label: `${modeInfo(library).label} library`, icon: 'library' },
          { value: 'home', label: 'Home', icon: 'home' },
        ]}
      />
      <div class="end"><IconButton icon="close" label="Close" onclick={() => (open = false)} /></div>
    </header>
    <div class="body">
      {#if page === 'library'}
        <div class="grid">
          {#if library === 'manga'}
            <section class="card" aria-labelledby="cz-chips">
              <div class="head">
                <h3 id="cz-chips">Quick filters</h3>
                <p>The chips under the Library's title. A click includes those titles; another clears it.</p>
              </div>
              <OrderList
                label="Quick filters"
                items={layout.quickFilters}
                labels={quickFilterLabels}
                onchange={(v) => set('quickFilters', v)}
              />
            </section>
            <section class="card" aria-labelledby="cz-panels">
              <div class="head">
                <h3 id="cz-panels">Panels</h3>
                <p>What sits above your titles.</p>
              </div>
              <OrderList
                label="Library panels"
                items={layout.mangaPanels}
                labels={mangaPanelLabels}
                notes={{ upNext: 'The titles you read last that have unread chapters' }}
                onchange={(v) => set('mangaPanels', v)}
              />
            </section>
          {:else}
            <section class="card" aria-labelledby="cz-status">
              <div class="head">
                <h3 id="cz-status">Status chips</h3>
                <p>The status filters under the Library's title. Hidden ones keep their titles under All.</p>
              </div>
              <OrderList
                label="Status chips"
                items={statusItems}
                labels={statusLabels}
                onchange={setStatuses}
              />
            </section>
            <section class="card" aria-labelledby="cz-vpanels">
              <div class="head">
                <h3 id="cz-vpanels">Panels</h3>
                <p>What sits above your titles, in Anime and in Movies & TV.</p>
              </div>
              <OrderList
                label="Library panels"
                items={layout.videoPanels}
                labels={videoPanelLabels}
                notes={{ servers: 'Only while you have Jellyfin, Emby or shared folders' }}
                onchange={(v) => set('videoPanels', v)}
              />
            </section>
          {/if}
        </div>
      {:else}
        <div class="grid one">
          <section class="card" aria-labelledby="cz-home">
            <div class="head">
              <h3 id="cz-home">Home rows</h3>
              <p>The trending hero stays at the top; quick links sit in it while it shows.</p>
            </div>
            <OrderList
              label="Home rows"
              items={layout.homeRows}
              labels={homeRowLabels}
              pinned={['hero']}
              notes={{
                hero: 'Trending in the section, or what you were last on',
                airing: 'Anime only',
                continue: 'Across every section',
              }}
              onchange={(v) => set('homeRows', v)}
            />
          </section>
        </div>
      {/if}
    </div>
    <footer>
      <Button size="sm" variant="ghost" icon="refresh" onclick={reset}>Reset this page</Button>
      <Button variant="primary" onclick={() => (open = false)}>Done</Button>
    </footer>
  </div>
</Sheet>

<style>
  .cz {
    display: flex;
    flex-direction: column;
    height: 100%;
    min-height: 0;
  }
  header {
    display: grid;
    grid-template-columns: 1fr auto auto;
    align-items: center;
    gap: 16px;
    padding: 18px 20px 14px 26px;
    border-bottom: 0.5px solid var(--color-separator);
  }
  .titles {
    min-width: 0;
  }
  .end {
    display: flex;
    justify-content: flex-end;
  }
  .body {
    flex: 1;
    min-height: 0;
    overflow-y: auto;
    padding: 20px 26px 24px;
  }
  .grid {
    display: grid;
    grid-template-columns: repeat(2, minmax(0, 1fr));
    gap: 16px;
    align-items: start;
  }
  .grid.one {
    grid-template-columns: minmax(0, 560px);
    justify-content: center;
  }
  @media (max-width: 720px) {
    .grid {
      grid-template-columns: 1fr;
    }
    header {
      grid-template-columns: 1fr auto;
    }
  }
  .card {
    border-radius: var(--radius-lg);
    background: var(--color-card);
    box-shadow: 0 0 0 0.5px var(--color-hairline);
    overflow: hidden;
  }
  .head {
    padding: 14px 16px 10px;
  }
  .head h3 {
    margin: 0;
    font-size: 14px;
    font-weight: 700;
  }
  .head p {
    margin: 2px 0 0;
    font-size: 12px;
    color: var(--color-text-2);
  }
  footer {
    display: flex;
    align-items: center;
    justify-content: space-between;
    padding: 12px 20px 14px 26px;
    border-top: 0.5px solid var(--color-separator);
  }
</style>
