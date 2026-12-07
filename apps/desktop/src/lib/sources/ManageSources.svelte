<script lang="ts">
  import { untrack } from 'svelte';
  import { goto, replaceState } from '$app/navigation';
  import { page } from '$app/state';
  import { api, errorText } from '$lib/api';
  import type { ExtensionInfo, Repo, SourceInfo } from '$lib/api/types';
  import Button from '$lib/ds/components/Button.svelte';
  import EmptyState from '$lib/ds/components/EmptyState.svelte';
  import Icon from '$lib/ds/components/Icon.svelte';
  import IconButton from '$lib/ds/components/IconButton.svelte';
  import IconSquare from '$lib/ds/components/IconSquare.svelte';
  import SearchField from '$lib/ds/components/SearchField.svelte';
  import Skeleton from '$lib/ds/components/Skeleton.svelte';
  import Toggle from '$lib/ds/components/Toggle.svelte';
  import { contextMenu, type MenuItem } from '$lib/ds/components/contextmenu.svelte';
  import { tooltip } from '$lib/ds/components/tooltip.svelte';
  import { keys } from '$lib/keys/scopes.svelte';
  import FindRepositories from '$lib/components/FindRepositories.svelte';
  import Page from '$lib/components/Page.svelte';
  import { downloads } from '$lib/downloads/store.svelte';
  import { langName } from '$lib/manga/format';
  import { openMenu } from '$lib/manga/menu';
  import SelectionBar from '$lib/manga/SelectionBar.svelte';
  import SourceIcon from '$lib/manga/SourceIcon.svelte';
  import { sources as sourcesStore } from '$lib/manga/stores.svelte';
  import AddAddonSheet from '$lib/media/AddAddonSheet.svelte';
  import AddPluginRepoSheet from '$lib/media/AddPluginRepoSheet.svelte';
  import AddServerSheet from '$lib/media/AddServerSheet.svelte';
  import { mediaApi } from '$lib/media';
  import { librarySources } from '$lib/media/library-sources';
  import { serverHealth } from '$lib/media/server-health.svelte';
  import { serverHref, serverLine, serversApi, type MediaServer } from '$lib/media/servers';
  import { shareHref, shareLine, sharesApi, type MediaShare } from '$lib/media/shares';
  import SourceSettingsSheet from '$lib/media/SourceSettingsSheet.svelte';
  import {
    openLink,
    SUWAYOMI_GUIDE,
    SUWAYOMI_WHY,
    suwayomiApi,
    suwayomiHref,
    suwayomiLine,
    type SuwayomiServer,
  } from '$lib/media/suwayomi';
  import { torboxApi } from '$lib/media/torbox';
  import type { MediaExtension, MediaRepo, PluginProvider, PluginRepo, StremioAddon } from '$lib/media/types';
  import { modes } from '$lib/nav';
  import { explainRepoFailure, repoLinkKind, repoLinkMessage, type RepoLinkKind } from '$lib/repoLink';
  import { settings } from '$lib/settings/settings.svelte';
  import { ui } from '$lib/stores/ui.svelte';
  import { trackingApi } from '$lib/tracking';
  import ManageSection from './ManageSection.svelte';
  import RemoveSheet from './RemoveSheet.svelte';
  import {
    addonItem,
    addonsFor,
    asTab,
    forKind,
    isOrphan,
    itemKey,
    mangaSourceItem,
    mangaTitleCounts,
    matches,
    mediaSourceItem,
    mediaTitleCounts,
    pluginRepoItem,
    repoItem,
    runRemoval,
    sameRepo,
    sectionsOf,
    serverItem,
    sourceTotals,
    suwayomiTitleCounts,
    validateRepoUrl,
    type ManageItem,
    type ManageKind,
    type ManageTab,
    type RemovalPlan,
  } from './manage';
  import { sourceSummary } from './summary.svelte';

  /**
   * Manage sources (same concept on iOS and Android). The All tab (what the sidebar's Sources item opens) shows every
   * section's servers as cards, installed sources and add-ons, and repositories together, each marked with its
   * section's dot. One tab per library kind has Repositories (with the add field), Installed sources, Add-ons and
   * Plugins (anime, Movies & TV), Servers and Available, each searchable and collapsible.
   * Everything added can be removed from its row, its right-click menu, or a multi-selection ("Remove N").
   * Removing a repo offers to remove the sources it brought in; removing a server forgets it and its sources;
   * library titles always stay.
   */
  type Section = 'repos' | 'installed' | 'addons' | 'plugins' | 'servers' | 'available';

  // ── Tab, search, sections ─────────────────────────────────────────────────────────────────────
  const kindModes = $derived(
    modes.filter((m) => settings.value.enabledModes[m.id] || m.id === settings.value.mode),
  );
  let kind = $state<ManageTab>(asTab(page.url.searchParams.get('kind')) ?? initialTab(page.url));
  /** No ?kind=: All, unless the link points at a section that only a kind's tab has. */
  function initialTab(url: typeof page.url): ManageTab {
    return url.searchParams.has('section') || url.searchParams.has('tab') || url.searchParams.has('add')
      ? settings.value.mode
      : 'all';
  }
  let query = $state('');

  const OPEN_KEY = 'yorin.manageSources.open';
  function loadOpen(): Record<string, boolean> {
    try {
      return JSON.parse(localStorage.getItem(OPEN_KEY) ?? '{}');
    } catch {
      return {};
    }
  }
  let opened = $state<Record<string, boolean>>(loadOpen());
  const isOpen = (s: Section) => !!query.trim() || (opened[`${kind}:${s}`] ?? s !== 'available');
  function setOpen(s: Section, v: boolean) {
    opened = { ...opened, [`${kind}:${s}`]: v };
    try {
      localStorage.setItem(OPEN_KEY, JSON.stringify(opened));
    } catch {
      /* storage off: open state lasts this visit */
    }
  }
  /** Opens a section and scrolls to it (links from elsewhere, "Open Add-ons"). */
  function reveal(s: Section) {
    setOpen(s, true);
    requestAnimationFrame(() =>
      document.getElementById(`ms-${s}`)?.scrollIntoView({ behavior: 'smooth', block: 'start' }),
    );
  }

  // Links into the page: ?kind=, ?section= (older links use ?tab=), &add=1 focuses the repo field.
  const sectionOf: Record<string, Section> = {
    repos: 'repos',
    extensions: 'available',
    available: 'available',
    sources: 'installed',
    installed: 'installed',
    addons: 'addons',
    plugins: 'plugins',
    servers: 'servers',
  };
  function applyParams(url: typeof page.url) {
    const k = asTab(url.searchParams.get('kind'));
    if (k && k !== kind) kind = k;
    else if (!k && kind === 'all' && initialTab(url) !== 'all') kind = initialTab(url);
    const sec = sectionOf[url.searchParams.get('section') ?? url.searchParams.get('tab') ?? ''];
    if (sec) reveal(sec);
    if (url.searchParams.has('add')) queueMicrotask(() => repoInput?.focus());
  }
  $effect(() => {
    const url = page.url;
    untrack(() => applyParams(url));
  });
  $effect(() => {
    const url = new URL(page.url.href);
    if (url.searchParams.get('kind') === kind && !url.searchParams.has('tab')) return;
    url.searchParams.set('kind', kind);
    for (const k of ['tab', 'add', 'section']) url.searchParams.delete(k);
    void replaceState(url, {});
  });

  // ── Data ──────────────────────────────────────────────────────────────────────────────────────
  let mangaRepos = $state<Repo[] | null>(null);
  let mangaExts = $state<ExtensionInfo[] | null>(null);
  let mangaSrcs = $state<SourceInfo[]>([]);
  let mangaError = $state<string | null>(null);
  let mediaRepos = $state<MediaRepo[] | null>(null);
  let mediaExts = $state<MediaExtension[] | null>(null);
  let addons = $state<StremioAddon[] | null>(null);
  let plugins = $state<PluginRepo[] | null>(null);
  let mediaError = $state<string | null>(null);
  let suwayomi = $state<SuwayomiServer[] | null>(null);
  let mediaServers = $state<MediaServer[] | null>(null);
  let shares = $state<MediaShare[] | null>(null);
  let tmdbSet = $state(false);
  let tmdbKey = $state('');
  let torboxOn = $state(false);
  let titleCounts = $state(new Map<string, number>());
  let refreshing = $state(false);
  let busy = $state<Record<string, boolean>>({});

  async function loadManga(refresh = false) {
    try {
      [mangaRepos, mangaExts, mangaSrcs] = await Promise.all([
        api.repos(),
        api.extensions(refresh),
        sourcesStore.load(),
      ]);
      mangaError = null;
    } catch (e) {
      mangaError = errorText(e);
    }
  }
  async function loadMedia(refresh = false) {
    try {
      [mediaRepos, mediaExts, addons] = await Promise.all([
        mediaApi.repos(),
        mediaApi.extensions(refresh),
        mediaApi.addons(),
      ]);
      mediaError = null;
    } catch (e) {
      mediaError = errorText(e);
    }
  }
  const loadPlugins = async () => (plugins = await mediaApi.pluginRepos().catch(() => []));
  const loadTmdb = async () => (tmdbSet = await trackingApi.tmdbKeySet().catch(() => false));
  async function loadServers() {
    [suwayomi, mediaServers, shares] = await Promise.all([
      suwayomiApi.list().catch(() => []),
      serversApi.list().catch(() => []),
      sharesApi.list().catch(() => []),
    ]);
    // "Can't reach" next to a server: one cheap status request per server, shared with the Library.
    for (const s of librarySources(mediaServers, shares)) void serverHealth.refresh(s);
  }
  /** Library titles per source and server, for "N titles use this" (best effort). */
  async function loadCounts() {
    const [manga, anime, movies] = await Promise.all([
      api.library().catch(() => []),
      mediaApi.library('anime').catch(() => []),
      mediaApi.library('movies').catch(() => []),
    ]);
    const media = mediaTitleCounts([...anime, ...movies]);
    titleCounts = new Map([
      ...[...mangaTitleCounts(manga, mangaExts ?? [])].map(
        ([pkg, n]) => [itemKey('source', 'manga', pkg), n] as const,
      ),
      ...[...suwayomiTitleCounts(manga, suwayomi ?? [])].map(
        ([id, n]) => [itemKey('server', 'suwayomi', id), n] as const,
      ),
      ...[...media].flatMap(([id, n]) => [
        [itemKey('source', 'media', id), n] as const,
        [itemKey('server', 'jellyfin', id), n] as const,
        [itemKey('server', 'share', id), n] as const,
      ]),
    ]);
  }
  const loadAll = async (refresh = false) => {
    await Promise.all([loadManga(refresh), loadMedia(refresh), loadPlugins(), loadServers()]);
    void loadCounts();
  };

  $effect(() => {
    untrack(() => {
      void loadAll();
      void loadTmdb();
      void torboxApi.connected().then(
        (on) => (torboxOn = on),
        () => {},
      );
    });
  });

  // ── What the current tab shows ────────────────────────────────────────────────────────────────
  const isAll = $derived(kind === 'all');
  const isManga = $derived(kind === 'manga');
  const domain = $derived(isManga ? 'manga' : 'media');
  const loaded = $derived(isAll ? !!mangaExts && !!mediaExts : isManga ? !!mangaExts : !!mediaExts);
  const loadError = $derived(isAll ? (mangaError ?? mediaError) : isManga ? mangaError : mediaError);
  const repos = $derived<(Repo | MediaRepo)[]>((isManga ? mangaRepos : mediaRepos) ?? []);
  const reposOf = (dom: 'manga' | 'media'): (Repo | MediaRepo)[] =>
    (dom === 'manga' ? mangaRepos : mediaRepos) ?? [];

  const mangaInstalled = $derived((mangaExts ?? []).filter((e) => e.installed));
  const mediaInstalled = $derived((mediaExts ?? []).filter((e) => e.installed));
  /** Every installed source on the page, for the repo → sources mapping. */
  const installedItems = $derived([
    ...mangaInstalled.map(mangaSourceItem),
    ...mediaInstalled.map(mediaSourceItem),
  ]);

  const q = $derived(query.trim());
  const shownRepos = $derived(repos.filter((r) => matches(q, r.name, r.url)));
  const local = $derived(mangaSrcs.find((s) => s.isLocal));
  const showLocal = $derived((isManga || isAll) && !!local && matches(q, 'Local', 'comics on this computer'));
  /** All: every repository, manga and media (plugin repositories are listed with them). */
  const shownMangaRepos = $derived((mangaRepos ?? []).filter((r) => matches(q, r.name, r.url)));
  const shownMediaRepos = $derived((mediaRepos ?? []).filter((r) => matches(q, r.name, r.url)));

  const kindMangaInstalled = $derived(
    mangaInstalled.filter((e) =>
      matches(q, e.name, langName(e.lang), e.pkg, ...e.sources.map((s) => s.name)),
    ),
  );
  const kindMediaAll = $derived((mediaExts ?? []).filter((e) => kind === 'all' || forKind(e, kind)));
  const kindMediaInstalled = $derived(
    kindMediaAll.filter((e) => e.installed && matches(q, e.name, langName(e.lang), e.types.join(' '))),
  );
  const installedTotal = $derived(
    isManga ? mangaInstalled.length + (local ? 1 : 0) : kindMediaAll.filter((e) => e.installed).length,
  );
  const installedShown = $derived(
    isManga ? kindMangaInstalled.length + (showLocal ? 1 : 0) : kindMediaInstalled.length,
  );

  const mangaAvailable = $derived((mangaExts ?? []).filter((e) => !e.installed));
  const mediaAvailable = $derived(kindMediaAll.filter((e) => !e.installed));
  const availableTotal = $derived(isManga ? mangaAvailable.length : mediaAvailable.length);
  const shownMangaAvailable = $derived(
    mangaAvailable.filter((e) => matches(q, e.name, langName(e.lang), e.pkg)),
  );
  const shownMediaAvailable = $derived(
    mediaAvailable.filter((e) => matches(q, e.name, langName(e.lang), e.types.join(' '))),
  );

  const kindAddons = $derived(addonsFor(addons ?? [], kind === 'all' ? 'anime' : kind));
  const shownAddons = $derived(kindAddons.filter((a) => matches(q, a.name, a.host, a.description)));

  const shownPlugins = $derived(
    (plugins ?? []).filter((r) => matches(q, r.name, r.host, r.author, ...r.providers.map((p) => p.name))),
  );

  // Servers: Suwayomi on Manga (its sources are manga sources), Jellyfin / Emby / WebDAV on the video tabs.
  /** Sources of a Suwayomi server as this computer lists them (browsable like any manga source). */
  const suwayomiSources = (sv: SuwayomiServer) => mangaSrcs.filter((s) => s.serverId === sv.serverId);
  const shownSuwayomi = $derived(
    (suwayomi ?? []).filter((sv) =>
      matches(q, sv.name, sv.host, 'suwayomi', ...suwayomiSources(sv).map((s) => s.name)),
    ),
  );
  const shownMediaServers = $derived(
    (mediaServers ?? []).filter((s) => matches(q, s.name, s.host, s.kindName)),
  );
  const shownShares = $derived((shares ?? []).filter((s) => matches(q, s.name, s.host, s.kindName)));
  const serversTotal = $derived(
    isManga ? (suwayomi?.length ?? 0) : (mediaServers?.length ?? 0) + (shares?.length ?? 0),
  );
  const serversShown = $derived(
    isManga ? shownSuwayomi.length : shownMediaServers.length + shownShares.length,
  );
  let expanded = $state<Record<string, boolean>>({});
  const isExpanded = (id: string) => expanded[id] ?? !!q;

  const updates = $derived<(ExtensionInfo | MediaExtension)[]>(
    isAll
      ? [...mangaInstalled, ...mediaInstalled].filter((e) => e.hasUpdate)
      : isManga
        ? mangaInstalled.filter((e) => e.hasUpdate)
        : kindMediaAll.filter((e) => e.installed && e.hasUpdate),
  );

  // ── Tabs, totals ──────────────────────────────────────────────────────────────────────────────
  const serverCount = $derived((suwayomi?.length ?? 0) + (mediaServers?.length ?? 0) + (shares?.length ?? 0));
  const repoCount = $derived((mangaRepos?.length ?? 0) + (mediaRepos?.length ?? 0) + (plugins?.length ?? 0));
  const tabCount = (t: ManageTab) =>
    t === 'manga'
      ? mangaInstalled.length + (local ? 1 : 0)
      : t === 'all'
        ? mangaInstalled.length + (local ? 1 : 0) + mediaInstalled.length + (addons?.length ?? 0)
        : mediaInstalled.filter((e) => forKind(e, t)).length + (addons?.length ?? 0);
  const tabs = $derived<{ value: ManageTab; label: string }[]>([
    { value: 'all', label: 'All' },
    ...kindModes.map((m) => ({ value: m.id as ManageTab, label: m.label })),
  ]);
  let tabButtons: HTMLButtonElement[] = $state([]);
  function tabKey(e: KeyboardEvent) {
    const d = e.key === 'ArrowRight' ? 1 : e.key === 'ArrowLeft' ? -1 : 0;
    if (!d) return;
    e.preventDefault();
    const i = tabs.findIndex((t) => t.value === kind);
    const next = (i + d + tabs.length) % tabs.length;
    kind = tabs[next]!.value;
    tabButtons[next]?.focus();
  }
  // Local is a row, not a source anyone added: the totals leave it out, as the sidebar does.
  const sourceCount = $derived(tabCount('all') - (local ? 1 : 0));
  const summaryLine = $derived(
    [
      `${sourceCount} ${sourceCount === 1 ? 'source' : 'sources'}`,
      `${serverCount} ${serverCount === 1 ? 'server' : 'servers'}`,
      `${repoCount} ${repoCount === 1 ? 'repository' : 'repositories'}`,
    ].join(' · ') + ', for every section',
  );
  // The sidebar's Sources item follows what this page loaded.
  $effect(() => {
    if (!mangaExts || !mediaExts || !addons || !suwayomi || !mediaServers || !shares) return;
    sourceSummary.set(sourceTotals([...mangaExts, ...mediaExts], addons.length, serverCount));
  });

  /** "3 installed · 40 available" under a repo. */
  function repoStats(url: string, dom: 'manga' | 'media' = domain): string {
    const list: { repoUrl: string; installed: boolean }[] = (dom === 'manga' ? mangaExts : mediaExts) ?? [];
    const mine = list.filter((e) => sameRepo(e.repoUrl, url));
    const inst = mine.filter((e) => e.installed).length;
    return `${inst} installed · ${mine.length - inst} available`;
  }

  const titlesLine = (key: string) => {
    const n = titleCounts.get(key) ?? 0;
    return n ? `${n} ${n === 1 ? 'title' : 'titles'} in library` : '';
  };
  const srcsOf = (pkg: string) => mangaSrcs.filter((s) => s.pkg === pkg && !s.serverId);

  // ── Selection ─────────────────────────────────────────────────────────────────────────────────
  let selecting = $state(false);
  let selected = $state<Record<string, ManageItem>>({});
  const selectedList = $derived(Object.values(selected));
  const isSel = (key: string) => key in selected;

  function toggleSel(item: ManageItem) {
    if (item.key in selected) {
      const { [item.key]: _, ...rest } = selected;
      selected = rest;
    } else {
      selected = { ...selected, [item.key]: item };
    }
    selecting = true;
  }
  function clearSel() {
    selected = {};
    selecting = false;
  }
  /** Every removable row that is shown right now. */
  const shownItems = $derived(isAll ? allShownItems() : kindShownItems());
  /** All: every row on the overview. */
  function allShownItems(): ManageItem[] {
    return [
      ...shownSuwayomi.map((s) => serverItem('suwayomi', s.serverId, s.name)),
      ...shownMediaServers.map((s) => serverItem('jellyfin', s.sourceId, s.name)),
      ...shownShares.map((s) => serverItem('share', s.sourceId, s.name)),
      ...kindMangaInstalled.map(mangaSourceItem),
      ...kindMediaInstalled.map(mediaSourceItem),
      ...shownAddons.map(addonItem),
      ...shownMangaRepos.map((r) => repoItem('manga', r)),
      ...shownMediaRepos.map((r) => repoItem('media', r)),
      ...shownPlugins.map(pluginRepoItem),
    ];
  }
  function kindShownItems(): ManageItem[] {
    return [
      ...(isOpen('repos') ? shownRepos.map((r) => repoItem(domain, r)) : []),
      ...(isOpen('installed')
        ? isManga
          ? kindMangaInstalled.map(mangaSourceItem)
          : kindMediaInstalled.map(mediaSourceItem)
        : []),
      ...(!isManga && isOpen('addons') ? shownAddons.map(addonItem) : []),
      ...(!isManga && isOpen('plugins') ? shownPlugins.map(pluginRepoItem) : []),
      ...(isOpen('servers')
        ? isManga
          ? shownSuwayomi.map((s) => serverItem('suwayomi', s.serverId, s.name))
          : [
              ...shownMediaServers.map((s) => serverItem('jellyfin', s.sourceId, s.name)),
              ...shownShares.map((s) => serverItem('share', s.sourceId, s.name)),
            ]
        : []),
    ];
  }
  const allShownSelected = $derived(shownItems.length > 0 && shownItems.every((i) => i.key in selected));
  function selectAllShown() {
    if (allShownSelected) {
      const keep = { ...selected };
      for (const i of shownItems) delete keep[i.key];
      selected = keep;
    } else {
      selected = { ...selected, ...Object.fromEntries(shownItems.map((i) => [i.key, i])) };
    }
  }
  $effect(() => {
    if (!selecting) return;
    return keys.push('sources-select', [
      { combo: 'Escape', run: clearSel, label: 'Clear selection' },
      { combo: 'Mod+A', run: selectAllShown, label: 'Select all' },
    ]);
  });
  // Switching tabs keeps nothing selected from the other tab.
  $effect(() => {
    void kind;
    untrack(clearSel);
  });

  // ── Removal ───────────────────────────────────────────────────────────────────────────────────
  let removeOpen = $state(false);
  let removeItems = $state<ManageItem[]>([]);

  function askRemove(items: ManageItem[]) {
    if (!items.length) return;
    removeItems = items;
    removeOpen = true;
  }

  async function doRemove(plan: RemovalPlan) {
    const result = await runRemoval(plan, {
      removeRepo: (i) =>
        i.domain === 'manga'
          ? api.removeRepo(i.id)
          : i.domain === 'plugin'
            ? mediaApi.removePluginRepo(i.id)
            : mediaApi.removeRepo(i.id),
      removeSource: (i) =>
        i.domain === 'manga' ? api.uninstallExtension(i.id) : mediaApi.uninstallExtension(i.id),
      removeAddon: (i) => mediaApi.removeAddon(i.id),
      removeServer: (i) =>
        i.domain === 'suwayomi'
          ? suwayomiApi.remove(i.id)
          : i.domain === 'share'
            ? sharesApi.remove(i.id)
            : serversApi.remove(i.id),
    });
    clearSel();
    await loadAll();
    const n = result.removed.length;
    if (result.failed.length) {
      ui.toast({
        title: `Could not remove ${result.failed.map((f) => f.item.name).join(', ')}`,
        detail: errorText(result.failed[0]!.error),
        tone: 'danger',
      });
    }
    if (n) {
      const only =
        plan.selectedCount === 1
          ? (plan.repos[0] ?? plan.sources[0] ?? plan.addons[0] ?? plan.servers[0])
          : undefined;
      const fromRepos = plan.repos.length && plan.repoSourceCount && plan.sources.length;
      ui.toast({
        title: only && !result.failed.length ? `Removed ${only.name}` : `Removed ${n} items`,
        detail:
          [
            fromRepos
              ? `${plan.repoSourceCount === 1 ? 'Its source' : `${plan.repoSourceCount} sources`} too.`
              : '',
            plan.titles ? 'Titles from them stay in your library.' : '',
          ]
            .filter(Boolean)
            .join(' ') || undefined,
        tone: 'success',
      });
    }
  }

  // ── Installing and updating ───────────────────────────────────────────────────────────────────
  async function run(key: string, fn: () => Promise<unknown>, ok?: string) {
    busy = { ...busy, [key]: true };
    try {
      await fn();
      if (ok) ui.toast({ title: ok, tone: 'success' });
    } catch (e) {
      ui.toast({ title: 'That did not work', detail: errorText(e), tone: 'danger' });
    } finally {
      busy = { ...busy, [key]: false };
    }
  }
  const installManga = (e: ExtensionInfo, verb = e.installed ? 'Updated' : 'Installed') =>
    run(
      e.pkg,
      async () => {
        await api.installExtension(e.pkg, e.repoUrl);
        await loadManga();
      },
      `${verb} ${e.name}`,
    );
  const installMedia = (e: MediaExtension) =>
    run(
      e.sourceId,
      async () => {
        await mediaApi.installExtension(e.repoUrl, e.id);
        await loadMedia();
      },
      e.installed ? `${e.name} updated` : `${e.name} installed`,
    );
  async function updateAll() {
    for (const e of updates) {
      if ('pkg' in e) await installManga(e, 'Updated');
      else await installMedia(e);
    }
  }
  /** Add: a repository (on its kind's tab, field focused), an add-on, a plugin repository or a server. */
  function focusRepo(k: ManageKind) {
    kind = k;
    setTimeout(() => {
      reveal('repos');
      repoInput?.focus();
    }, 60);
  }
  function addMenu(ev: MouseEvent) {
    const video = kind === 'anime' || kind === 'movies';
    const items: MenuItem[] = [
      ...(kind === 'all'
        ? kindModes.map((m) => ({
            label: `${m.label} repository…`,
            icon: 'link',
            run: () => focusRepo(m.id),
          }))
        : [{ label: 'Repository…', icon: 'link', run: () => focusRepo(kind as ManageKind) }]),
      ...(isAll || video
        ? [
            { label: 'Stremio add-on…', icon: 'puzzle', run: () => (addOpen = true) },
            { label: 'Plugin repository…', icon: 'wand', run: () => (pluginOpen = true) },
          ]
        : []),
      {
        label: isManga ? 'Suwayomi server…' : 'Server or shared folder…',
        icon: 'server',
        run: () => openAddServer(),
      },
    ];
    openMenu(ev, items);
  }

  // ── Repos ─────────────────────────────────────────────────────────────────────────────────────
  let repoUrl = $state('');
  let repoError = $state<string | null>(null);
  let repoErrorKind = $state<RepoLinkKind | null>(null);
  let addingRepo = $state(false);
  let repoInput = $state<HTMLInputElement>();

  async function addRepo() {
    const link = repoUrl.trim();
    const field = isManga ? 'manga' : 'media';
    repoErrorKind = repoLinkKind(link);
    repoError = repoErrorKind ? repoLinkMessage(repoErrorKind, field) : validateRepoUrl(link, repos, isManga);
    if (repoError) return;
    addingRepo = true;
    try {
      if (isManga) {
        const r = await api.addRepo(link);
        ui.toast({
          title: `Added ${r.name}`,
          detail: `${r.extensionCount} extensions available`,
          tone: 'success',
        });
        await loadManga(true);
      } else {
        const r = await mediaApi.addRepo(link);
        ui.toast({ title: `Added ${r.name || 'the repository'}`, tone: 'success' });
        await loadMedia();
      }
      repoUrl = '';
      setOpen('available', true);
    } catch (e) {
      ({ kind: repoErrorKind, text: repoError } = explainRepoFailure(link, field, e));
    } finally {
      addingRepo = false;
    }
  }

  // ── Add-ons ───────────────────────────────────────────────────────────────────────────────────
  let addOpen = $state(false);
  async function moveAddon(a: StremioAddon, dir: -1 | 1) {
    if (!addons) return;
    const keys = addons.map((x) => x.key);
    const i = keys.indexOf(a.key);
    const j = i + dir;
    if (j < 0 || j >= keys.length) return;
    [keys[i], keys[j]] = [keys[j]!, keys[i]!];
    addons = keys.map((k) => addons!.find((x) => x.key === k)!);
    await mediaApi.reorderAddons(keys);
  }
  async function toggleAddon(a: StremioAddon, enabled: boolean) {
    addons = addons?.map((x) => (x.key === a.key ? { ...x, enabled } : x)) ?? null;
    await mediaApi.setAddonEnabled(a.key, enabled);
  }
  const serves = (a: StremioAddon) =>
    a.resources
      .map(
        (r) =>
          ({ catalog: 'Catalogs', meta: 'Show info', stream: 'Streams', subtitles: 'Subtitles' })[r] ?? r,
      )
      .join(' · ');

  // ── Plugins ───────────────────────────────────────────────────────────────────────────────────
  let pluginOpen = $state(false);
  const updatePlugins = (r: PluginRepo) =>
    run(
      `plugin:${r.url}`,
      async () => {
        await mediaApi.updatePluginRepo(r.url);
        await loadPlugins();
      },
      `${r.name} updated`,
    );
  async function togglePlugin(p: PluginProvider, enabled: boolean) {
    plugins =
      plugins?.map((r) =>
        r.url !== p.repoUrl
          ? r
          : { ...r, providers: r.providers.map((x) => (x.id === p.id ? { ...x, enabled } : x)) },
      ) ?? null;
    await mediaApi.setPluginEnabled(p.repoUrl, p.id, enabled);
  }
  const pluginNote = (p: PluginProvider) =>
    p.offByRepository
      ? 'Turned off by the repository'
      : p.unsupported
        ? 'Not available on desktop'
        : !p.ready
          ? (p.error ?? 'Not downloaded')
          : [
              p.types.map((t) => (t === 'tv' ? 'TV' : 'Movies')).join(' & '),
              p.languages.map((l) => langName(l) || l).join(', '),
              p.version ? `v${p.version}` : null,
            ]
              .filter(Boolean)
              .join(' · ');
  async function saveTmdb(key: string | null) {
    await trackingApi.setTmdbKey(key);
    tmdbKey = '';
    await loadTmdb();
  }

  // ── Servers ───────────────────────────────────────────────────────────────────────────────────
  let serverOpen = $state(false);
  let serverKind = $state<'jellyfin' | 'suwayomi'>('jellyfin');
  let serverPrefill = $state<MediaServer | MediaShare | SuwayomiServer | null>(null);
  function openAddServer(prefill: MediaServer | MediaShare | SuwayomiServer | null = null) {
    serverKind = kind === 'manga' ? 'suwayomi' : 'jellyfin';
    serverPrefill = prefill;
    serverOpen = true;
  }
  const refreshSuwayomi = (sv: SuwayomiServer) =>
    run(
      `suwayomi:${sv.serverId}`,
      async () => {
        await suwayomiApi.refreshSources(sv.serverId);
        await Promise.all([loadServers(), loadManga()]);
      },
      `${sv.name}: sources read again`,
    );
  const health = (sourceId: string) => serverHealth.get(sourceId);

  // ── Media source settings ─────────────────────────────────────────────────────────────────────
  let settingsFor = $state<MediaExtension | null>(null);
  let settingsOpen = $state(false);

  // ── Menus ─────────────────────────────────────────────────────────────────────────────────────
  const copy = (text: string) => void navigator.clipboard?.writeText(text);
  function itemMenu(item: ManageItem, extra: MenuItem[] = []): MenuItem[] {
    return [
      ...extra,
      ...(extra.length ? [{ separator: true } as const] : []),
      {
        label: isSel(item.key) ? 'Deselect' : 'Select',
        icon: 'square-check',
        run: () => toggleSel(item),
      },
      { label: 'Remove…', icon: 'trash', danger: true, run: () => askRemove([item]) },
    ];
  }
  function browseItems(list: SourceInfo[]): MenuItem[] {
    return list.flatMap((s) => [
      {
        label: `Browse ${s.name}${list.length > 1 ? ` (${langName(s.lang)})` : ''}`,
        icon: 'discover',
        run: () => void goto(`/sources/${s.id}`),
      },
      ...(s.supportsLatest
        ? [{ label: 'Latest', icon: 'clock', run: () => void goto(`/sources/${s.id}?list=latest`) }]
        : []),
    ]);
  }
  /** A row click: in selection mode it selects, otherwise it does the row's main thing. */
  function rowClick(e: MouseEvent, item: ManageItem, main?: () => void) {
    if ((e.target as HTMLElement).closest('button, a, input, select')) return;
    if (selecting || e.metaKey || e.ctrlKey) toggleSel(item);
    else main?.();
  }
</script>

{#snippet check(item: ManageItem)}
  {#if selecting}
    <button
      type="button"
      class="check"
      class:on={isSel(item.key)}
      role="checkbox"
      aria-checked={isSel(item.key)}
      aria-label="Select {item.name}"
      onclick={() => toggleSel(item)}
    >
      {#if isSel(item.key)}<Icon name="check" size={12} stroke={3} />{/if}
    </button>
  {/if}
{/snippet}

{#snippet removeButton(item: ManageItem)}
  {#if !selecting}
    <IconButton icon="trash" label="Remove {item.name}" onclick={() => askRemove([item])} />
  {/if}
{/snippet}

{#snippet dots(kinds: ManageKind[])}
  {#if isAll}
    <span class="dots" aria-label={kinds.map((k) => modes.find((m) => m.id === k)?.label).join(', ')}>
      {#each kinds as k (k)}<span class="sdot" style:background="var(--mode-{k})"></span>{/each}
    </span>
  {/if}
{/snippet}

{#snippet repoRow(r: Repo | MediaRepo, dom: 'manga' | 'media' = domain)}
  {@const item = repoItem(dom, r)}
  <!-- svelte-ignore a11y_no_static_element_interactions, a11y_click_events_have_key_events -->
  <div
    class="row"
    class:sel={isSel(item.key)}
    use:contextMenu={() => itemMenu(item, [{ label: 'Copy address', icon: 'copy', run: () => copy(r.url) }])}
    onclick={(e) => rowClick(e, item)}
  >
    {@render check(item)}
    <span class="repo-ic"><Icon name="globe" size={18} /></span>
    <span class="main">
      <span class="name">
        {r.name || r.url}
        {@render dots(sectionsOf(dom))}
        {#if 'kind' in r && r.kind === 'zangetsu'}<span class="tag warn">Unverified</span>{/if}
      </span>
      <span class="sub" title={r.url}>{r.url.replace(/^https?:\/\//, '')}</span>
    </span>
    <span class="meta">{repoStats(r.url, dom)}</span>
    {@render removeButton(item)}
  </div>
{/snippet}

{#snippet orphanTag(repoUrl: string, dom: 'manga' | 'media')}
  {#if isOrphan(repoUrl, reposOf(dom))}
    <span class="tag" use:tooltip={{ text: 'Its repository was removed: it no longer gets updates.' }}>
      Repo removed
    </span>
  {/if}
{/snippet}

{#snippet mangaRow(e: ExtensionInfo)}
  {@const item = mangaSourceItem(e)}
  {@const srcs = srcsOf(e.pkg)}
  {@const titles = titlesLine(item.key)}
  <!-- svelte-ignore a11y_no_static_element_interactions, a11y_click_events_have_key_events -->
  <div
    class="row"
    class:link={!selecting && srcs.length > 0}
    class:sel={isSel(item.key)}
    use:contextMenu={() =>
      itemMenu(item, [
        ...browseItems(srcs),
        { label: 'Copy package name', icon: 'copy', run: () => copy(e.pkg) },
      ])}
    onclick={(ev) => rowClick(ev, item, srcs[0] ? () => void goto(`/sources/${srcs[0]!.id}`) : undefined)}
  >
    {@render check(item)}
    <SourceIcon src={e.iconUrl} name={e.name} />
    <span class="main">
      <span class="name">
        {e.name}
        {#if e.nsfw}<span class="tag nsfw">18+</span>{/if}
        {#if e.broken}
          <span class="tag warn" use:tooltip={{ text: e.broken }}>
            <Icon name="alert" size={11} stroke={2.4} /> Unverified
          </span>
        {/if}
        {@render orphanTag(e.repoUrl, 'manga')}
        {#if e.hasUpdate}<span class="tag upd">Update</span>{/if}
        {@render dots(['manga'])}
      </span>
      <span class="sub">
        {[
          langName(e.lang),
          e.hasUpdate ? `v${e.versionName} available` : `v${e.versionName}`,
          e.sources.length > 1 ? `${e.sources.length} sources` : '',
          titles,
        ]
          .filter(Boolean)
          .join(' · ')}
      </span>
    </span>
    {#if !selecting}
      {#if e.broken}
        <Button
          size="sm"
          variant="secondary"
          loading={busy[e.pkg]}
          onclick={() => installManga(e, 'Installed')}
        >
          Reinstall
        </Button>
      {:else if e.hasUpdate}
        <Button size="sm" variant="primary" loading={busy[e.pkg]} onclick={() => installManga(e, 'Updated')}>
          Update
        </Button>
      {/if}
      {#if srcs.length > 1}
        <Button
          size="sm"
          variant="ghost"
          trailingIcon="chevron-down"
          onclick={(ev) => openMenu(ev, browseItems(srcs))}
        >
          Browse
        </Button>
      {/if}
    {/if}
    {@render removeButton(item)}
    {#if !selecting && srcs.length === 1}<Icon name="forward" size={16} class="chev" />{/if}
  </div>
{/snippet}

{#snippet mediaRow(e: MediaExtension)}
  {@const item = mediaSourceItem(e)}
  {@const titles = titlesLine(item.key)}
  <!-- svelte-ignore a11y_no_static_element_interactions, a11y_click_events_have_key_events -->
  <div
    class="row"
    class:sel={isSel(item.key)}
    use:contextMenu={() =>
      itemMenu(
        item,
        e.hasSettings
          ? [
              {
                label: 'Settings…',
                icon: 'settings',
                run: () => ((settingsFor = e), (settingsOpen = true)),
              },
            ]
          : [],
      )}
    onclick={(ev) => rowClick(ev, item)}
  >
    {@render check(item)}
    <SourceIcon src={e.iconUrl} name={e.name} />
    <span class="main">
      <span class="name">
        {e.name}
        {#if !e.verified}<span class="tag warn">Unverified</span>{/if}
        {#if e.nsfw}<span class="tag nsfw">18+</span>{/if}
        {#if e.broken}<span class="tag bad">Broken</span>{/if}
        {@render orphanTag(e.repoUrl, 'media')}
        {#if e.hasUpdate}<span class="tag upd">Update</span>{/if}
        {@render dots(sectionsOf('media', e.types))}
      </span>
      <span class="sub">
        {e.broken ??
          [langName(e.lang), e.types.join(', '), e.versionName ? `v${e.versionName}` : '', titles]
            .filter(Boolean)
            .join(' · ')}
      </span>
    </span>
    {#if !selecting}
      {#if e.hasSettings}
        <IconButton
          icon="settings"
          label="Settings"
          onclick={() => ((settingsFor = e), (settingsOpen = true))}
        />
      {/if}
      {#if e.hasUpdate}
        <Button size="sm" variant="mode" loading={busy[e.sourceId]} onclick={() => void installMedia(e)}>
          Update
        </Button>
      {/if}
    {/if}
    {@render removeButton(item)}
  </div>
{/snippet}

{#snippet addonRow(a: StremioAddon, i: number)}
  {@const item = addonItem(a)}
  <!-- svelte-ignore a11y_no_static_element_interactions, a11y_click_events_have_key_events -->
  <div
    class="row"
    class:sel={isSel(item.key)}
    class:off={!a.enabled}
    use:contextMenu={() => itemMenu(item)}
    onclick={(ev) => rowClick(ev, item)}
  >
    {@render check(item)}
    {#if !selecting && !q}
      <span class="order">
        <button type="button" aria-label="Move up" disabled={i === 0} onclick={() => void moveAddon(a, -1)}>
          <Icon name="arrow-up" size={13} />
        </button>
        <button
          type="button"
          aria-label="Move down"
          disabled={i === kindAddons.length - 1}
          onclick={() => void moveAddon(a, 1)}
        >
          <Icon name="arrow-down" size={13} />
        </button>
      </span>
    {/if}
    <SourceIcon src={a.logo} name={a.name} />
    <span class="main">
      <span class="name">
        {a.name}
        {#if a.builtIn}<span class="tag">Built in</span>{/if}
        {@render dots(['anime', 'movies'])}
        {#if a.returnsTorrents}<span
            class="tag"
            use:tooltip={{
              text: 'This add-on returns torrent streams: listed only with torrent streaming on (Settings › Anime, Movies & TV)',
            }}
          >
            Torrents
          </span>{/if}
      </span>
      <span class="sub" class:warnText={a.needsSetup}>
        {a.needsSetup ? 'Needs setting up again' : `${serves(a)} · ${a.host}`}
      </span>
    </span>
    {@render removeButton(item)}
    {#if !selecting}
      <Toggle
        label="Enabled"
        checked={a.enabled}
        disabled={a.needsSetup}
        onchange={(v) => void toggleAddon(a, v)}
      />
    {/if}
  </div>
{/snippet}

{#snippet pluginRepoRow(r: PluginRepo)}
  {@const item = pluginRepoItem(r)}
  {@const open = isExpanded(item.key)}
  <!-- svelte-ignore a11y_no_static_element_interactions, a11y_click_events_have_key_events -->
  <div
    class="row link"
    class:sel={isSel(item.key)}
    use:contextMenu={() =>
      itemMenu(item, [
        { label: 'Update', icon: 'refresh', run: () => void updatePlugins(r) },
        { label: 'Copy address', icon: 'copy', run: () => copy(r.url) },
      ])}
    onclick={(e) => rowClick(e, item, () => (expanded = { ...expanded, [item.key]: !open }))}
  >
    {@render check(item)}
    <span class="repo-ic"><Icon name="wand" size={18} /></span>
    <span class="main">
      <span class="name">{r.name} {@render dots(sectionsOf('plugin'))}</span>
      <span class="sub">
        {[
          r.format === 'skystream' ? 'SkyStream' : 'Nuvio',
          r.host,
          r.version ? `v${r.version}` : null,
          r.author,
          `${r.providers.length} ${r.providers.length === 1 ? 'provider' : 'providers'}`,
        ]
          .filter(Boolean)
          .join(' · ')}
      </span>
    </span>
    {#if !selecting}
      <IconButton
        icon="refresh"
        label="Update {r.name}"
        class={busy[`plugin:${r.url}`] ? 'spinning' : ''}
        onclick={() => void updatePlugins(r)}
      />
    {/if}
    {@render removeButton(item)}
    <IconButton
      icon="chevron-down"
      label={open ? 'Hide providers' : 'Show providers'}
      class={open ? '' : 'rot'}
      onclick={() => (expanded = { ...expanded, [item.key]: !open })}
    />
  </div>
  {#if open}
    {#each r.providers.filter((p) => matches(q, p.name) || matches(q, r.name)) as p (p.id)}
      <div class="row nested">
        <SourceIcon src={p.logo} name={p.name} size={28} />
        <span class="main">
          <span class="name">
            {p.name}
            {#if p.error && p.ready}<span class="tag warn" use:tooltip={{ text: p.error }}>
                Update failed
              </span>{/if}
            {#if p.hasSettings}<span
                class="tag"
                use:tooltip={{
                  text: "This provider has settings Yorin can't show yet; it runs with its defaults",
                }}
              >
                Default settings
              </span>{/if}
          </span>
          <span
            class="sub"
            class:warnText={p.offByRepository || p.unsupported || !p.ready}
            title={p.description ?? undefined}
          >
            {pluginNote(p)}
          </span>
        </span>
        <Toggle
          label="Enabled"
          checked={p.enabled}
          disabled={p.offByRepository || p.unsupported || !p.ready}
          onchange={(v) => void togglePlugin(p, v)}
        />
      </div>
    {/each}
  {/if}
{/snippet}

{#snippet suwayomiRow(sv: SuwayomiServer)}
  {@const item = serverItem('suwayomi', sv.serverId, sv.name)}
  {@const srcs = suwayomiSources(sv)}
  {@const open = isExpanded(item.key)}
  {@const titles = titlesLine(item.key)}
  <!-- svelte-ignore a11y_no_static_element_interactions, a11y_click_events_have_key_events -->
  <div
    class="row link"
    class:sel={isSel(item.key)}
    use:contextMenu={() =>
      itemMenu(item, [
        { label: 'Open server page', icon: 'forward', run: () => void goto(suwayomiHref(sv)) },
        { label: 'Read its sources again', icon: 'refresh', run: () => void refreshSuwayomi(sv) },
        ...(!sv.signedIn ? [{ label: 'Add again…', icon: 'user', run: () => openAddServer(sv) }] : []),
      ])}
    onclick={(e) => rowClick(e, item, () => (expanded = { ...expanded, [item.key]: !open }))}
  >
    {@render check(item)}
    <IconSquare icon="server" color="orange" size={36} />
    <span class="main">
      <span class="name">{sv.name} <span class="tag">Suwayomi</span></span>
      <span class="sub" class:warnText={!sv.signedIn}>
        {[suwayomiLine(sv), sv.signedIn ? titles : ''].filter(Boolean).join(' · ')}
      </span>
    </span>
    {#if !selecting}
      {#if !sv.signedIn}
        <Button size="sm" variant="mode" onclick={() => openAddServer(sv)}>Add again</Button>
      {:else}
        <Button size="sm" variant="ghost" onclick={() => void goto(suwayomiHref(sv))}>Extensions</Button>
        <IconButton
          icon="refresh"
          label="Read its sources again"
          class={busy[`suwayomi:${sv.serverId}`] ? 'spinning' : ''}
          onclick={() => void refreshSuwayomi(sv)}
        />
      {/if}
    {/if}
    {@render removeButton(item)}
    <IconButton
      icon="chevron-down"
      label={open ? 'Hide its sources' : 'Show its sources'}
      class={open ? '' : 'rot'}
      onclick={() => (expanded = { ...expanded, [item.key]: !open })}
    />
  </div>
  {#if open}
    {#each srcs.filter((s) => matches(q, s.name) || matches(q, sv.name, sv.host, 'suwayomi')) as s (s.id)}
      <a class="row link nested" href="/sources/{s.id}">
        <SourceIcon src={s.iconUrl} name={s.name} size={28} />
        <span class="main">
          <span class="name">
            {s.name}
            {#if s.nsfw}<span class="tag nsfw">18+</span>{/if}
          </span>
          <span class="sub">{langName(s.lang)} · on your Suwayomi server</span>
        </span>
        {#if s.supportsLatest}
          <Button
            size="sm"
            variant="ghost"
            onclick={(e) => {
              e.preventDefault();
              void goto(`/sources/${s.id}?list=latest`);
            }}
          >
            Latest
          </Button>
        {/if}
        <Icon name="forward" size={16} class="chev" />
      </a>
    {:else}
      <div class="row nested">
        <span class="sub">
          No sources yet. Install extensions on the server with Extensions, then read its sources again.
        </span>
      </div>
    {/each}
  {/if}
{/snippet}

{#snippet mediaServerRow(s: MediaServer | MediaShare, share: boolean)}
  {@const item = serverItem(share ? 'share' : 'jellyfin', s.sourceId, s.name)}
  {@const href = share ? shareHref(s) : serverHref(s)}
  {@const h = health(s.sourceId)}
  {@const titles = titlesLine(item.key)}
  <!-- svelte-ignore a11y_no_static_element_interactions, a11y_click_events_have_key_events -->
  <div
    class="row"
    class:link={!selecting && s.signedIn}
    class:sel={isSel(item.key)}
    use:contextMenu={() =>
      itemMenu(item, [
        s.signedIn
          ? { label: 'Browse', icon: 'forward', run: () => void goto(href) }
          : { label: share ? 'Add again…' : 'Sign in…', icon: 'user', run: () => openAddServer(s) },
      ])}
    onclick={(e) => rowClick(e, item, s.signedIn ? () => void goto(href) : undefined)}
  >
    {@render check(item)}
    <IconSquare
      icon={share ? 'folder-tree' : 'server'}
      color={share ? 'blue' : s.kind === 'emby' ? 'green' : 'purple'}
      size={36}
    />
    <span class="main">
      <span class="name">
        {s.name} <span class="tag">{s.kindName}</span>
        {#if s.signedIn && h && !h.reachable}<span class="tag warn">Can't reach</span>{/if}
      </span>
      <span class="sub" class:warnText={!s.signedIn}>
        {[share ? shareLine(s as MediaShare) : serverLine(s as MediaServer), s.signedIn ? titles : '']
          .filter(Boolean)
          .join(' · ')}
      </span>
    </span>
    {#if !selecting && !s.signedIn}
      <Button size="sm" variant="mode" onclick={() => openAddServer(s)}>
        {share ? 'Add again' : 'Sign in'}
      </Button>
    {/if}
    {@render removeButton(item)}
    {#if !selecting && s.signedIn}<Icon name="forward" size={16} class="chev" />{/if}
  </div>
{/snippet}

{#snippet skeleton()}
  <div class="list">
    {#each [0, 1, 2] as i (i)}<div class="row"><Skeleton width="50%" /></div>{/each}
  </div>
{/snippet}

{#snippet nothing(text: string)}
  <div class="list"><div class="row"><span class="sub">{text}</span></div></div>
{/snippet}

{#snippet serverCard(
  item: ManageItem,
  icon: string,
  color: string,
  kindName: string,
  status: string,
  tone: string,
  href: string | null,
  menu: MenuItem[],
  signIn: (() => void) | null,
)}
  <!-- svelte-ignore a11y_no_static_element_interactions, a11y_click_events_have_key_events -->
  <div
    class="card srv"
    class:sel={isSel(item.key)}
    class:link={!selecting && !!href}
    use:contextMenu={() => itemMenu(item, menu)}
    onclick={(e) => rowClick(e, item, href ? () => void goto(href) : undefined)}
  >
    <span class="srv-top">
      {@render check(item)}
      <IconSquare {icon} {color} size={36} />
      <span class="main">
        {#if href && !selecting}
          <a class="name srv-name" {href}>{item.name}</a>
        {:else}
          <span class="name">{item.name}</span>
        {/if}
        <span class="sub">{kindName}</span>
      </span>
      {@render removeButton(item)}
    </span>
    <span class="srv-foot">
      <span class="status {tone}"><span class="sdot"></span>{status}</span>
      {@render dots(sectionsOf(item.domain))}
      {#if signIn && !selecting}
        <Button size="sm" variant="mode" onclick={signIn}>Sign in</Button>
      {/if}
    </span>
  </div>
{/snippet}

<Page title="Sources" subtitle={loaded ? summaryLine : 'Loading…'}>
  {#snippet actions()}
    {#if selecting}
      <Button variant="ghost" onclick={selectAllShown}>
        {allShownSelected ? 'Select none' : 'Select all'}
      </Button>
      <Button variant="secondary" onclick={clearSel}>Done</Button>
    {:else}
      <IconButton
        icon="refresh"
        label="Check repos for updates"
        class={refreshing ? 'spinning' : ''}
        disabled={refreshing}
        onclick={async () => {
          refreshing = true;
          await loadAll(true);
          refreshing = false;
        }}
      />
      <Button variant="secondary" icon="square-check" onclick={() => (selecting = true)}>Select</Button>
      <Button variant="mode" icon="plus" trailingIcon="chevron-down" onclick={addMenu}>Add</Button>
    {/if}
  {/snippet}

  <div class="toolbar">
    <div class="tabs" role="tablist" aria-label="Section" tabindex="-1" onkeydown={tabKey}>
      {#each tabs as t, i (t.value)}
        <button
          bind:this={tabButtons[i]}
          type="button"
          role="tab"
          class="tab"
          class:on={kind === t.value}
          aria-selected={kind === t.value}
          tabindex={kind === t.value ? 0 : -1}
          style:--tab-c={t.value === 'all' ? 'var(--color-text)' : `var(--mode-${t.value})`}
          onclick={() => (kind = t.value)}
        >
          {#if t.value !== 'all'}<span class="sdot"></span>{/if}
          {t.label}
          {#if loaded}<span class="tn tabular">{tabCount(t.value)}</span>{/if}
        </button>
      {/each}
    </div>
    <div class="search">
      <SearchField bind:value={query} placeholder="Filter by name, language, repo" />
    </div>
  </div>

  {#if updates.length && !selecting && !loadError}
    <div class="banner" role="status">
      <span class="b-ic"><Icon name="download" size={18} stroke={2.2} /></span>
      <span class="b-text">
        {updates.length === 1
          ? `${updates[0]!.name} has an update`
          : `${updates.length} sources have updates`}
      </span>
      <Button variant="secondary" onclick={updateAll}>
        {updates.length === 1 ? 'Update' : 'Update all'}
      </Button>
    </div>
  {/if}

  {#if loadError}
    <EmptyState icon="alert" title="Couldn't load the sources" message={loadError}>
      {#snippet actions()}<Button variant="primary" onclick={() => loadAll(true)}>Try again</Button>{/snippet}
    </EmptyState>
  {:else if isAll}
    <div class="overview">
      <section class="block" id="ms-servers">
        <h2 class="sh">Servers <span class="sn tabular">{serverCount}</span></h2>
        {#if !suwayomi || !mediaServers || !shares}
          {@render skeleton()}
        {:else}
          <div class="cards">
            {#each shownSuwayomi as sv (sv.serverId)}
              {@render serverCard(
                serverItem('suwayomi', sv.serverId, sv.name),
                'server',
                'orange',
                `Suwayomi · ${suwayomiSources(sv).length} sources`,
                sv.signedIn ? 'Connected' : 'Signed out',
                sv.signedIn ? 'ok' : 'warn',
                suwayomiHref(sv),
                [
                  { label: 'Read its sources again', icon: 'refresh', run: () => void refreshSuwayomi(sv) },
                  ...(!sv.signedIn
                    ? [{ label: 'Add again…', icon: 'user', run: () => openAddServer(sv) }]
                    : []),
                ],
                sv.signedIn ? null : () => openAddServer(sv),
              )}
            {/each}
            {#each [...shownMediaServers, ...shownShares] as s (s.sourceId)}
              {@const share = shownShares.includes(s as MediaShare)}
              {@const h = health(s.sourceId)}
              {@render serverCard(
                serverItem(share ? 'share' : 'jellyfin', s.sourceId, s.name),
                share ? 'folder-tree' : 'server',
                share ? 'blue' : s.kind === 'emby' ? 'green' : 'purple',
                [s.kindName, s.host].filter(Boolean).join(' · '),
                !s.signedIn ? 'Signed out' : h && !h.reachable ? "Can't reach" : h ? 'Online' : 'Signed in',
                !s.signedIn ? 'warn' : h && !h.reachable ? 'bad' : 'ok',
                s.signedIn ? (share ? shareHref(s) : serverHref(s)) : null,
                [],
                s.signedIn ? null : () => openAddServer(s),
              )}
            {/each}
            {#if !selecting && !q}
              <button type="button" class="card add" onclick={() => openAddServer()}>
                <Icon name="plus" size={16} stroke={2.4} /> Add server
              </button>
            {/if}
          </div>
        {/if}
      </section>

      <div class="cols">
        <section class="block" id="ms-installed">
          <h2 class="sh">Installed <span class="sn tabular">{tabCount('all')}</span></h2>
          {#if !loaded}
            {@render skeleton()}
          {:else if showLocal || kindMangaInstalled.length || kindMediaInstalled.length || shownAddons.length}
            <div class="list">
              {#if showLocal && local}
                <a class="row link" href="/sources/{local.id}">
                  {#if selecting}<span class="check placeholder"></span>{/if}
                  <SourceIcon src={null} name="Local" local />
                  <span class="main">
                    <span class="name">Local {@render dots(['manga'])}</span>
                    <span class="sub">Comics on this computer: .cbz, .zip and folders</span>
                  </span>
                  <Icon name="forward" size={16} class="chev" />
                </a>
              {/if}
              {#each kindMangaInstalled as e (e.pkg)}{@render mangaRow(e)}{/each}
              {#each kindMediaInstalled as e (e.sourceId)}{@render mediaRow(e)}{/each}
              {#each shownAddons as a, i (a.key)}{@render addonRow(a, i)}{/each}
            </div>
          {:else}
            {@render nothing(
              q
                ? `Nothing installed matches “${q}”.`
                : 'Nothing installed yet. Get more sources from a section.',
            )}
          {/if}
        </section>

        <section class="block" id="ms-repos">
          <h2 class="sh">Repositories <span class="sn tabular">{repoCount}</span></h2>
          {#if !loaded}
            {@render skeleton()}
          {:else if shownMangaRepos.length || shownMediaRepos.length || shownPlugins.length}
            <div class="list">
              {#each shownMangaRepos as r (r.url)}{@render repoRow(r, 'manga')}{/each}
              {#each shownMediaRepos as r (r.url)}{@render repoRow(r, 'media')}{/each}
              {#each shownPlugins as r (r.url)}{@render pluginRepoRow(r)}{/each}
            </div>
          {:else}
            {@render nothing(q ? `No repository matches “${q}”.` : 'No repositories yet.')}
          {/if}
          <div class="more">
            <strong>Get more sources</strong>
            <span>Add a repository, or install what your repositories offer, from each section's tab.</span>
            <span class="more-links">
              {#each kindModes as m (m.id)}
                <button
                  type="button"
                  class="pill"
                  style:--tab-c="var(--mode-{m.id})"
                  onclick={() => {
                    kind = m.id;
                    setTimeout(() => reveal('available'), 60);
                  }}
                >
                  <span class="sdot"></span>{m.label}
                </button>
              {/each}
            </span>
            <div class="find"><FindRepositories /></div>
          </div>
        </section>
      </div>
    </div>
  {:else}
    <div class="groups">
      <!-- Repositories -->
      <div id="ms-repos">
        <ManageSection
          title="Repositories"
          count={shownRepos.length}
          total={repos.length}
          bind:open={() => isOpen('repos'), (v) => setOpen('repos', v)}
        >
          {#if !selecting}
            <form
              class="add"
              onsubmit={(e) => {
                e.preventDefault();
                void addRepo();
              }}
            >
              <div class="field" class:bad={repoError}>
                <Icon name="link" size={16} />
                <input
                  bind:this={repoInput}
                  bind:value={repoUrl}
                  type="url"
                  placeholder={isManga ? 'https://…/index.json' : 'https://…/media.json'}
                  aria-label="Repository address"
                  aria-invalid={!!repoError}
                  oninput={() => ((repoError = null), (repoErrorKind = null))}
                />
              </div>
              <Button variant="primary" type="submit" loading={addingRepo} disabled={!repoUrl.trim()}>
                Add repo
              </Button>
            </form>
            {#if repoError}
              <p class="err" role="alert">
                {repoError}
                {#if repoErrorKind === 'mihon'}
                  <button type="button" class="guide" onclick={() => openAddServer()}>
                    Connect a Suwayomi server
                  </button>
                  ·
                  <button type="button" class="guide" onclick={() => void openLink(SUWAYOMI_GUIDE)}>
                    How to set it up
                  </button>
                {:else if repoErrorKind === 'aniyomi' && !isManga}
                  <button type="button" class="guide" onclick={() => reveal('addons')}>Open Add-ons</button>
                {/if}
              </p>
            {/if}
            {#if isManga}
              <details class="what">
                <summary>What can I add here?</summary>
                <ul>
                  <li><span class="ok">✓</span> Yorin extension repositories (index.json)</li>
                  <li><span class="ok">✓</span> Aidoku source lists (index.min.json)</li>
                  <li>
                    <span class="via">→</span> Mihon and Tachiyomi extension repositories run through a
                    Suwayomi server.
                    <button type="button" class="guide" onclick={() => openAddServer()}>
                      Connect a Suwayomi server
                    </button>
                    ·
                    <button type="button" class="guide" onclick={() => void openLink(SUWAYOMI_GUIDE)}>
                      Guide
                    </button>
                  </li>
                  <li>
                    <span class="no">✗</span> Aniyomi anime repositories work only in Yorin for Android.
                  </li>
                  <li>
                    <span class="via">→</span> Stremio add-ons and Nuvio or SkyStream plugins go under Add-ons and
                    Plugins on the Anime and Movies &amp; TV tabs.
                  </li>
                </ul>
              </details>
            {/if}
          {/if}
          {#if !loaded}
            {@render skeleton()}
          {:else if shownRepos.length}
            <div class="list">
              {#each shownRepos as r (r.url)}{@render repoRow(r)}{/each}
            </div>
          {:else if q}
            {@render nothing(`No repository matches “${q}”.`)}
          {:else}
            <EmptyState
              icon="globe"
              title="No repositories yet"
              message="Sources come from repositories. Paste a repository’s address above to add one."
            >
              {#snippet actions()}<FindRepositories />{/snippet}
            </EmptyState>
          {/if}
          {#if repos.length && !q}
            <p class="foot">
              {isManga
                ? 'Yorin only installs extensions you choose, checks each script against the repo before it runs, and runs Aidoku sources in a sandbox.'
                : 'Third-party repositories are not checked by Yorin. Sources from Zangetsu repositories are marked Unverified. Repositories are shared by Anime and Movies & TV.'}
            </p>
            <div class="find"><FindRepositories /></div>
          {/if}
        </ManageSection>
      </div>

      <!-- Installed sources -->
      <div id="ms-installed">
        <ManageSection
          title="Installed sources"
          count={installedShown}
          total={installedTotal}
          bind:open={() => isOpen('installed'), (v) => setOpen('installed', v)}
        >
          {#if !loaded}
            {@render skeleton()}
          {:else if installedShown}
            <div class="list">
              {#if showLocal && local}
                <a class="row link" href="/sources/{local.id}">
                  {#if selecting}<span class="check placeholder"></span>{/if}
                  <SourceIcon src={null} name="Local" local />
                  <span class="main">
                    <span class="name">Local</span>
                    <span class="sub">Comics on this computer: .cbz, .zip and folders</span>
                  </span>
                  <Icon name="forward" size={16} class="chev" />
                </a>
              {/if}
              {#if isManga}
                {#each kindMangaInstalled as e (e.pkg)}{@render mangaRow(e)}{/each}
              {:else}
                {#each kindMediaInstalled as e (e.sourceId)}{@render mediaRow(e)}{/each}
              {/if}
            </div>
          {:else if q}
            {@render nothing(`No installed source matches “${q}”.`)}
          {:else}
            {@render nothing(
              availableTotal
                ? 'Nothing installed yet. Pick sources under Available.'
                : 'Nothing installed yet. Add a repository, then install the sources you want.',
            )}
          {/if}
        </ManageSection>
      </div>

      {#if !isManga}
        <!-- Stremio add-ons -->
        <div id="ms-addons">
          <ManageSection
            title="Stremio add-ons"
            count={shownAddons.length}
            total={kindAddons.length}
            bind:open={() => isOpen('addons'), (v) => setOpen('addons', v)}
          >
            {#snippet actions()}
              {#if !selecting}
                <Button size="sm" variant="ghost" icon="plus" onclick={() => (addOpen = true)}>
                  Add add-on
                </Button>
              {/if}
            {/snippet}
            {#if !addons}
              {@render skeleton()}
            {:else if shownAddons.length}
              <div class="list">
                {#each shownAddons as a, i (a.key)}{@render addonRow(a, i)}{/each}
              </div>
            {:else}
              {@render nothing(
                q
                  ? `No add-on matches “${q}”.`
                  : 'No add-ons yet. Paste an add-on’s link (it ends in manifest.json) with Add add-on.',
              )}
            {/if}
            <p class="foot">
              Streams are listed in this order, web and debrid streams before torrents. Torrent results stay
              hidden unless torrent streaming is on.
            </p>
            <div class="list">
              <a class="row link" href="/settings/player#torrents">
                <IconSquare icon="rocket" color="indigo" size={36} />
                <span class="main">
                  <span class="name">Streaming setup</span>
                  <span class="sub">
                    Torrents {downloads.prefs.torrent.enabled ? 'on' : 'off'} · TorBox {torboxOn
                      ? 'connected'
                      : 'not connected'}
                  </span>
                </span>
                <Icon name="forward" size={16} class="chev" />
              </a>
            </div>
          </ManageSection>
        </div>

        <!-- Nuvio / SkyStream plugins -->
        <div id="ms-plugins">
          <ManageSection
            title="Plugins (Nuvio & SkyStream)"
            count={shownPlugins.length}
            total={plugins?.length ?? 0}
            bind:open={() => isOpen('plugins'), (v) => setOpen('plugins', v)}
          >
            {#snippet actions()}
              {#if !selecting}
                <Button size="sm" variant="ghost" icon="plus" onclick={() => (pluginOpen = true)}>
                  Add repository
                </Button>
              {/if}
            {/snippet}
            {#if !plugins}
              {@render skeleton()}
            {:else if shownPlugins.length}
              <div class="list">
                {#each shownPlugins as r (r.url)}{@render pluginRepoRow(r)}{/each}
              </div>
            {:else}
              {@render nothing(
                q
                  ? `No plugin matches “${q}”.`
                  : 'Plugins find extra streams for movies, shows and anime. Add a Nuvio or SkyStream repository link, a bundle of repositories, or a GitHub repository page.',
              )}
            {/if}
            <div class="list">
              <div class="row">
                <span class="main">
                  <span class="name">TMDB API key</span>
                  <span class="sub">{tmdbSet ? 'Saved in the keychain' : 'Not set'}</span>
                </span>
                {#if tmdbSet}
                  <Button size="sm" variant="ghost" onclick={() => void saveTmdb(null)}>Remove</Button>
                {:else}
                  <input class="key" placeholder="Paste key" aria-label="TMDB API key" bind:value={tmdbKey} />
                  <Button size="sm" disabled={!tmdbKey.trim()} onclick={() => void saveTmdb(tmdbKey.trim())}>
                    Save
                  </Button>
                {/if}
              </div>
            </div>
            <p class="foot">
              Providers find streams for movies and episodes by their TMDB id. Cinemeta titles have one; for
              the others Yorin looks it up with your own TMDB API key (v3, free at themoviedb.org), which is
              also handed to the providers as TMDB_API_KEY, as the Nuvio app does. It is the same key as
              Settings › Tracking › Discover. SkyStream plugins search their site for the title by name and
              year instead, so they don't need the key.
            </p>
            <p class="foot">
              Plugins are third-party code from the repository's author, not from Yorin. They run in a sandbox
              (no files, a time and memory limit, network only through Yorin's guarded client) and their
              streams are listed like add-on streams, web and debrid before torrents. Torrent results follow
              the torrent streaming setting.
            </p>
          </ManageSection>
        </div>
      {/if}

      <!-- Servers -->
      <div id="ms-servers">
        <ManageSection
          title={isManga ? 'Suwayomi servers' : 'Your servers & folders'}
          count={serversShown}
          total={serversTotal}
          bind:open={() => isOpen('servers'), (v) => setOpen('servers', v)}
        >
          {#snippet actions()}
            {#if !selecting}
              <Button size="sm" variant="ghost" icon="plus" onclick={() => openAddServer()}>
                Add server
              </Button>
            {/if}
          {/snippet}
          {#if isManga}
            {#if !suwayomi}
              {@render skeleton()}
            {:else if shownSuwayomi.length}
              <div class="list">
                {#each shownSuwayomi as sv (sv.serverId)}{@render suwayomiRow(sv)}{/each}
              </div>
            {:else if q}
              {@render nothing(`No server matches “${q}”.`)}
            {:else}
              <div class="list">
                <button type="button" class="row link addrow" onclick={() => openAddServer()}>
                  <span class="repo-ic"><Icon name="plus" size={18} /></span>
                  <span class="main">
                    <span class="name">Connect a Suwayomi server</span>
                    <span class="sub">Use Android extensions: their sources show up here like any other</span>
                  </span>
                  <Icon name="forward" size={16} class="chev" />
                </button>
              </div>
            {/if}
            <p class="foot">
              {SUWAYOMI_WHY}
              <button type="button" class="guide" onclick={() => void openLink(SUWAYOMI_GUIDE)}>
                How to set it up
              </button>
            </p>
          {:else}
            {#if !mediaServers || !shares}
              {@render skeleton()}
            {:else if serversShown}
              <div class="list">
                {#each shownMediaServers as s (s.sourceId)}{@render mediaServerRow(s, false)}{/each}
                {#each shownShares as s (s.sourceId)}{@render mediaServerRow(s, true)}{/each}
              </div>
            {:else if q}
              {@render nothing(`No server matches “${q}”.`)}
            {:else}
              <div class="list">
                <button type="button" class="row link addrow" onclick={() => openAddServer()}>
                  <span class="repo-ic"><Icon name="plus" size={18} /></span>
                  <span class="main">
                    <span class="name">Watch from your own server</span>
                    <span class="sub">
                      Sign in to Jellyfin or Emby, or add a WebDAV shared folder from your NAS or PC
                    </span>
                  </span>
                  <Icon name="forward" size={16} class="chev" />
                </button>
              </div>
            {/if}
            <p class="foot">
              Titles from your servers and shared folders open like any other and land in your Movies &amp; TV
              library. Yorin talks only to the servers you add; sign-in tokens and passwords stay in the
              system keychain. Suwayomi servers (Android manga extensions) are on the Manga tab.
            </p>
          {/if}
        </ManageSection>
      </div>

      <!-- Available -->
      <div id="ms-available">
        <ManageSection
          title="Available"
          count={isManga ? shownMangaAvailable.length : shownMediaAvailable.length}
          total={availableTotal}
          bind:open={() => isOpen('available'), (v) => setOpen('available', v)}
        >
          {#if !loaded}
            {@render skeleton()}
          {:else if isManga && shownMangaAvailable.length}
            <div class="list">
              {#each shownMangaAvailable as e (e.pkg)}
                <div
                  class="row"
                  use:contextMenu={[
                    { label: 'Install', icon: 'download', run: () => void installManga(e, 'Installed') },
                  ]}
                >
                  <SourceIcon src={e.iconUrl} name={e.name} />
                  <span class="main">
                    <span class="name">
                      {e.name}
                      {#if e.nsfw}<span class="tag nsfw">18+</span>{/if}
                    </span>
                    <span class="sub">
                      {[
                        langName(e.lang),
                        `v${e.versionName}`,
                        e.sources.length > 1 ? `${e.sources.length} sources` : '',
                      ]
                        .filter(Boolean)
                        .join(' · ')}
                    </span>
                  </span>
                  <Button size="sm" loading={busy[e.pkg]} onclick={() => installManga(e)}>Install</Button>
                </div>
              {/each}
            </div>
          {:else if !isManga && shownMediaAvailable.length}
            <div class="list">
              {#each shownMediaAvailable as e (e.repoUrl + e.id)}
                <div class="row">
                  <SourceIcon src={e.iconUrl} name={e.name} />
                  <span class="main">
                    <span class="name">
                      {e.name}
                      {#if !e.verified}<span class="tag warn">Unverified</span>{/if}
                      {#if e.nsfw}<span class="tag nsfw">18+</span>{/if}
                    </span>
                    <span class="sub">
                      {[langName(e.lang), e.types.join(', '), `v${e.versionName}`]
                        .filter(Boolean)
                        .join(' · ')}
                    </span>
                  </span>
                  {#if e.supported}
                    <Button size="sm" loading={busy[e.sourceId]} onclick={() => void installMedia(e)}>
                      Install
                    </Button>
                  {:else}
                    <span class="sub">Needs a newer Yorin</span>
                  {/if}
                </div>
              {/each}
            </div>
          {:else}
            {@render nothing(
              q
                ? `Nothing available matches “${q}”.`
                : repos.length
                  ? 'Everything from your repositories is installed.'
                  : 'Add a repository to see what you can install.',
            )}
          {/if}
        </ManageSection>
      </div>
    </div>
  {/if}
</Page>

<SelectionBar count={selectedList.length} onclear={clearSel}>
  <Button variant="danger" size="sm" icon="trash" onclick={() => askRemove(selectedList)}>
    Remove {selectedList.length}
  </Button>
</SelectionBar>

<RemoveSheet
  bind:open={removeOpen}
  selected={removeItems}
  installed={installedItems}
  {titleCounts}
  onconfirm={(plan) => void doRemove(plan)}
/>
<SourceSettingsSheet bind:open={settingsOpen} source={settingsFor} />
<AddAddonSheet bind:open={addOpen} onadded={() => void loadMedia()} />
<AddPluginRepoSheet bind:open={pluginOpen} onadded={() => void loadPlugins()} />
<AddServerSheet
  bind:open={serverOpen}
  kind={serverKind}
  prefill={serverPrefill}
  onadded={() => void Promise.all([loadServers(), loadManga()]).then(loadCounts)}
/>

<style>
  /* Section pills (All + one per section, with its colour dot and count) and the filter. */
  .toolbar {
    display: flex;
    align-items: center;
    flex-wrap: wrap;
    gap: 12px;
    margin-top: -6px;
  }
  .tabs {
    display: flex;
    flex-wrap: wrap;
    gap: 8px;
  }
  .tab,
  .pill {
    display: inline-flex;
    align-items: center;
    gap: 8px;
    height: 36px;
    padding: 0 16px;
    border: 1px solid var(--color-separator);
    border-radius: var(--radius-pill);
    background: var(--color-fill);
    color: var(--color-text-2);
    font-size: 13px;
    font-weight: 700;
    transition:
      background var(--dur-base) var(--ease-out),
      color var(--dur-base),
      border-color var(--dur-base),
      box-shadow var(--dur-slow) var(--ease-out),
      transform var(--dur-lift) var(--ease-lift);
  }
  .tab:hover,
  .pill:hover {
    background: var(--color-fill-2);
    color: var(--color-text);
  }
  .tab:active,
  .pill:active {
    transform: scale(0.97);
  }
  .tab.on {
    background: color-mix(in srgb, var(--tab-c) 16%, var(--color-card));
    border-color: color-mix(in srgb, var(--tab-c) 45%, transparent);
    color: var(--color-text);
    box-shadow: 0 8px 20px -12px var(--tab-c);
  }
  .tab .sdot,
  .pill .sdot {
    background: var(--tab-c);
  }
  .tn {
    font-size: 11px;
    opacity: 0.6;
  }
  .sdot {
    width: 8px;
    height: 8px;
    border-radius: 50%;
    flex: none;
  }
  .dots {
    display: inline-flex;
    gap: 3px;
  }
  .dots .sdot {
    width: 7px;
    height: 7px;
  }
  .search {
    flex: 1;
    min-width: 240px;
    max-width: 380px;
    margin-left: auto;
  }
  /* Updates waiting: one warm card with Update all. */
  .banner {
    display: flex;
    align-items: center;
    gap: 14px;
    padding: 12px 16px;
    border-radius: var(--radius-md);
    background: linear-gradient(
      135deg,
      color-mix(in srgb, var(--mode-accent) 18%, transparent),
      color-mix(in srgb, var(--mode-accent) 6%, transparent)
    );
    box-shadow: inset 0 0 0 1px color-mix(in srgb, var(--mode-accent) 32%, transparent);
    animation: yorin-fade-up var(--dur-page) var(--ease-out);
  }
  .b-ic {
    display: grid;
    place-items: center;
    width: 34px;
    height: 34px;
    border-radius: 11px;
    background: var(--mode-accent);
    color: var(--mode-on, #fff);
    flex: none;
  }
  .b-text {
    flex: 1;
    font-size: 14px;
    font-weight: 600;
  }
  /* All: servers as cards, then installed and repositories side by side. */
  .overview {
    display: flex;
    flex-direction: column;
    gap: 26px;
    padding-bottom: 72px;
  }
  .block {
    display: flex;
    flex-direction: column;
    gap: 12px;
    min-width: 0;
  }
  .sh {
    display: flex;
    align-items: baseline;
    gap: 8px;
    font-size: 18px;
    font-weight: 700;
  }
  .sn {
    font-size: 12px;
    font-weight: 600;
    color: var(--color-text-3);
  }
  .cols {
    display: grid;
    grid-template-columns: minmax(0, 1.6fr) minmax(0, 1fr);
    gap: 22px;
    align-items: start;
  }
  @media (max-width: 1180px) {
    .cols {
      grid-template-columns: minmax(0, 1fr);
    }
  }
  .cards {
    display: grid;
    grid-template-columns: repeat(auto-fill, minmax(240px, 1fr));
    gap: 14px;
  }
  .card {
    display: flex;
    flex-direction: column;
    gap: 14px;
    min-height: 112px;
    padding: 14px;
    border-radius: var(--radius-lg);
    background: var(--color-card);
    box-shadow: inset 0 0 0 1px var(--color-hairline);
    transition:
      transform var(--dur-lift) var(--ease-lift),
      box-shadow var(--dur-slow) var(--ease-out),
      background var(--dur-fast);
  }
  .card.link:hover {
    transform: translateY(-3px);
    box-shadow:
      inset 0 0 0 1px var(--color-separator),
      var(--glow-soft);
  }
  .card.sel {
    background: color-mix(in srgb, var(--mode-accent) 10%, var(--color-card));
  }
  .srv-top {
    display: flex;
    align-items: center;
    gap: 10px;
  }
  .srv-name:hover {
    text-decoration: underline;
  }
  .srv-foot {
    display: flex;
    align-items: center;
    gap: 10px;
    margin-top: auto;
  }
  .status {
    flex: 1;
    display: inline-flex;
    align-items: center;
    gap: 6px;
    font-size: 12px;
    font-weight: 600;
  }
  .status .sdot {
    background: currentColor;
    box-shadow: 0 0 8px currentColor;
  }
  .status.ok {
    color: var(--sys-green);
  }
  .status.warn {
    color: var(--sys-orange);
  }
  .status.bad {
    color: var(--sys-red);
  }
  .card.add {
    align-items: center;
    justify-content: center;
    flex-direction: row;
    gap: 8px;
    border: 1.5px dashed var(--color-separator);
    background: none;
    box-shadow: none;
    color: var(--color-text-2);
    font-size: 14px;
    font-weight: 700;
  }
  .card.add:hover {
    color: var(--color-text);
    border-color: var(--mode-accent);
    background: var(--color-hover);
  }
  .more {
    display: flex;
    flex-direction: column;
    gap: 8px;
    padding: 18px;
    border-radius: var(--radius-lg);
    background: linear-gradient(
      135deg,
      color-mix(in srgb, var(--mode-anime) 18%, transparent),
      color-mix(in srgb, var(--mode-movies) 10%, transparent)
    );
    box-shadow: inset 0 0 0 1px var(--color-hairline);
  }
  .more strong {
    font-size: 15px;
    font-weight: 800;
  }
  .more > span {
    font-size: 13px;
    color: var(--color-text-2);
  }
  .more-links {
    display: flex;
    flex-wrap: wrap;
    gap: 6px;
    margin-top: 4px;
  }
  .more .pill {
    height: 30px;
    padding: 0 12px;
    font-size: 12px;
  }
  .groups {
    display: flex;
    flex-direction: column;
    gap: 26px;
    max-width: 1100px;
    padding-bottom: 72px;
  }
  .list {
    display: flex;
    flex-direction: column;
    background: var(--color-card);
    border-radius: var(--radius-lg);
    box-shadow: inset 0 0 0 1px var(--color-hairline);
    overflow: hidden;
  }
  .row {
    display: flex;
    align-items: center;
    gap: 12px;
    min-height: 62px;
    padding: 10px 16px;
    border-bottom: 1px solid var(--color-hairline);
    /* Long lists: rows off screen skip layout and paint. */
    content-visibility: auto;
    contain-intrinsic-size: auto 60px;
  }
  .row:last-child {
    border-bottom: none;
  }
  .row.link {
    cursor: default;
    transition: background var(--dur-fast);
  }
  .row.link:hover {
    background: var(--color-hover);
  }
  .row.sel {
    background: color-mix(in srgb, var(--mode-accent) 10%, transparent);
  }
  .row.off .main {
    opacity: 0.6;
  }
  .main {
    flex: 1;
    min-width: 0;
    display: flex;
    flex-direction: column;
  }
  .name {
    display: flex;
    align-items: center;
    gap: 7px;
    font-weight: 600;
    font-size: 14.5px;
  }
  .sub {
    font-size: 12.5px;
    color: var(--color-text-2);
    white-space: nowrap;
    overflow: hidden;
    text-overflow: ellipsis;
  }
  .meta {
    font-size: 12.5px;
    color: var(--color-text-3);
    white-space: nowrap;
  }
  .row :global(.chev) {
    color: var(--color-text-3);
    flex: none;
  }
  .tag {
    display: inline-flex;
    align-items: center;
    gap: 3px;
    height: 18px;
    padding: 0 7px;
    border-radius: var(--radius-pill);
    background: var(--color-fill);
    color: var(--color-text-2);
    font-size: 10.5px;
    font-weight: 700;
    letter-spacing: 0.02em;
    white-space: nowrap;
  }
  .nsfw,
  .bad {
    background: color-mix(in srgb, var(--sys-red) 16%, transparent);
    color: var(--sys-red);
  }
  .tag.warn {
    background: color-mix(in srgb, var(--sys-orange) 18%, transparent);
    color: var(--sys-orange);
  }
  .tag.upd {
    background: var(--mode-accent);
    color: var(--mode-on, #fff);
    font-weight: 800;
    text-transform: uppercase;
    font-size: 9.5px;
    letter-spacing: 0.04em;
  }
  .warnText {
    color: var(--sys-orange);
  }
  .check {
    flex: none;
    display: grid;
    place-items: center;
    width: 20px;
    height: 20px;
    padding: 0;
    border-radius: 6px;
    border: 1.5px solid var(--color-text-3);
    background: none;
    color: white;
  }
  .check.on {
    border-color: var(--mode-accent);
    background: var(--mode-accent);
  }
  .check.placeholder {
    visibility: hidden;
  }
  .repo-ic {
    width: 36px;
    height: 36px;
    border-radius: 12px;
    display: grid;
    place-items: center;
    background: var(--color-fill);
    color: var(--color-text-2);
    flex: none;
  }
  .order {
    display: flex;
    flex-direction: column;
    gap: 2px;
  }
  .order button {
    display: grid;
    place-items: center;
    width: 22px;
    height: 18px;
    border: none;
    border-radius: 5px;
    background: var(--color-fill);
    color: var(--color-text-2);
  }
  .order button:disabled {
    opacity: 0.35;
  }
  .add {
    display: flex;
    gap: 10px;
  }
  .field {
    flex: 1;
    display: flex;
    align-items: center;
    gap: 10px;
    height: 40px;
    padding: 0 14px;
    border-radius: 12px;
    background: var(--color-fill);
    color: var(--color-text-2);
    transition: box-shadow var(--dur-fast);
  }
  .field:focus-within {
    box-shadow: 0 0 0 2px var(--color-focus);
  }
  .field.bad {
    box-shadow: 0 0 0 1.5px var(--color-danger);
  }
  .field input {
    flex: 1;
    border: none;
    background: none;
    font-size: 14px;
    color: var(--color-text);
  }
  .err {
    font-size: 13px;
    color: var(--color-danger);
  }
  .foot {
    font-size: 12px;
    color: var(--color-text-2);
    padding: 0 6px;
  }
  .find {
    display: flex;
    justify-content: center;
  }
  :global(.spinning .yorin-icon) {
    animation: spin 0.9s linear infinite;
  }
  @keyframes spin {
    to {
      transform: rotate(360deg);
    }
  }
  .row.nested {
    min-height: 48px;
    padding-left: 44px;
    background: color-mix(in srgb, var(--color-fill) 40%, transparent);
  }
  .row :global(.rot .yorin-icon) {
    transform: rotate(-90deg);
  }
  .addrow {
    width: 100%;
    border: none;
    background: none;
    font: inherit;
    color: inherit;
    text-align: left;
    cursor: pointer;
  }
  .addrow .repo-ic {
    color: var(--mode-accent, var(--color-accent));
  }
  .guide {
    padding: 0;
    border: none;
    background: none;
    color: var(--mode-accent, var(--color-accent));
    font: inherit;
    font-weight: 600;
    cursor: pointer;
  }
  .guide:hover {
    text-decoration: underline;
  }
  .what {
    font-size: 13px;
    color: var(--color-text-2);
    background: var(--color-card);
    border-radius: var(--radius-lg);
    box-shadow: 0 0 0 0.5px var(--color-hairline);
    padding: 10px 14px;
  }
  .what summary {
    cursor: pointer;
    font-weight: 600;
    color: var(--color-text);
  }
  .what ul {
    margin: 8px 0 2px;
    padding: 0;
    list-style: none;
    display: flex;
    flex-direction: column;
    gap: 5px;
  }
  .what .ok {
    color: var(--sys-green);
    font-weight: 700;
  }
  .what .no {
    color: var(--sys-red);
    font-weight: 700;
  }
  .what .via {
    color: var(--color-text-3);
    font-weight: 700;
  }
  .key {
    height: 32px;
    width: 200px;
    padding: 0 10px;
    border: none;
    border-radius: var(--radius-sm);
    background: var(--color-fill);
    color: var(--color-text);
  }
</style>
