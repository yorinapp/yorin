<script lang="ts">
  import IconButton from '$lib/ds/components/IconButton.svelte';
  import SearchField from '$lib/ds/components/SearchField.svelte';
  import Skeleton from '$lib/ds/components/Skeleton.svelte';
  import { gridNav } from '$lib/ds/components/gridnav';
  import SourceIcon from '$lib/manga/SourceIcon.svelte';
  import { sources } from '$lib/manga/stores.svelte';
  import { mediaApi } from '$lib/media';
  import { addonHref, addonsFor } from '$lib/media/addon-browse';
  import type { ModeId } from '$lib/ds/tokens/tokens.ts';
  import { novelsApi } from '$lib/novels';
  import { sourcePrefs } from '$lib/sources/prefs.svelte';
  import { goto } from '$app/navigation';
  import { langLabel } from './builders';
  import { rowDetail, type ShownGroup } from './languageGroups';
  import LanguageSwitch from './LanguageSwitch.svelte';
  import { sourceLanguages } from './languages.svelte';
  import { mangaLangSources } from './mangaSources';

  /**
   * Browse › Sources, as on the phones: the installed sources of the section you are in (Manga, Anime, Movies & TV,
   * Books), pinned ones first, hidden ones left out; a row opens that source's own catalogue (Popular, Latest, search,
   * filters). `/` focuses the filter, the arrow keys move between rows. Pin and Hide are the ones of Sources.
   */
  let { mode }: { mode: ModeId } = $props();

  type Row = {
    /** The source ID (or add-on key). */
    id: string;
    name: string;
    lang: string;
    pkg?: string | null;
    repo?: string | null;
    icon: string | null;
    href: string;
    local?: boolean;
  };
  // Loaded here, not in the derived below (it reads the pins).
  sourcePrefs.load();
  let rows = $state<Row[] | null>(null);
  let filter = $state('');
  let field = $state<HTMLInputElement>();

  $effect(() => {
    const m = mode;
    let alive = true;
    rows = null;
    const done = (r: Row[]) => alive && (rows = r);
    if (m === 'manga')
      void (sources.loaded ? Promise.resolve(sources.list) : sources.load())
        .then(mangaLangSources)
        .then((list) =>
          done(
            list.map(({ source: s, ...g }) => ({
              ...g,
              icon: s.iconUrl,
              href: `/sources/${s.id}`,
              local: s.isLocal,
            })),
          ),
        )
        .catch(() => done([]));
    else if (m === 'novels')
      void Promise.all([novelsApi.sources(), novelsApi.catalog(false).catch(() => null)])
        .then(([r, catalog]) =>
          done(
            r.installed.map((s) => ({
              id: s.sourceId,
              name: s.name,
              lang: s.lang,
              repo: catalog?.plugins.find((p) => p.pluginId === s.pluginId)?.repository ?? s.site,
              icon: s.iconUrl,
              href: `/sources/novel/${s.sourceId}`,
            })),
          ),
        )
        .catch(() => done([]));
    else
      void mediaApi
        .addons()
        .then((all) =>
          done(
            addonsFor(all, m).map((a) => ({
              id: a.key,
              name: a.name,
              lang: '',
              repo: a.key,
              icon: a.logo ?? null,
              href: addonHref(a.key),
            })),
          ),
        )
        .catch(() => done([]));
    return () => {
      alive = false;
    };
  });

  // One row per source, in the languages you chose; pinned ones first, hidden ones left out.
  const ids = (g: ShownGroup<Row>) => g.all.map((r) => r.id);
  const pinnedOf = (g: ShownGroup<Row>) => g.all.some((r) => sourcePrefs.isPinned(r.id));
  const groups = $derived.by(() => {
    const listed = sourceLanguages.group(rows ?? []).filter((g) => !sourcePrefs.allHidden(ids(g)));
    return [...listed.filter(pinnedOf), ...listed.filter((g) => !pinnedOf(g))];
  });
  const shown = $derived.by(() => {
    const q = filter.trim().toLowerCase();
    return groups.filter((g) => !q || g.name.toLowerCase().includes(q));
  });

  function openIn(g: ShownGroup<Row>, lang: string) {
    const row = g.visible.find((r) => r.lang === lang);
    if (!row) return;
    sourceLanguages.remember(g.key, lang);
    sourcePrefs.use(row.href);
    void goto(row.href);
  }

  function onWindowKey(e: KeyboardEvent) {
    const t = e.target as HTMLElement | null;
    if (e.key !== '/' || e.metaKey || e.ctrlKey || e.altKey) return;
    if (t && (t.isContentEditable || /^(INPUT|TEXTAREA|SELECT)$/.test(t.tagName))) return;
    e.preventDefault();
    field?.focus();
  }
</script>

<svelte:window onkeydown={onWindowKey} />

{#if rows === null || rows.length}
  <section class="sources" aria-label="Sources">
    <header>
      <h2 class="t-title3">Sources</h2>
      {#if groups.length > 6}
        <div class="find">
          <SearchField bind:value={filter} bind:el={field} placeholder="Filter sources  /" />
        </div>
      {/if}
    </header>
    {#if rows === null}
      <div class="grid">
        {#each [0, 1, 2, 3] as k (k)}<Skeleton height="56px" radius="var(--radius-lg, 14px)" />{/each}
      </div>
    {:else}
      <div class="grid" role="list" use:gridNav>
        {#each shown as g (g.key)}
          {@const r = sourceLanguages.open(g)}
          {@const pinned = pinnedOf(g)}
          <div class="row" role="listitem">
            <a class="open" href={r.href} data-grid-item onclick={() => sourcePrefs.use(r.href)}>
              <SourceIcon src={r.icon} name={g.name} local={r.local} size={36} />
              <span class="text">
                <span class="name">{g.name}</span>
                {#if r.lang}
                  <span class="lang t-3">
                    {rowDetail(g.visible, langLabel)}
                  </span>
                {/if}
              </span>
            </a>
            {#if g.visible.length > 1}
              <LanguageSwitch
                name={g.name}
                current={r.lang}
                languages={g.visible.map((x) => x.lang)}
                onpick={(l) => openIn(g, l)}
              />
            {/if}
            <IconButton
              icon={pinned ? 'pin-off' : 'pin'}
              label={pinned ? `Unpin ${g.name}` : `Pin ${g.name}`}
              size="sm"
              class={pinned ? 'pin on' : 'pin'}
              onclick={() =>
                sourcePrefs.setPinned(
                  ids(g),
                  !pinned,
                  g.all.map((x) => x.href),
                )}
            />
          </div>
        {:else}
          <p class="t-2 none">No source matches “{filter}”.</p>
        {/each}
      </div>
    {/if}
  </section>
{/if}

<style>
  .sources {
    display: flex;
    flex-direction: column;
    gap: 12px;
  }
  header {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 16px;
  }
  .find {
    width: 260px;
  }
  .grid {
    display: grid;
    grid-template-columns: repeat(auto-fill, minmax(240px, 1fr));
    gap: 10px;
  }
  .row {
    position: relative;
    display: flex;
    align-items: center;
    border-radius: var(--radius-lg, 14px);
    background: var(--color-card);
    box-shadow: inset 0 0 0 1px var(--color-hairline);
    transition: background var(--dur-fast);
  }
  .row:hover,
  .row:focus-within {
    background: var(--color-fill);
  }
  .open {
    flex: 1;
    min-width: 0;
    display: flex;
    align-items: center;
    gap: 12px;
    padding: 10px 6px 10px 12px;
    color: var(--color-text);
    text-decoration: none;
    border-radius: var(--radius-lg, 14px);
    outline: none;
  }
  .open:focus-visible {
    box-shadow: 0 0 0 2px var(--color-accent, var(--mode-accent));
  }
  .text {
    display: flex;
    flex-direction: column;
    min-width: 0;
  }
  .name {
    font-size: 14px;
    font-weight: 600;
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
  }
  .lang {
    font-size: 12px;
  }
  .row :global(.pin) {
    margin-right: 6px;
    opacity: 0;
  }
  .row:hover :global(.pin),
  .row:focus-within :global(.pin),
  .row :global(.pin.on) {
    opacity: 1;
  }
  .none {
    grid-column: 1 / -1;
  }
</style>
