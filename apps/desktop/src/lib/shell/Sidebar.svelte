<script lang="ts">
  import { page } from '$app/state';
  import Icon from '$lib/ds/components/Icon.svelte';
  import IconButton from '$lib/ds/components/IconButton.svelte';
  import { tooltip } from '$lib/ds/components/tooltip.svelte';
  import { account } from '$lib/account/store.svelte';
  import { continueOn } from '$lib/continueOn/store.svelte';
  import { downloads } from '$lib/downloads/store.svelte';
  import { filterEntries, inCategory, visibleCategories } from '$lib/manga/library';
  import { defaultCovered, smartTabs } from '$lib/manga/smart';
  import { library, libraryPrefs, smartContext, updateJob } from '$lib/manga/stores.svelte';
  import type { MediaMode } from '$lib/media';
  import { mediaLibrary } from '$lib/media/library.svelte';
  import { novelStore } from '$lib/novels/store.svelte';
  import { hiddenCategories, videoPrefs, videoSmartContext } from '$lib/media/library-prefs.svelte';
  import { matchesVideoSmart, sectionCategories } from '$lib/media/library-view';
  import { smartKey, visibleCategories as shownCategories } from '$lib/library/layout';
  import { smartName } from '$lib/manga/smart';
  import { modes, sections, subsections, type SectionId } from '$lib/nav';
  import { afterNavigate, goto } from '$app/navigation';
  import { navMemory } from './navMemory.svelte';
  import { jumpToCategory } from '$lib/library/jump.svelte';
  import { isMac } from '$lib/platform';
  import { settings } from '$lib/settings/settings.svelte';
  import { sourceSummary } from '$lib/sources/summary.svelte';
  import { ui } from '$lib/stores/ui.svelte';
  import { updater } from '$lib/updater/updater.svelte';
  import CrescentO from '$lib/ds/brand/CrescentO.svelte';
  import Wordmark from '$lib/ds/brand/Wordmark.svelte';
  import ModeSwitcher from './ModeSwitcher.svelte';
  import ModeSwitcherFlat from './ModeSwitcherFlat.svelte';

  let { collapsed }: { collapsed: boolean } = $props();
  $effect(() => {
    account.start();
    continueOn.start();
  });
  // The Sources item's counts: loaded a moment after launch, then kept fresh by Manage sources.
  $effect(() => {
    const t = setTimeout(() => void sourceSummary.load(), 1200);
    return () => clearTimeout(t);
  });
  /** Search is a section (the full search page); ⌘K in the top bar is the quick jump. Sources is one item at the bottom. */
  const navSections = sections;
  const enabledModes = $derived(modes.filter((m) => settings.value.enabledModes[m.id]));
  const srcLine = $derived.by(() => {
    const s = sourceSummary.value;
    if (!s) return 'Every section';
    if (!s.servers) return `${s.sources} ${s.sources === 1 ? 'source' : 'sources'}`;
    return `${s.sources} · ${s.servers} ${s.servers === 1 ? 'server' : 'servers'}`;
  });

  // Categories fold (remembered on this computer).
  const CATS_KEY = 'yorin.sidebar.categories';
  let catsOpen = $state(readCatsOpen());
  function readCatsOpen() {
    try {
      return localStorage.getItem(CATS_KEY) !== 'closed';
    } catch {
      return true;
    }
  }
  function toggleCats() {
    catsOpen = !catsOpen;
    try {
      localStorage.setItem(CATS_KEY, catsOpen ? 'open' : 'closed');
    } catch {
      /* storage off: lasts this visit */
    }
  }

  // The active item's highlight slides from item to item (one element, moved with a transform).
  let navList = $state<HTMLElement>();
  let ind = $state<{ y: number; h: number } | null>(null);
  $effect(() => {
    void current;
    void collapsed;
    void manga;
    void ui.width;
    const list = navList;
    if (!list) return;
    const raf = requestAnimationFrame(() => {
      const a = list.querySelector<HTMLElement>('a[aria-current="page"]');
      ind = a ? { y: a.offsetTop, h: a.offsetHeight } : null;
    });
    return () => cancelAnimationFrame(raf);
  });
  const friendsBadge = $derived(account.active ? account.unseen + account.incomingRequests : 0);
  // A title page shows under the section it was opened from; each section remembers its last page (navMemory).
  afterNavigate((n) => {
    if (n.to?.url) navMemory.visit(n.from?.url ?? null, n.to.url, settings.value.mode);
  });
  const current = $derived((void navMemory.version, navMemory.sectionOf(page.url)));
  /** A sidebar click: back to the section's last page, or its first page when you're already in it. */
  function go(e: MouseEvent, id: SectionId, home: string) {
    if (e.button !== 0 || e.metaKey || e.ctrlKey || e.shiftKey || e.altKey) return;
    e.preventDefault();
    void goto(navMemory.target(id, home, current, settings.value.mode));
  }
  const manga = $derived(settings.value.mode === 'manga');
  const novels = $derived(settings.value.mode === 'novels');
  const mediaMode = $derived(settings.value.mode as MediaMode);
  const badges: Record<string, number> = $derived({
    updates: manga
      ? (updateJob.progress?.newChapters ?? 0)
      : novels
        ? novelStore.updates.filter((u) => !u.read).length
        : mediaLibrary.newEpisodes(mediaMode),
    // Only what is transferring right now: queued, waiting (on battery) and paused items are not "downloading".
    downloads: downloads.running,
  });
  /** The manga library's tabs as the library shows them: your categories, then smart ones (✨). */
  function mangaCats() {
    const prefs = libraryPrefs();
    const ctx = smartContext();
    const hideDefault = defaultCovered(
      prefs.hideCoveredDefault,
      filterEntries(library.entries, prefs.filters),
      prefs.smartCategories,
      ctx,
    );
    return [
      ...visibleCategories(library.categories, library.entries)
        .filter((c) => !(hideDefault && c.id === 0))
        .map((c) => ({
          key: String(c.id),
          name: c.name,
          href: `/library?category=${c.id}`,
          count: inCategory(library.entries, c.id).length,
        })),
      ...smartTabs(library.entries, prefs.smartCategories, ctx).map((t) => ({
        key: String(t.id),
        name: t.name,
        href: `/library?category=${t.id}`,
        count: t.entries.length,
      })),
    ];
  }
  /** The Anime or Movies & TV library's own categories, then its smart ones (✨), as its tabs show them. */
  function mediaCats() {
    const entries = mediaLibrary.entries(mediaMode);
    const ctx = videoSmartContext(mediaLibrary.categories);
    return [
      ...sectionCategories(mediaLibrary.categories, mediaMode).map((c) => ({
        key: String(c.id),
        name: c.name,
        href: `/library?category=${c.id}`,
        count: entries.filter((e) => e.categoryIds.includes(c.id)).length,
      })),
      ...videoPrefs(mediaMode)
        .smartCategories.filter((c) => !c.hidden)
        .map((c) => ({
          key: smartKey(c.id),
          name: smartName(c),
          href: `/library?category=${smartKey(c.id)}`,
          count: entries.filter((e) => matchesVideoSmart(e, c, ctx)).length,
        })),
    ];
  }
  /** The Novels library's categories, as its tabs show them. */
  function novelCats() {
    return novelStore.categories.map((c) => ({
      key: String(c.id),
      name: c.name,
      href: `/library?category=${c.id}`,
      count: novelStore.entries.filter((e) => e.categoryIds.includes(c.id)).length,
    }));
  }
  // "Show in library" off leaves a category out here too.
  const cats = $derived.by(() => {
    if (novels) return novelCats();
    const list = manga ? mangaCats() : mediaCats();
    const hidden = hiddenCategories(manga ? 'manga' : mediaMode);
    return hidden.length ? shownCategories(list, hidden) : list;
  });
</script>

<nav class="sidebar" class:collapsed class:logo={settings.value.sidebarLogo} aria-label="Sidebar">
  <div class="top" data-tauri-drag-region>
    {#if settings.value.sidebarLogo && (!isMac || !collapsed)}
      <a class="brand" href="/" aria-label="Yorin home">
        <CrescentO size={22} />
        {#if !collapsed}
          <span class="wm"><Wordmark height={15} /></span>
          <span class="kanji jp" aria-hidden="true">夜輪</span>
        {/if}
      </a>
    {/if}
    {#if !collapsed}
      <span class="spacer" data-tauri-drag-region></span>
      <IconButton
        icon="sidebar"
        label="Hide sidebar"
        shortcut="Mod+\"
        size="sm"
        onclick={() => settings.set('sidebarCollapsed', true)}
      />
    {:else}
      <!-- Collapsed, the toggle stays at the top too (it used to jump to the bottom). -->
      <IconButton
        icon="sidebar"
        label="Show sidebar"
        shortcut="Mod+\"
        size="sm"
        onclick={() => settings.set('sidebarCollapsed', false)}
      />
    {/if}
  </div>

  <div class="scroll">
    <div class="block">
      {#if settings.value.sectionsStyle === 'flat'}<ModeSwitcherFlat
          {collapsed}
          vertical={settings.value.sectionsLayout === 'vertical'}
        />{:else}<ModeSwitcher {collapsed} />{/if}
    </div>

    <ul class="nav" bind:this={navList}>
      {#if ind}
        <li
          class="ind"
          aria-hidden="true"
          style:transform="translateY({ind.y}px)"
          style:height="{ind.h}px"
        ></li>
      {/if}
      {#each navSections as s (s.id)}
        {@const i = sections.findIndex((x) => x.id === s.id)}
        <li>
          <a
            href={s.href}
            onclick={(e) => go(e, s.id, s.href)}
            class:active={current === s.id}
            aria-current={current === s.id ? 'page' : undefined}
            use:tooltip={collapsed ? { text: s.label, shortcut: `Mod+${i + 1}`, side: 'right' } : undefined}
          >
            <Icon name={s.icon} size={18} stroke={current === s.id ? 2.1 : 1.8} />
            {#if !collapsed}<span class="label">{s.label}</span>{/if}
            {#if badges[s.id]}
              <span class="count" aria-label="{badges[s.id]} new">{badges[s.id]}</span>
            {/if}
          </a>
        </li>
        <!-- History and Tracking under Home (History is manga-only for now); Sources has its own item below. -->
        {#each subsections.filter((x) => x.parent === s.id && x.id !== 'sources' && (manga || novels || x.id !== 'history')) as sub (sub.id)}
          <li>
            <a
              href={sub.href}
              onclick={(e) => go(e, sub.id, sub.href)}
              class="sub"
              class:active={current === sub.id}
              aria-current={current === sub.id ? 'page' : undefined}
              use:tooltip={collapsed
                ? { text: sub.label, shortcut: sub.shortcut || undefined, side: 'right' }
                : undefined}
            >
              <Icon name={sub.icon} size={collapsed ? 17 : 16} stroke={current === sub.id ? 2.1 : 1.8} />
              {#if !collapsed}<span class="label">{sub.label}</span>{/if}
            </a>
          </li>
        {/each}
      {/each}
    </ul>

    {#if !collapsed && cats.length}
      <div class="cats">
        <button
          type="button"
          class="cats-head"
          aria-expanded={catsOpen}
          aria-controls="sidebar-categories"
          onclick={toggleCats}
        >
          <span class="t-overline">Categories</span>
          <span class="chev" class:shut={!catsOpen}><Icon name="chevron-down" size={12} stroke={2.4} /></span>
        </button>
        <div class="fold" class:open={catsOpen} id="sidebar-categories" inert={!catsOpen}>
          <ul>
            {#each cats as c (c.key)}
              <li>
                <a href={c.href} onclick={() => jumpToCategory(c.key)}>
                  <span class="dot"></span>
                  <span class="label">{c.name}</span>
                  <span class="n tabular">{c.count}</span>
                </a>
              </li>
            {/each}
          </ul>
        </div>
      </div>
    {/if}
  </div>

  <div class="bottom">
    {#if updater.hasUpdate}
      <button
        type="button"
        class="update"
        onclick={() => (ui.updateOpen = true)}
        aria-label={collapsed ? 'Update available' : undefined}
        use:tooltip={collapsed ? { text: 'Update available', side: 'right' } : undefined}
      >
        <span class="pulse"><Icon name="download" size={15} stroke={2.4} /></span>
        {#if !collapsed}
          <span class="u-text">
            <strong>{updater.state.kind === 'ready' ? 'Update ready' : 'Update available'}</strong>
            <span>
              Yorin {'version' in updater.state ? updater.state.version : ''} · {updater.state.kind ===
              'ready'
                ? 'Restart'
                : 'Install'}
            </span>
          </span>
        {/if}
      </button>
    {/if}
    <a
      href="/sources"
      onclick={(e) => go(e, 'sources', '/sources')}
      class="sources"
      class:active={current === 'sources'}
      aria-current={current === 'sources' ? 'page' : undefined}
      aria-label={collapsed ? 'Sources' : undefined}
      use:tooltip={collapsed ? { text: 'Sources', side: 'right' } : undefined}
    >
      <span class="s-tile"><Icon name="puzzle" size={18} stroke={1.8} /></span>
      {#if !collapsed}
        <span class="s-text">
          <span class="s-name">Sources</span>
          <span class="s-line">
            {#each enabledModes as m (m.id)}<span class="sd" style:background="var(--mode-{m.id})"
              ></span>{/each}
            <span class="s-meta tabular">{srcLine}</span>
          </span>
        </span>
      {/if}
      {#if sourceSummary.value?.updates}
        <span class="count" aria-label="{sourceSummary.value.updates} with updates">
          {sourceSummary.value.updates}
        </span>
      {/if}
    </a>
    <span class="rule" aria-hidden="true"></span>
    {#if account.active}
      <a
        href="/friends"
        class="settings"
        class:active={current === 'friends'}
        aria-current={current === 'friends' ? 'page' : undefined}
        use:tooltip={collapsed ? { text: 'Friends', side: 'right' } : undefined}
      >
        <Icon name="users" size={18} stroke={current === 'friends' ? 2.1 : 1.8} />
        {#if !collapsed}<span class="label">Friends</span>{/if}
        {#if friendsBadge}<span class="count" aria-label="{friendsBadge} new">{friendsBadge}</span>{/if}
      </a>
    {/if}
    <a
      href="/settings"
      class="settings"
      class:active={current === 'settings'}
      aria-current={current === 'settings' ? 'page' : undefined}
      use:tooltip={collapsed ? { text: 'Settings', shortcut: 'Mod+,', side: 'right' } : undefined}
    >
      <Icon name="settings" size={18} stroke={1.8} />
      {#if !collapsed}<span class="label">Settings</span>{/if}
    </a>
  </div>
</nav>

<style>
  .sidebar {
    height: 100%;
    display: flex;
    flex-direction: column;
    background: linear-gradient(
      180deg,
      var(--color-sidebar),
      color-mix(in srgb, var(--color-sidebar) 94%, var(--color-primary))
    );
    border-right: 1px solid var(--color-hairline);
    width: var(--layout-sidebar);
    transition: width var(--dur-slow) var(--ease-out);
    overflow: hidden;
  }
  :global(:root[data-vibrancy='on']) .sidebar {
    background: var(--color-sidebar-glass);
  }
  /* macOS: the vibrancy material is already a tinted blur, so only a light wash of the palette goes on top. */
  :global(:root[data-vibrancy='on'][data-platform='macos']) .sidebar {
    background: color-mix(in srgb, var(--color-sidebar) 30%, transparent);
  }
  .collapsed {
    width: var(--layout-sidebarCollapsed);
  }
  .top {
    height: var(--layout-titlebar);
    flex: none;
    display: flex;
    align-items: center;
    padding: 0 10px 0 18px;
    gap: 8px;
  }
  /* macOS: the window buttons sit in the first row; the logo goes in a row under them. */
  :global(:root[data-platform='macos']) .sidebar.logo:not(.collapsed) .top {
    height: auto;
    padding: calc(var(--layout-titlebar) - 4px) 10px 6px 18px;
  }
  :global(:root[data-platform='macos']) .top {
    padding-left: 80px;
  }
  /* Collapsed: the logo and the toggle centred in a column (macOS: under the window buttons). */
  .collapsed .top {
    height: auto;
    flex-direction: column;
    justify-content: center;
    padding: 10px 0 6px;
    gap: 8px;
  }
  .collapsed .brand {
    justify-content: center;
  }
  :global(:root[data-platform='macos']) .collapsed .top {
    padding: calc(var(--layout-titlebar) - 4px) 0 6px;
  }
  .spacer {
    flex: 1;
    align-self: stretch;
  }
  .brand {
    display: flex;
    align-items: center;
    gap: 8px;
    min-width: 0;
    color: var(--color-text);
  }
  .wm {
    margin-top: 2px;
  }
  .kanji {
    font-size: 12px;
    font-weight: 700;
    color: var(--mode-manga);
    opacity: 0.85;
    white-space: nowrap;
  }
  .scroll {
    flex: 1;
    overflow-y: auto;
    padding: 8px 12px 12px;
    display: flex;
    flex-direction: column;
    gap: 14px;
  }
  .collapsed .scroll {
    padding: 4px 10px;
  }
  :global(:root[data-platform='macos']) .collapsed .scroll {
    padding-top: 0;
  }
  .block {
    padding-bottom: 4px;
  }
  ul {
    list-style: none;
    margin: 0;
    padding: 0;
    display: flex;
    flex-direction: column;
    gap: 2px;
  }
  .nav {
    position: relative;
    isolation: isolate;
  }
  /* The sliding highlight: a soft pill with the accent bar on its left edge. */
  .ind {
    position: absolute;
    z-index: -1;
    top: 0;
    left: 0;
    right: 0;
    border-radius: 12px;
    background: var(--color-fill-2);
    pointer-events: none;
    transition:
      transform var(--dur-page) var(--ease-lift),
      height var(--dur-slow) var(--ease-out);
  }
  .ind::before {
    content: '';
    position: absolute;
    left: -12px;
    top: 8px;
    bottom: 8px;
    width: 3px;
    border-radius: 3px;
    background: var(--mode-accent, var(--color-primary));
    box-shadow: 0 0 10px var(--mode-accent, var(--color-primary));
  }
  .collapsed .ind::before {
    left: -10px;
  }
  .nav a,
  .settings,
  .cats a {
    display: flex;
    align-items: center;
    gap: 12px;
    height: 36px;
    padding: 0 12px;
    border-radius: 12px;
    color: var(--color-text-2);
    font-size: 14px;
    font-weight: 600;
    transition:
      background var(--dur-fast),
      color var(--dur-fast);
  }
  .nav a :global(.yorin-icon),
  .settings :global(.yorin-icon) {
    flex: none;
  }
  .nav a:hover:not(.active),
  .settings:hover,
  .cats a:hover {
    background: var(--color-hover);
    color: var(--color-text);
  }
  .nav a.active {
    color: var(--color-text);
  }
  .settings.active {
    background: var(--color-fill-2);
    color: var(--color-text);
  }
  .nav a.active :global(.yorin-icon),
  .settings.active :global(.yorin-icon) {
    color: var(--mode-accent, var(--color-primary));
  }
  .nav a.sub {
    height: 30px;
    padding-left: 40px;
    font-size: 13px;
  }
  .collapsed .nav a,
  .collapsed .settings {
    justify-content: center;
    padding: 0;
    height: 40px;
    position: relative;
  }
  .label {
    flex: 1;
    white-space: nowrap;
    overflow: hidden;
    text-overflow: ellipsis;
  }
  .count {
    min-width: 22px;
    height: 18px;
    padding: 0 7px;
    border-radius: 999px;
    background: var(--mode-accent, var(--color-primary));
    color: var(--mode-on, #fff);
    font-size: 11px;
    font-weight: 800;
    line-height: 18px;
    text-align: center;
  }
  .collapsed .count {
    position: absolute;
    top: 3px;
    right: 3px;
    min-width: 16px;
    height: 16px;
    padding: 0 4px;
    line-height: 16px;
    font-size: 10px;
  }
  .cats {
    display: flex;
    flex-direction: column;
    gap: 2px;
  }
  .cats-head {
    display: flex;
    align-items: center;
    justify-content: space-between;
    height: 26px;
    padding: 0 12px;
    border: none;
    border-radius: 8px;
    background: none;
    color: var(--color-text-3);
  }
  .cats-head:hover {
    color: var(--color-text-2);
  }
  .cats-head .t-overline {
    color: inherit;
    letter-spacing: 0.14em;
  }
  .chev {
    display: grid;
    transition: transform var(--dur-slow) var(--ease-lift);
  }
  .chev.shut {
    transform: rotate(-90deg);
  }
  /* Folds by animating the track from 0fr to 1fr: no measuring, and it stops wherever the list ends. */
  .fold {
    display: grid;
    grid-template-rows: 0fr;
    opacity: 0;
    transition:
      grid-template-rows var(--dur-page) var(--ease-out),
      opacity var(--dur-slow) var(--ease-out);
  }
  .fold.open {
    grid-template-rows: 1fr;
    opacity: 1;
  }
  .fold > ul {
    min-height: 0;
    overflow: hidden;
  }
  .cats a {
    height: 30px;
    font-size: 13px;
  }
  .dot {
    width: 8px;
    height: 8px;
    border-radius: 50%;
    margin: 0 4px 0 5px;
    background: var(--mode-accent, var(--color-primary));
    opacity: 0.6;
  }
  .n {
    font-size: 11px;
    font-weight: 700;
    color: var(--color-text-3);
  }
  .bottom {
    flex: none;
    display: flex;
    flex-direction: column;
    gap: 4px;
    padding: 10px 12px 12px;
  }
  .collapsed .bottom {
    align-items: center;
    padding: 10px;
  }
  .collapsed .settings,
  .collapsed .sources {
    width: 100%;
  }
  .rule {
    align-self: stretch;
    height: 1px;
    margin: 4px 0;
    background: var(--color-hairline);
  }
  /* The app update as a gold card (the brand accent) while one is waiting. */
  .update {
    display: flex;
    align-items: center;
    gap: 10px;
    margin-bottom: 4px;
    padding: 9px 10px;
    border: none;
    border-radius: 14px;
    background: linear-gradient(135deg, #ffd49c, #ffc27a);
    color: #0b0a1c;
    text-align: left;
    box-shadow: 0 10px 24px -12px #ffc27a;
    animation: yorin-fade-up var(--dur-page) var(--ease-spring);
    transition:
      transform var(--dur-lift) var(--ease-lift),
      box-shadow var(--dur-slow);
  }
  .update:hover {
    transform: translateY(-2px);
    box-shadow: 0 14px 28px -12px #ffc27a;
  }
  .collapsed .update {
    padding: 6px;
  }
  .pulse {
    position: relative;
    display: grid;
    place-items: center;
    width: 30px;
    height: 30px;
    border-radius: 10px;
    background: #0b0a1c;
    color: #ffc27a;
    flex: none;
  }
  .pulse::after {
    content: '';
    position: absolute;
    inset: 0;
    border-radius: 10px;
    animation: ping 2.4s var(--ease-out) infinite;
  }
  @keyframes ping {
    0% {
      box-shadow: 0 0 0 0 rgb(11 10 28 / 0.45);
    }
    70%,
    100% {
      box-shadow: 0 0 0 9px transparent;
    }
  }
  .u-text {
    display: flex;
    flex-direction: column;
    gap: 1px;
    font-size: 11px;
    line-height: 1.3;
  }
  .u-text strong {
    font-size: 13px;
    font-weight: 800;
  }
  .u-text span {
    font-weight: 600;
    color: #3b2a12;
  }
  /* One Sources item for every section: a dot per section, the totals, and updates as a badge. */
  .sources {
    display: flex;
    align-items: center;
    gap: 12px;
    padding: 7px 10px 7px 7px;
    border-radius: 14px;
    background: var(--color-fill);
    box-shadow: inset 0 0 0 1px var(--color-hairline);
    color: var(--color-text);
    transition:
      background var(--dur-fast),
      box-shadow var(--dur-fast);
  }
  .sources:hover {
    background: var(--color-fill-2);
  }
  .sources.active {
    background: color-mix(in srgb, var(--mode-accent, var(--color-primary)) 14%, transparent);
    box-shadow: inset 0 0 0 1px color-mix(in srgb, var(--mode-accent, var(--color-primary)) 40%, transparent);
  }
  .collapsed .sources {
    position: relative;
    justify-content: center;
    padding: 4px 0;
    background: none;
    box-shadow: none;
  }
  .s-tile {
    display: grid;
    place-items: center;
    width: 32px;
    height: 32px;
    border-radius: 10px;
    flex: none;
    color: var(--color-text);
    background: linear-gradient(135deg, var(--color-elevated), var(--color-card));
    box-shadow: inset 0 0 0 1px var(--color-separator);
  }
  .s-text {
    flex: 1;
    min-width: 0;
    display: flex;
    flex-direction: column;
    gap: 3px;
  }
  .s-name {
    font-size: 14px;
    font-weight: 700;
  }
  .s-line {
    display: flex;
    align-items: center;
    gap: 4px;
    min-width: 0;
  }
  .sd {
    width: 7px;
    height: 7px;
    border-radius: 50%;
    flex: none;
  }
  .s-meta {
    margin-left: 4px;
    font-size: 11px;
    font-weight: 600;
    color: var(--color-text-3);
    white-space: nowrap;
    overflow: hidden;
    text-overflow: ellipsis;
  }
  .sources .count {
    background: var(--color-fill-2);
    color: var(--color-text);
  }
</style>
