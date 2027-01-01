<script lang="ts">
  import { untrack } from 'svelte';
  import { SvelteMap } from 'svelte/reactivity';
  import { goto, replaceState } from '$app/navigation';
  import { page } from '$app/state';
  import { api, errorText } from '$lib/api';
  import type { ExtensionInfo, Repo, SourceInfo } from '$lib/api/types';
  import Button from '$lib/ds/components/Button.svelte';
  import EmptyState from '$lib/ds/components/EmptyState.svelte';
  import Icon from '$lib/ds/components/Icon.svelte';
  import IconButton from '$lib/ds/components/IconButton.svelte';
  import IconSquare from '$lib/ds/components/IconSquare.svelte';
  import Kbd from '$lib/ds/components/Kbd.svelte';
  import Skeleton from '$lib/ds/components/Skeleton.svelte';
  import Toggle from '$lib/ds/components/Toggle.svelte';
  import { contextMenu, type MenuItem } from '$lib/ds/components/contextmenu.svelte';
  import { keys } from '$lib/keys/scopes.svelte';
  import Page from '$lib/components/Page.svelte';
  import { downloads } from '$lib/downloads/store.svelte';
  import { openMenu } from '$lib/manga/menu';
  import SelectionBar from '$lib/manga/SelectionBar.svelte';
  import SourceIcon from '$lib/manga/SourceIcon.svelte';
  import { sources as sourcesStore } from '$lib/manga/stores.svelte';
  import AddServerSheet from '$lib/media/AddServerSheet.svelte';
  import { mediaApi } from '$lib/media';
  import { yorinServerApi } from '$lib/yorinserver';
  import { yorinServer } from '$lib/yorinserver/store.svelte';
  import type { ServerExtension, ServerRepo } from '$lib/yorinserver/types';
  import { librarySources } from '$lib/media/library-sources';
  import { serverHealth } from '$lib/media/server-health.svelte';
  import { serverHref, serverLine, serversApi, type MediaServer } from '$lib/media/servers';
  import { shareHref, shareLine, sharesApi, type MediaShare } from '$lib/media/shares';
  import SourceSettingsSheet from '$lib/media/SourceSettingsSheet.svelte';
  import MangaSettingsSheet from '$lib/manga/SourceSettingsSheet.svelte';
  import {
    suwayomiApi,
    suwayomiHref,
    isManagedServer,
    suwayomiLine,
    openLink,
    type SuwayomiServer,
  } from '$lib/media/suwayomi';
  import { torboxApi } from '$lib/media/torbox';
  import type { ShimPreview } from '$lib/ipc/bindings';
  import type {
    HayaseEntry,
    MediaExtension,
    MediaRepo,
    PluginProvider,
    PluginRepo,
    StremioAddon,
  } from '$lib/media/types';
  import { modes } from '$lib/nav';
  import { addonHref, browsable } from '$lib/media/addon-browse';
  import { novelsApi } from '$lib/novels';
  import { passCheck as passSiteCheck } from '$lib/novels/challenge';
  import {
    GUTENBERG_ROUTE,
    type NovelCatalog,
    type NovelOpdsServer,
    type NovelRepo,
    type NovelSources,
  } from '$lib/novels/api';
  import AddOpdsServerSheet from '$lib/novels/AddOpdsServerSheet.svelte';
  import NovelSettingsSheet from '$lib/novels/NovelSettingsSheet.svelte';
  import { serverLine as opdsLine } from '$lib/novels/opds';
  import { settings } from '$lib/settings/settings.svelte';
  import { ui } from '$lib/stores/ui.svelte';
  import { trackingApi } from '$lib/tracking';
  import { account } from '$lib/account/store.svelte';
  import { draftFromParams, type ServerDraft } from '$lib/account/setup';
  import { accountSetup } from './account.svelte';
  import AddDialog from './AddDialog.svelte';
  import { KIND_TAG, mergeByLanguage, type AvailableItem } from './available';
  import BigRepo from './BigRepo.svelte';
  import {
    langLabel,
    mangaAvailable,
    marketplaceAnime,
    mediaAvailable,
    novelAvailable,
    repoCounts,
  } from './builders';
  import { looksLikeLink } from './detect';
  import { groupAvailable } from './group';
  import { healthMonitor } from './monitor.svelte';
  import { errorSummary, statusLabel } from './monitor';
  import { sourcePrefs } from './prefs.svelte';
  import { health, healthSummary, type Health } from './health';
  import { sourceLanguages } from './languages.svelte';
  import {
    addonItem,
    addonTabs,
    asTab,
    forKind,
    isOrphan,
    mangaSourceItem,
    mangaTitleCounts,
    matches,
    mediaSourceItem,
    mediaTitleCounts,
    novelRepoItem,
    novelSourceItem,
    pluginRepoItem,
    serverRepoItem,
    repoItem,
    runRemoval,
    sameRepo,
    serverItem,
    sourceTotals,
    suwayomiTitleCounts,
    isGroupExpanded,
    repositoryGroups,
    itemKey,
    type ManageItem,
    type ManageKind,
    type ManageTab,
    type RemovalPlan,
  } from './manage';
  import RemoveSheet from './RemoveSheet.svelte';
  import LanguageSwitch from './LanguageSwitch.svelte';
  import { groupRows, type SourceRow } from './rows';
  import SourceSheet from './SourceSheet.svelte';
  import SourceTiles from './SourceTiles.svelte';
  import { sourceSummary } from './summary.svelte';

  /**
   * Sources (docs/sources-page.md): one page for everything. Chips pick a kind (All, Manga, Anime, Movies & TV,
   * Novels, Books); one field takes a search or any pasted link (the Add dialog works out what it is). Installed
   * is on the left, with its health in words and an action; on the right are Get more (your languages, one-tap Get)
   * and Where they come from. Movies & TV and Anime start with How you watch, then Add-ons, Providers and plugins,
   * Your servers and Faster streams. A repo with hundreds of sources opens on its own page, grouped by language.
   * Removing offers to remove a repo's sources too; library titles always stay.
   */

  // ── Tab and search ────────────────────────────────────────────────────────────────────────────
  const kindModes = $derived(
    modes.filter(
      (m): m is (typeof modes)[number] & { id: ManageKind } =>
        m.id !== 'novels' && (settings.value.enabledModes[m.id] || m.id === settings.value.mode),
    ),
  );
  let kind = $state<ManageTab>(asTab(page.url.searchParams.get('kind')) ?? 'all');
  let query = $state('');
  const q = $derived(query.trim());
  const isWatch = $derived(kind === 'anime' || kind === 'movies');
  const novelsOn = $derived(settings.value.enabledModes.novels || kind === 'novels' || kind === 'books');

  // Links into the page: ?kind=, ?q=, ?add=1 opens Add (any other value is a link to start from), ?repo=<url> opens a
  // repo's whole list.
  function applyParams(url: typeof page.url) {
    const k = asTab(url.searchParams.get('kind'));
    if (k && k !== kind) kind = k;
    const qs = url.searchParams.get('q');
    if (qs) query = qs;
    const add = url.searchParams.get('add');
    if (add) openAdd(add === '1' ? '' : add);
    const repo = url.searchParams.get('repo');
    if (repo) pendingRepo = repo;
    const draft = draftFromParams(url.searchParams);
    if (draft) openSignIn(draft);
  }
  /** "Sign in" on a server row of Set up from your account: the add-server form, filled in but for the credentials. */
  let signInDraft = $state<ServerDraft | null>(null);
  let signInOpdsOpen = $state(false);
  function openSignIn(d: ServerDraft) {
    signInDraft = d;
    if (d.server === 'opds') signInOpdsOpen = true;
    else {
      serverPrefill = null;
      serverOpen = true;
    }
  }
  /** The row turns ready right away: apply it now that the server is here. */
  function signedIn() {
    const key = signInDraft?.key;
    if (key) void account.retrySetup(key);
  }
  let pendingRepo = $state<string | null>(null);
  $effect(() => {
    const url = page.url;
    untrack(() => applyParams(url));
  });
  $effect(() => {
    const url = new URL(page.url.href);
    if (
      url.searchParams.get('kind') === kind &&
      !['tab', 'add', 'section', 'repo', 'signin'].some((p) => url.searchParams.has(p))
    )
      return;
    url.searchParams.set('kind', kind);
    for (const k of ['tab', 'add', 'section', 'repo', 'signin', 'url', 'user', 'name', 'setup'])
      url.searchParams.delete(k);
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
  let marketplaces = $state<ShimPreview[]>([]);
  let torrents = $state<HayaseEntry[]>([]);
  let mediaError = $state<string | null>(null);
  let suwayomi = $state<SuwayomiServer[] | null>(null);
  let mediaServers = $state<MediaServer[] | null>(null);
  let shares = $state<MediaShare[] | null>(null);
  let novelRepos = $state<NovelRepo[] | null>(null);
  let novelCatalog = $state<NovelCatalog | null>(null);
  let novelSources = $state<NovelSources | null>(null);
  let opdsServers = $state<NovelOpdsServer[] | null>(null);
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
  const loadMarketplaces = async () => (marketplaces = await mediaApi.marketplaces().catch(() => []));
  const loadTorrents = async () => (torrents = await mediaApi.hayaseInstalled().catch(() => []));
  const loadTmdb = async () => (tmdbSet = await trackingApi.tmdbKeySet().catch(() => false));
  async function loadServers() {
    [suwayomi, mediaServers, shares] = await Promise.all([
      suwayomiApi.list().catch(() => []),
      serversApi.list().catch(() => []),
      sharesApi.list().catch(() => []),
    ]);
    for (const s of librarySources(mediaServers, shares)) void serverHealth.refresh(s);
  }
  async function loadNovels(reload = false) {
    try {
      [novelRepos, novelCatalog, novelSources, opdsServers] = await Promise.all([
        novelsApi.repos(),
        novelsApi.catalog(reload),
        novelsApi.sources(),
        novelsApi.opdsServers(),
      ]);
    } catch {
      novelRepos ??= [];
      novelCatalog ??= { plugins: [], failures: [] };
      novelSources ??= { installed: [], broken: [] };
      opdsServers ??= [];
    }
  }
  /** Library titles per source and server, for "N titles in library" (best effort). */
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
  // Repositories the Yorin server runs (CloudStream, Aniyomi): listed with the others, paused when it is off.
  let serverRepos = $state<ServerRepo[]>([]);
  const serverOn = $derived(yorinServer.view?.phase === 'running');
  const serverConfigured = $derived(!!yorinServer.view?.prefs.enabled);
  const loadServerRepos = async () => {
    serverRepos = serverOn ? await yorinServerApi.repos().catch(() => []) : [];
  };
  $effect(() => {
    void serverOn;
    void loadServerRepos();
  });
  $effect(() => yorinServer.follow());
  const loadAll = async (refresh = false) => {
    await Promise.all([
      loadServerRepos(),
      loadManga(refresh),
      loadMedia(refresh),
      loadPlugins(),
      loadMarketplaces(),
      loadTorrents(),
      loadServers(),
      loadNovels(refresh),
    ]);
    void loadCounts();
  };

  $effect(() => {
    untrack(() => {
      sourcePrefs.load();
      healthMonitor.load();
      // The lists wait at most a few seconds for slow repositories; when one kept them, ask again once it has answered.
      const t0 = performance.now();
      void loadAll().then(() => {
        if (performance.now() - t0 < 2500) return;
        for (const ms of [8000, 32000]) setTimeout(() => void loadAll(), ms);
      });
      void loadTmdb();
      void torboxApi.connected().then(
        (on) => (torboxOn = on),
        () => {},
      );
    });
    let off: (() => void) | undefined;
    let gone = false;
    void novelsApi.onChanged(() => void loadNovels()).then((u) => (gone ? u() : (off = u)));
    return () => {
      gone = true;
      off?.();
    };
  });

  const loaded = $derived(!!mangaExts && !!mediaExts && !!novelSources);
  const loadError = $derived(mangaError ?? mediaError);

  // ── Lookups ───────────────────────────────────────────────────────────────────────────────────
  const local = $derived(mangaSrcs.find((s) => s.isLocal));
  const srcsOf = (pkg: string) => mangaSrcs.filter((s) => s.pkg === pkg && !s.serverId);
  const suwayomiSources = (sv: SuwayomiServer) => mangaSrcs.filter((s) => s.serverId === sv.serverId);
  const titlesLine = (key: string) => {
    const n = titleCounts.get(key) ?? 0;
    return n ? `${n} ${n === 1 ? 'title' : 'titles'} in library` : '';
  };
  const copy = (text: string) => void navigator.clipboard?.writeText(text);
  const hostOf = (url: string) => url.replace(/^https?:\/\//, '').replace(/\/.*$/, '');
  const serves = (a: StremioAddon) =>
    a.resources
      .map(
        (r) =>
          ({ catalog: 'Catalogs', meta: 'Show info', stream: 'Streams', subtitles: 'Subtitles' })[r] ?? r,
      )
      .join(' · ');
  const mangaRepoName = (url: string) => mangaRepos?.find((r) => sameRepo(r.url, url))?.name ?? hostOf(url);
  const mediaRepoName = (url: string) => mediaRepos?.find((r) => sameRepo(r.url, url))?.name ?? hostOf(url);
  const unreachable = (sourceId: string) => serverHealth.get(sourceId)?.reachable === false;

  // ── Installed: every kind as one row ──────────────────────────────────────────────────────────
  const mediaTag = (e: MediaExtension) => {
    const k = forKind(e, 'anime') && forKind(e, 'movies') ? null : forKind(e, 'anime') ? 'anime' : 'movies';
    return k === 'anime' ? 'ANIME' : k === 'movies' ? 'MOVIES & TV' : 'ANIME · MOVIES';
  };

  /** What the daily and on-demand checks found for these source ids, as input to the row's health words. */
  function monitorInput(ids: string[]): { broken?: string; slow?: boolean } {
    const worst = ids
      .map((id) => ({ id, st: healthMonitor.status(id) }))
      .sort(
        (a, b) =>
          ['healthy', 'unknown', 'degraded', 'failing', 'needsCloudflare', 'dead'].indexOf(b.st) -
          ['healthy', 'unknown', 'degraded', 'failing', 'needsCloudflare', 'dead'].indexOf(a.st),
      )[0];
    if (!worst) return {};
    if (worst.st === 'degraded') return { slow: true };
    if (worst.st === 'failing' || worst.st === 'dead')
      return { broken: errorSummary(healthMonitor.records[worst.id]) ?? statusLabel(worst.st) };
    if (worst.st === 'needsCloudflare') return { broken: 'site asked for a check' };
    return {};
  }

  function mangaRow(e: ExtensionInfo): SourceRow {
    const item = mangaSourceItem(e);
    const srcs = srcsOf(e.pkg);
    const orphan = isOrphan(e.repoUrl, mangaRepos ?? []);
    return {
      key: item.key,
      item,
      name: e.name,
      iconUrl: e.iconUrl,
      tag: 'MANGA',
      tabs: ['manga'],
      health: health({
        ...monitorInput(srcs.map((x) => x.id)),
        broken: e.broken ?? monitorInput(srcs.map((x) => x.id)).broken,
        hasUpdate: e.hasUpdate,
      }),
      grouping: {
        lang: e.lang,
        repo: e.repoUrl,
        variants: srcs.length
          ? srcs.map((x) => ({ lang: x.lang, id: x.id, href: `/sources/${x.id}` }))
          : [{ lang: e.lang, id: e.pkg, href: null }],
      },
      meta: [
        e.hasUpdate ? `v${e.versionName} available` : `v${e.versionName}`,
        orphan ? 'repo removed' : '',
        titlesLine(item.key),
      ]
        .filter(Boolean)
        .join(' · '),
      subtitle: ['Manga', langLabel(e.lang), `v${e.versionName}`].join(' · '),
      about: [
        `From ${mangaRepoName(e.repoUrl)}${orphan ? ' (repo removed)' : ''}`,
        titlesLine(item.key).replace('in library', 'in your library'),
        e.sources.length > 1 ? `${e.sources.length} sources in this extension` : '',
      ].filter(Boolean),
      href: srcs.length === 1 ? `/sources/${srcs[0]!.id}` : null,
      choiceKeys: srcs.map((x) => x.id),
      fix: () => installManga(e),
      update: () => installManga(e),
      shareUrl: e.repoUrl,
      settings: srcs[0]
        ? () => ((mangaSettings = { id: srcs[0]!.id, name: e.name }), (mangaSettingsOpen = true))
        : undefined,
      menu: () => [
        ...srcs.flatMap((s) => [
          {
            label: `Browse ${s.name}${srcs.length > 1 ? ` (${langLabel(s.lang)})` : ''}`,
            icon: 'discover',
            run: () => void goto(`/sources/${s.id}`),
          } as MenuItem,
          ...(s.supportsLatest
            ? [
                {
                  label: 'Latest',
                  icon: 'clock',
                  run: () => void goto(`/sources/${s.id}?list=latest`),
                } as MenuItem,
              ]
            : []),
        ]),
        { label: 'Copy package name', icon: 'copy', run: () => copy(e.pkg) },
      ],
      busy: busy[e.pkg],
    };
  }

  function mediaRow(e: MediaExtension): SourceRow {
    const item = mediaSourceItem(e);
    return {
      key: item.key,
      item,
      name: e.name,
      iconUrl: e.iconUrl,
      tag: mediaTag(e),
      tabs: [
        ...(forKind(e, 'anime') ? (['anime'] as const) : []),
        ...(forKind(e, 'movies') ? (['movies'] as const) : []),
      ],
      health: health({ broken: e.broken, hasUpdate: e.hasUpdate, unverified: !e.verified }),
      grouping: {
        lang: e.lang,
        repo: e.repoUrl,
        variants: [{ lang: e.lang, id: e.sourceId, href: null }],
      },
      meta: [e.types.join(', '), e.versionName ? `v${e.versionName}` : '', titlesLine(item.key)]
        .filter(Boolean)
        .join(' · '),
      subtitle: [
        mediaTag(e)
          .toLowerCase()
          .replace(/^./, (c) => c.toUpperCase()),
        langLabel(e.lang),
        e.versionName ? `v${e.versionName}` : '',
      ]
        .filter(Boolean)
        .join(' · '),
      about: [
        `From ${mediaRepoName(e.repoUrl)}${e.verified ? ' · signed' : ' · unverified'}`,
        titlesLine(item.key).replace('in library', 'in your library'),
      ].filter(Boolean),
      href: null,
      choiceKeys: [e.sourceId],
      fix: () => installMedia(e),
      update: () => installMedia(e),
      shareUrl: e.repoUrl,
      settings: e.hasSettings ? () => ((settingsFor = e), (settingsOpen = true)) : undefined,
      menu: () =>
        e.hasSettings
          ? [{ label: 'Settings…', icon: 'settings', run: () => ((settingsFor = e), (settingsOpen = true)) }]
          : [],
      busy: busy[e.sourceId],
    };
  }

  function addonRow(a: StremioAddon): SourceRow {
    const item = addonItem(a);
    return {
      key: item.key,
      item,
      name: a.name,
      iconUrl: a.logo,
      tag: 'ADD-ON',
      tabs: addonTabs(a),
      health: health({ needsLink: a.needsSetup }),
      meta: a.needsSetup
        ? serves(a)
        : [serves(a), a.builtIn ? 'built in' : a.host].filter(Boolean).join(' · '),
      subtitle: ['Add-on', a.version ? `v${a.version}` : ''].filter(Boolean).join(' · '),
      about: [
        a.description ?? '',
        a.returnsTorrents ? 'Returns torrent streams: shown only with torrent streaming on.' : '',
      ].filter(Boolean),
      // An add-on that lists catalogs opens as a source (its own browse page).
      href: browsable(a) ? addonHref(a.key) : null,
      choiceKeys: [a.key],
      fix: () => openAdd(''),
      menu: () => [],
      toggle: { on: a.enabled, disabled: a.needsSetup, set: (v) => void toggleAddon(a, v) },
    };
  }

  function suwayomiRow(sv: SuwayomiServer): SourceRow {
    const item = serverItem('suwayomi', sv.serverId, sv.name);
    const n = suwayomiSources(sv).length;
    return {
      key: item.key,
      item,
      name: sv.name,
      iconUrl: null,
      glyph: { icon: 'server', color: 'orange' },
      tag: 'SERVER',
      tabs: ['manga'],
      health: health({ signedOut: !sv.signedIn }),
      meta: ['Suwayomi', `${n} ${n === 1 ? 'source' : 'sources'}`, sv.signedIn ? titlesLine(item.key) : '']
        .filter(Boolean)
        .join(' · '),
      subtitle: `Suwayomi server · ${suwayomiLine(sv)}`,
      about: [suwayomiLine(sv)],
      href: sv.signedIn && !isManagedServer(sv) ? suwayomiHref(sv) : null,
      fix: () => openAddServer(sv),
      update: () => refreshSuwayomi(sv),
      menu: () => [
        ...(isManagedServer(sv)
          ? []
          : [
              {
                label: 'Open server page',
                icon: 'forward',
                run: () => void goto(suwayomiHref(sv)),
              } as MenuItem,
            ]),
        { label: 'Read its sources again', icon: 'refresh', run: () => void refreshSuwayomi(sv) },
        ...(!sv.signedIn
          ? [{ label: 'Add again…', icon: 'user', run: () => openAddServer(sv) } as MenuItem]
          : []),
      ],
      busy: busy[`suwayomi:${sv.serverId}`],
    };
  }

  /** A Mihon extension installed on the Yorin server: its manga sources run there and list like local ones. */
  function serverMihonRow(r: ServerRepo, e: ServerExtension): SourceRow {
    const srcs = mangaSrcs.filter((s) => s.pkg === `mihon:${e.id}`);
    const key = `servermihon:${r.url}|${e.id}`;
    return {
      key,
      item: null,
      name: e.name,
      iconUrl: e.iconUrl,
      tag: 'MANGA',
      tabs: ['manga'],
      health: health({
        ...monitorInput(srcs.map((x) => x.id)),
        broken: e.error ?? monitorInput(srcs.map((x) => x.id)).broken,
        hasUpdate: e.hasUpdate,
      }),
      grouping: {
        lang: e.language ?? '',
        pkg: `mihon:${e.id}`,
        variants: srcs.length
          ? srcs.map((x) => ({ lang: x.lang, id: x.id, href: `/sources/${x.id}` }))
          : [{ lang: e.language ?? '', id: e.id, href: null }],
      },
      meta: [`v${e.version}`, 'Yorin server'].join(' · '),
      subtitle: ['Manga', langLabel(e.language ?? ''), `v${e.version}`].filter(Boolean).join(' · '),
      about: [`From ${r.name} on the Yorin server`, e.error ?? ''].filter(Boolean),
      href: srcs.length === 1 ? `/sources/${srcs[0]!.id}` : null,
      choiceKeys: srcs.map((x) => x.id),
      update: e.hasUpdate ? () => serverMihonAction('update', r, e) : undefined,
      menu: () => [
        ...srcs.map(
          (s) =>
            ({
              label: `Browse ${s.name}${srcs.length > 1 ? ` (${langLabel(s.lang)})` : ''}`,
              icon: 'discover',
              run: () => void goto(`/sources/${s.id}`),
            }) as MenuItem,
        ),
        { label: 'Remove', icon: 'trash', run: () => void serverMihonAction('remove', r, e) } as MenuItem,
      ],
      busy: busy[key],
    };
  }

  async function serverMihonAction(action: 'update' | 'remove', r: ServerRepo, e: ServerExtension) {
    const key = `servermihon:${r.url}|${e.id}`;
    busy = { ...busy, [key]: true };
    try {
      await yorinServerApi.extension(action, r.family, r.url, e.id);
      await Promise.all([loadServerRepos(), loadManga()]);
    } catch (err) {
      ui.toast({ title: 'That did not work', detail: errorText(err), tone: 'danger' });
    } finally {
      busy = { ...busy, [key]: false };
    }
  }

  function mediaServerRow(s: MediaServer | MediaShare, share: boolean): SourceRow {
    const item = serverItem(share ? 'share' : 'jellyfin', s.sourceId, s.name);
    const h = serverHealth.get(s.sourceId);
    const line = share ? shareLine(s as MediaShare) : serverLine(s as MediaServer);
    const counts =
      h && 'movies' in h && (h.movies || h.shows)
        ? [
            h.movies ? `${h.movies.toLocaleString()} movies` : '',
            h.shows ? `${h.shows.toLocaleString()} shows` : '',
          ]
            .filter(Boolean)
            .join(', ')
        : '';
    const hv = health({ signedOut: !s.signedIn, unreachable: s.signedIn && unreachable(s.sourceId) });
    return {
      key: item.key,
      item,
      name: s.name,
      iconUrl: null,
      glyph: {
        icon: share ? 'folder-tree' : 'server',
        color: share ? 'blue' : s.kind === 'emby' ? 'green' : 'purple',
      },
      tag: 'SERVER',
      tabs: ['anime', 'movies'],
      health: hv.tone === 'ok' && h?.reachable ? { ...hv, label: 'Online' } : hv,
      meta: [s.kindName, counts || line, s.signedIn ? titlesLine(item.key) : ''].filter(Boolean).join(' · '),
      subtitle: `${s.kindName} · ${line}`,
      about: [line],
      href: s.signedIn ? (share ? shareHref(s) : serverHref(s)) : null,
      choiceKeys: [s.sourceId],
      fix: () => {
        if (!s.signedIn) return openAddServer(s);
        const ls = librarySources(mediaServers ?? [], shares ?? []).find((x) => x.sourceId === s.sourceId);
        if (ls) void serverHealth.refresh(ls);
      },
      menu: () => [
        s.signedIn
          ? { label: 'Browse', icon: 'forward', run: () => void goto(share ? shareHref(s) : serverHref(s)) }
          : { label: share ? 'Add again…' : 'Sign in…', icon: 'user', run: () => openAddServer(s) },
      ],
    };
  }

  function novelRows(): SourceRow[] {
    const sources = novelSources;
    if (!sources) return [];
    const out: SourceRow[] = [];
    for (const s of sources.installed) {
      const p = novelCatalog?.plugins.find((x) => x.pluginId === s.pluginId && x.installed);
      const item = novelSourceItem(s.sourceId, s.name, p?.repository ?? '');
      const reinstall = () =>
        p
          ? novelRun(s.sourceId, () => novelsApi.installPlugin(p.repository, p.pluginId), `Updated ${s.name}`)
          : undefined;
      out.push({
        key: item.key,
        item,
        name: s.name,
        iconUrl: s.iconUrl,
        tag: 'NOVEL',
        tabs: ['novels'],
        health: health({ hasUpdate: !!p?.hasUpdate }),
        grouping: {
          lang: s.lang,
          repo: p?.repository ?? s.site,
          variants: [{ lang: s.lang, id: s.sourceId, href: `/sources/novel/${s.sourceId}` }],
        },
        meta: `v${s.version}`,
        subtitle: ['Books', langLabel(s.lang), `v${s.version}`].join(' · '),
        about: [
          p ? `From ${novelRepos?.find((r) => r.url === p.repository)?.name ?? hostOf(p.repository)}` : '',
          s.site,
        ].filter(Boolean),
        href: `/sources/novel/${s.sourceId}`,
        choiceKeys: [s.sourceId],
        fix: reinstall,
        update: reinstall,
        shareUrl: p?.repository,
        settings: s.hasSettings
          ? () => ((novelSettingsFor = s.sourceId), (novelSettingsOpen = true))
          : undefined,
        menu: () => [],
        busy: busy[s.sourceId],
      });
    }
    for (const b of sources.broken) {
      const p = novelCatalog?.plugins.find((x) => x.sourceId === b.sourceId);
      const item = novelSourceItem(b.sourceId, b.name, p?.repository ?? '');
      out.push({
        key: item.key,
        item,
        name: b.name,
        iconUrl: null,
        tag: 'NOVEL',
        tabs: ['novels'],
        health: health({ broken: b.reason }),
        meta: '',
        subtitle: 'Books',
        about: [b.reason],
        href: null,
        fix: p
          ? () =>
              novelRun(
                b.sourceId,
                () => novelsApi.installPlugin(p.repository, p.pluginId),
                `Reinstalled ${b.name}`,
              )
          : undefined,
        menu: () => [],
        busy: busy[b.sourceId],
      });
    }
    return out;
  }

  function bookRows(): SourceRow[] {
    const out: SourceRow[] = [
      {
        key: 'builtin:gutenberg',
        item: null,
        name: 'Project Gutenberg',
        iconUrl: null,
        glyph: { icon: 'book', color: 'brown' },
        tag: 'BOOKS',
        tabs: ['books'],
        health: health({}),
        meta: 'Built in · free public-domain books',
        subtitle: 'Books · built in',
        about: ['Free public-domain books: popular, search and EPUB downloads.'],
        href: GUTENBERG_ROUTE,
        menu: () => [],
      },
    ];
    for (const s of opdsServers ?? []) {
      const item = serverItem('opds', s.sourceId, s.name);
      out.push({
        key: item.key,
        item,
        name: s.name,
        iconUrl: null,
        glyph: { icon: 'server', color: 'indigo' },
        tag: 'SERVER',
        tabs: ['books'],
        health: health({}),
        meta: ['OPDS', opdsLine(s)].join(' · '),
        subtitle: `OPDS book server · ${opdsLine(s)}`,
        about: [s.url],
        href: `/novel-server/${s.sourceId}`,
        choiceKeys: [s.sourceId],
        settings: () => ((editServer = s), (editServerOpen = true)),
        menu: () => [
          { label: 'Edit server…', icon: 'pencil', run: () => ((editServer = s), (editServerOpen = true)) },
        ],
      });
    }
    return out;
  }

  function torrentRow(e: HayaseEntry): SourceRow {
    return {
      key: `torrent:${e.sourceId}`,
      item: null,
      name: e.name,
      iconUrl: e.iconUrl,
      tag: 'TORRENT',
      tabs: ['anime'],
      health: health({ broken: e.problem ?? undefined }),
      meta: ['Torrent source', e.version ? `v${e.version}` : ''].filter(Boolean).join(' · '),
      subtitle: 'Anime · torrent source',
      about: ['Torrent results stay hidden unless torrent streaming is on.'],
      href: null,
      menu: () => [{ label: 'Remove', icon: 'trash', run: () => void removeTorrent(e) }],
    };
  }
  async function removeTorrent(e: HayaseEntry) {
    await run(e.sourceId, () => mediaApi.hayaseRemove(e.sourceId), `Removed ${e.name}`);
    await loadAll();
  }

  const addonRows = $derived((addons ?? []).map(addonRow));
  const serverRows = $derived([
    // The built-in server's Suwayomi is a row only while the optional engine is on.
    ...(suwayomi ?? [])
      .filter((sv) => !isManagedServer(sv) || !!yorinServer.view?.prefs.mihon)
      .map(suwayomiRow),
    ...(mediaServers ?? []).map((s) => mediaServerRow(s, false)),
    ...(shares ?? []).map((s) => mediaServerRow(s, true)),
  ]);

  const allRows = $derived<SourceRow[]>(
    groupRows(
      [
        ...(local
          ? [
              {
                key: 'local',
                item: null,
                name: 'Local',
                iconUrl: null,
                local: true,
                tag: 'MANGA',
                tabs: ['manga'],
                health: health({}),
                meta: 'Comics on this computer',
                subtitle: 'Manga · comics on this computer',
                about: ['.cbz, .zip and folders on this computer.'],
                href: `/sources/${local.id}`,
                choiceKeys: [local.id],
                menu: () => [],
              } satisfies SourceRow,
            ]
          : []),
        ...(mangaExts ?? []).filter((e) => e.installed).map(mangaRow),
        ...serverRepos
          .filter((r) => r.family === 'mihon' || r.family === 'kotatsu')
          .flatMap((r) => r.extensions.filter((e) => e.installed).map((e) => serverMihonRow(r, e))),
        ...(mediaExts ?? []).filter((e) => e.installed).map(mediaRow),
        ...addonRows,
        ...torrents.map(torrentRow),
        ...serverRows,
        ...novelRows(),
        ...bookRows(),
      ],
      sourceLanguages.value,
      sourceLanguages.showEvery,
      sourceLanguages.last,
      langLabel,
    ).map((r) => ({
      ...r,
      busy: r.busy ?? false,
      // Still listed here, where it is managed and shown again; Browse leaves it out.
      meta: sourcePrefs.allHidden(r.choiceKeys ?? [])
        ? ['Hidden from Browse', r.meta].filter(Boolean).join(' · ')
        : r.meta,
    })),
  );
  const tabRows = $derived(allRows.filter((r) => kind === 'all' || r.tabs.includes(kind)));
  const shownRows = $derived(
    tabRows
      .filter((r) => matches(q, r.name, r.tag, r.meta, r.health.label))
      .sort((a, b) => (titleCounts.get(b.key) ?? 0) - (titleCounts.get(a.key) ?? 0)),
  );
  const tabCount = (t: ManageTab) => allRows.filter((r) => t === 'all' || r.tabs.includes(t)).length;
  const listRows = $derived(shownRows);
  /** Installed sources and add-ons under the repository they came from; servers and folders follow flat. */
  const groupedRows = $derived(
    repositoryGroups(
      listRows
        .filter((r) => r.item && (r.item.type === 'source' || r.item.type === 'addon'))
        .map((r) => ({
          row: r,
          name: r.name,
          repoUrl: r.item?.repoUrl ?? '',
          broken: r.health.tone === 'bad',
          looseKind: r.item?.type === 'addon' ? ('stremio' as const) : ('other' as const),
        })),
      (url) =>
        mangaRepos?.find((x) => sameRepo(x.url, url))?.name ??
        mediaRepos?.find((x) => sameRepo(x.url, url))?.name ??
        novelRepos?.find((x) => sameRepo(x.url, url))?.name ??
        hostOf(url),
    ),
  );
  const otherRows = $derived(
    listRows.filter((r) => !r.item || (r.item.type !== 'source' && r.item.type !== 'addon')),
  );
  let flipped = $state<Record<string, boolean>>({});
  /** Pinned sources, then the last one you used (iOS Browse › Sources), as rows of this page; never hidden ones. */
  const pinnedRows = $derived(
    sourcePrefs.showPinned && !q
      ? [
          ...new Set(
            sourcePrefs.pinned
              .map((k) => allRows.find((r) => r.href === k || (r.choiceKeys ?? []).includes(k)))
              .filter((r): r is SourceRow => !!r && !rowHidden(r)),
          ),
        ]
      : [],
  );
  const lastUsedRow = $derived.by(() => {
    if (!sourcePrefs.showLast || q || !sourcePrefs.lastUsed) return undefined;
    const r = allRows.find(
      (x) =>
        x.href === sourcePrefs.lastUsed ||
        (x.language && (x.choiceKeys ?? []).some((k) => sourcePrefs.lastUsed === `/sources/${k}`)),
    );
    return r && !pinnedRows.includes(r) && !rowHidden(r) ? r : undefined;
  });

  const installedItems = $derived<ManageItem[]>([
    ...(mangaExts ?? []).filter((e) => e.installed).map(mangaSourceItem),
    ...(mediaExts ?? []).filter((e) => e.installed).map(mediaSourceItem),
  ]);

  // Watch tabs: the groups.
  const providerFolds = $derived(
    (['nuvio', 'skystream'] as const)
      .map((format) => {
        const repos = (plugins ?? []).filter((r) => (r.format === 'skystream') === (format === 'skystream'));
        const list = repos.flatMap((r) => r.providers);
        return { format, repos, providers: list, working: list.filter((p) => p.enabled && p.ready).length };
      })
      .filter((f) => f.repos.length),
  );
  const providerCount = $derived((plugins ?? []).reduce((n, r) => n + r.providers.length, 0));
  const watchServers = $derived(serverRows.filter((r) => r.tabs.includes(kind as ManageTab)));
  const watchAddons = $derived(addonRows.filter((r) => matches(q, r.name, r.meta)));
  let expanded = $state<Record<string, boolean>>({});
  const mediaInstalledFor = $derived(
    (mediaExts ?? []).filter(
      (e) => e.installed && (kind === 'all' || forKind(e, kind as 'anime' | 'movies')),
    ),
  );
  /** Anime's installed extension and torrent sources, listed under the add-ons. */
  const watchSources = $derived(
    kind === 'anime'
      ? [...mediaInstalledFor.map(mediaRow), ...torrents.map(torrentRow)].filter((r) =>
          matches(q, r.name, r.meta),
        )
      : [],
  );
  const streamSources = $derived(
    (addons ?? []).filter((a) => a.enabled && a.resources.includes('stream')).length +
      mediaInstalledFor.length +
      (plugins ?? []).flatMap((r) => r.providers).filter((p) => p.enabled && p.ready).length,
  );
  const catalogAddons = $derived(
    (addons ?? []).filter((a) => a.resources.includes('catalog') && !a.builtIn).length,
  );
  const watchLabel = $derived(kind === 'anime' ? 'Anime' : 'Movies & TV');

  // ── Updates ───────────────────────────────────────────────────────────────────────────────────
  const updateRows = $derived(
    allRows.filter((r) => r.health.action === 'update' && r.item?.type === 'source'),
  );
  async function updateAll() {
    for (const r of updateRows) await r.update?.();
  }

  // ── Get more ──────────────────────────────────────────────────────────────────────────────────
  /** What the repos offer for the current chip, installed or not. */
  const offered = $derived.by<AvailableItem[]>(() => {
    const manga = kind === 'all' || kind === 'manga' ? mangaAvailable(mangaExts ?? [], mangaRepos ?? []) : [];
    const media =
      kind === 'all' || isWatch
        ? mediaAvailable(
            (mediaExts ?? []).filter((e) => kind === 'all' || forKind(e, kind as 'anime' | 'movies')),
            mediaRepos ?? [],
          )
        : [];
    const novels =
      kind === 'all' || kind === 'novels'
        ? novelAvailable(novelCatalog?.plugins ?? [], novelRepos ?? [])
        : [];
    const anime =
      kind === 'all' || kind === 'anime'
        ? marketplaces.flatMap((p) => marketplaceAnime(p, mediaApi.installMarketplace))
        : [];
    return [...manga, ...media, ...anime, ...novels];
  });
  const notInstalled = $derived(
    mergeByLanguage(offered, sourceLanguages.value, sourceLanguages.showEvery).filter((i) => !i.installed),
  );
  const langs = $derived([...sourceLanguages.value, 'all']);
  const nearby = $derived(
    groupAvailable(
      notInstalled.filter((i) => matches(q, i.name, langLabel(i.lang), i.repoName)),
      langs,
    ),
  );
  const getMore = $derived(
    nearby.sections
      .filter((s) => s.open)
      .flatMap((s) => s.sources)
      .slice(0, 5),
  );
  const getMoreTotal = $derived(notInstalled.length);
  const langOptions = $derived.by(() => {
    const counts = new SvelteMap<string, number>();
    for (const i of notInstalled) {
      const l = i.lang.toLowerCase();
      if (l && l !== 'all' && l !== 'multi') counts.set(l, (counts.get(l) ?? 0) + 1);
    }
    for (const l of sourceLanguages.value) if (!counts.has(l.toLowerCase())) counts.set(l.toLowerCase(), 0);
    return [...counts.entries()].sort((a, b) => b[1] - a[1] || a[0].localeCompare(b[0])).slice(0, 14);
  });
  const langSummary = $derived(sourceLanguages.value.map(langLabel).join(', '));
  function languageMenu(e: MouseEvent) {
    openMenu(e, [
      ...langOptions.map(([l, n]) => ({
        label: `${langLabel(l)}${n ? ` · ${n}` : ''}`,
        icon: sourceLanguages.has(l) ? 'check' : undefined,
        run: () => sourceLanguages.toggle(l),
      })),
      { separator: true },
      {
        label: 'Show every language',
        icon: sourceLanguages.showEvery ? 'check' : undefined,
        run: () => sourceLanguages.setShowEvery(!sourceLanguages.showEvery),
      },
    ]);
  }
  async function get(i: AvailableItem) {
    await run(i.id, async () => void (await i.install()), `Installed ${i.name}`);
    await loadAll();
  }
  const bigTitle = $derived(
    kind === 'all' ? 'Get more' : `Get more · ${modes.find((m) => m.id === kind)?.label ?? kind}`,
  );

  // ── The big-repo page ─────────────────────────────────────────────────────────────────────────
  let big = $state<{ title: string; subtitle: string; items: AvailableItem[] } | null>(null);
  function openBigAll() {
    big = {
      title: bigTitle,
      subtitle: `from ${new Set(offered.map((i) => i.repoUrl)).size} repos`,
      items: offered,
    };
  }
  function openBigRepo(url: string) {
    const m = mangaRepos?.find((r) => sameRepo(r.url, url));
    const d = mediaRepos?.find((r) => sameRepo(r.url, url));
    const n = novelRepos?.find((r) => sameRepo(r.url, url));
    if (m) {
      big = {
        title: m.name,
        subtitle: 'Manga repo',
        items: [
          ...mangaAvailable(
            (mangaExts ?? []).filter((e) => sameRepo(e.repoUrl, url)),
            mangaRepos ?? [],
          ),
          ...marketplaces
            .filter((p) => sameRepo(p.url, url))
            .flatMap((p) => marketplaceAnime(p, mediaApi.installMarketplace)),
        ],
      };
    } else if (d) {
      big = {
        title: d.name || hostOf(d.url),
        subtitle: d.kind === 'zangetsu' ? 'unverified' : 'signed',
        items: mediaAvailable(
          (mediaExts ?? []).filter((e) => sameRepo(e.repoUrl, url)),
          mediaRepos ?? [],
        ),
      };
    } else if (n) {
      big = {
        title: n.name || hostOf(n.url),
        subtitle: 'Book plugin repo',
        items: novelAvailable(
          (novelCatalog?.plugins ?? []).filter((p) => sameRepo(p.repository, url)),
          novelRepos ?? [],
        ),
      };
    }
  }
  $effect(() => {
    if (pendingRepo && mangaExts && mediaExts && novelCatalog) {
      const url = pendingRepo;
      pendingRepo = null;
      openBigRepo(url);
    }
  });

  // ── Where they come from ──────────────────────────────────────────────────────────────────────
  const originRepos = $derived.by(() => {
    const m =
      kind === 'all' || kind === 'manga' || kind === 'anime'
        ? (mangaRepos ?? [])
            .filter(
              (r) =>
                kind !== 'anime' ||
                marketplaces.some(
                  (p) => sameRepo(p.url, r.url) && marketplaceAnime(p, async () => {}).length,
                ),
            )
            .map((r) => ({
              name: r.name,
              url: r.url,
              item: repoItem('manga', r),
              domain: 'manga' as const,
            }))
        : [];
    const d =
      kind === 'all' || isWatch
        ? (mediaRepos ?? []).map((r) => ({
            name: r.name || hostOf(r.url),
            url: r.url,
            item: repoItem('media', r),
            domain: 'media' as const,
          }))
        : [];
    const p =
      kind === 'all' || isWatch
        ? (plugins ?? []).map((r) => ({
            name: r.name,
            url: r.url,
            item: pluginRepoItem(r),
            domain: 'plugin' as const,
          }))
        : [];
    const n =
      kind === 'all' || kind === 'novels'
        ? (novelRepos ?? []).map((r) => ({
            name: r.name || hostOf(r.url),
            url: r.url,
            item: novelRepoItem(r.url, r.name),
            domain: 'novel' as const,
          }))
        : [];
    const s = serverRepos
      .filter((r) =>
        r.family === 'aniyomi'
          ? kind === 'all' || kind === 'anime'
          : r.family === 'shosetsu' || r.family === 'ireader'
            ? kind === 'all' || kind === 'novels'
            : r.family === 'mihon' || r.family === 'kotatsu'
              ? kind === 'all' || kind === 'manga'
              : kind === 'all' || isWatch,
      )
      .map((r) => ({
        name: r.name,
        url: r.url,
        item: serverRepoItem(r.family, r.url, r.name),
        domain: 'serverRepo' as const,
        server: r,
      }));
    return [...m, ...d, ...p, ...n, ...s];
  });
  /** Server repos while the Yorin server is off: still there, paused (nothing is listed or installed). */
  const pausedServer = $derived(
    serverConfigured && !serverOn && (kind === 'all' || kind === 'manga' || isWatch),
  );
  /** Opens a server repository's page (its extensions, Install, Update, Remove). */
  const openServerRepo = (r: { server?: ServerRepo }) =>
    r.server &&
    void goto(`/yorin-server/repo?family=${r.server.family}&url=${encodeURIComponent(r.server.url)}`);
  /** The browser check a novel repository's index is behind, if that is why it failed. */
  const repoCheck = (r: { url: string; domain: string }) =>
    r.domain === 'novel'
      ? (novelCatalog?.failures.find((f) => sameRepo(f.repository, r.url))?.check ?? null)
      : null;
  /** Opens the check, then asks the repository again. */
  async function passRepoCheck(url: string) {
    try {
      await passSiteCheck(url);
    } catch (e) {
      ui.toast({ title: 'The check window could not open', detail: errorText(e), tone: 'danger' });
    }
    await loadNovels(true);
  }
  function repoStats(r: { url: string; domain: string }): string {
    if (repoCheck(r)) return 'Needs a quick check before it can list its plugins';
    if (r.domain === 'serverRepo') {
      return repoCounts(serverRepos.find((x) => x.url === r.url)?.extensions ?? []);
    }
    if (r.domain === 'plugin') {
      const pr = plugins?.find((x) => x.url === r.url);
      return `${pr?.providers.length ?? 0} providers`;
    }
    const list =
      r.domain === 'manga'
        ? (mangaExts ?? [])
        : r.domain === 'media'
          ? (mediaExts ?? [])
          : (novelCatalog?.plugins ?? []).map((p) => ({ repoUrl: p.repository, installed: p.installed }));
    const anime =
      r.domain === 'manga'
        ? marketplaces
            .filter((p) => sameRepo(p.url, r.url))
            .flatMap((p) => marketplaceAnime(p, mediaApi.installMarketplace))
        : [];
    return repoCounts([...list.filter((e) => sameRepo(e.repoUrl, r.url)), ...anime]);
  }
  const originServers = $derived(
    kind === 'manga'
      ? serverRows.filter((r) => r.tabs.includes('manga'))
      : kind === 'books'
        ? bookRows().filter((r) => r.item)
        : serverRows,
  );
  let originOpen = $state<Record<string, boolean>>({});
  const origins = $derived.by(() => {
    const list: { id: string; name: string; meta: string; count: number }[] = [];
    if (kind !== 'books') {
      list.push({
        id: 'repos',
        name: 'Repos',
        meta: originRepos.map((r) => r.name).join(', ') || 'None yet',
        count: originRepos.length,
      });
    }
    if (kind === 'all') {
      list.push({
        id: 'addons',
        name: 'Add-ons',
        meta: (addons ?? []).map((a) => a.name).join(', ') || 'None',
        count: addons?.length ?? 0,
      });
    }
    if (kind === 'all' || kind === 'manga' || kind === 'books') {
      list.push({
        id: 'servers',
        name: 'Servers',
        meta: originServers.map((r) => r.name).join(', ') || 'None',
        count: originServers.length,
      });
    }
    if (kind !== 'books') {
      list.push({ id: 'langs', name: 'Languages', meta: langSummary, count: sourceLanguages.value.length });
    }
    return list;
  });

  // ── Selection ─────────────────────────────────────────────────────────────────────────────────
  let selecting = $state(false);
  let selected = $state<Record<string, ManageItem>>({});
  const selectedList = $derived(Object.values(selected));
  const isSel = (key: string) => key in selected;
  function toggleSel(item: ManageItem) {
    if (item.key in selected) {
      const { [item.key]: _, ...rest } = selected;
      selected = rest;
    } else selected = { ...selected, [item.key]: item };
    selecting = true;
  }
  function clearSel() {
    selected = {};
    selecting = false;
  }
  const shownItems = $derived<ManageItem[]>([
    ...(isWatch ? [...watchAddons, ...watchServers].map((r) => r.item!) : listRows.map((r) => r.item)).filter(
      (i): i is ManageItem => !!i,
    ),
    ...(originOpen.repos ? originRepos.map((r) => r.item) : []),
  ]);
  const allShownSelected = $derived(shownItems.length > 0 && shownItems.every((i) => i.key in selected));
  function selectAllShown() {
    if (allShownSelected) {
      const keep = { ...selected };
      for (const i of shownItems) delete keep[i.key];
      selected = keep;
    } else selected = { ...selected, ...Object.fromEntries(shownItems.map((i) => [i.key, i])) };
  }
  $effect(() => {
    if (!selecting) return;
    return keys.push('sources-select', [
      { combo: 'Escape', run: clearSel, label: 'Clear selection' },
      { combo: 'Mod+A', run: selectAllShown, label: 'Select all' },
    ]);
  });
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
          : i.domain === 'serverRepo'
            ? yorinServerApi.removeRepo(
                i.id.split('|')[0] as ServerRepo['family'],
                i.id.slice(i.id.indexOf('|') + 1),
              )
            : i.domain === 'plugin'
              ? mediaApi.removePluginRepo(i.id)
              : i.domain === 'novel'
                ? novelsApi.removeRepo(i.id)
                : mediaApi.removeRepo(i.id),
      removeSource: (i) =>
        i.domain === 'manga'
          ? api.uninstallExtension(i.id)
          : i.domain === 'novel'
            ? novelsApi.uninstallPlugin(i.id)
            : mediaApi.uninstallExtension(i.id),
      removeAddon: (i) => mediaApi.removeAddon(i.id),
      removeServer: (i) =>
        i.domain === 'suwayomi'
          ? suwayomiApi.remove(i.id)
          : i.domain === 'share'
            ? sharesApi.remove(i.id)
            : i.domain === 'opds'
              ? novelsApi.opdsServerRemove(i.id)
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
  const installManga = (e: ExtensionInfo) =>
    run(
      e.pkg,
      async () => {
        await api.installExtension(e.pkg, e.repoUrl);
        await loadManga();
      },
      `${e.installed ? 'Updated' : 'Installed'} ${e.name}`,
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
  const novelRun = (key: string, fn: () => Promise<unknown>, ok: string) =>
    run(
      key,
      async () => {
        await fn();
        await loadNovels();
      },
      ok,
    );

  // ── Add ───────────────────────────────────────────────────────────────────────────────────────
  let addOpen = $state(false);
  let addLink = $state('');
  function openAdd(link = '') {
    addLink = link;
    addOpen = true;
  }
  /** A pasted link goes to the Add dialog; anything else is a search. */
  function fieldPaste(e: ClipboardEvent) {
    const text = e.clipboardData?.getData('text') ?? '';
    if (!looksLikeLink(text)) return;
    e.preventDefault();
    openAdd(text.trim());
  }
  function fieldKey(e: KeyboardEvent) {
    if (e.key === 'Enter' && looksLikeLink(query)) {
      e.preventDefault();
      openAdd(query.trim());
      query = '';
    }
  }
  async function pasteFromClipboard() {
    try {
      const text = (await navigator.clipboard.readText()).trim();
      if (looksLikeLink(text)) openAdd(text);
    } catch {
      /* clipboard not available */
    }
  }
  $effect(() => {
    if (selecting || addOpen) return;
    return keys.push('sources-paste', [
      { combo: 'Mod+V', run: () => void pasteFromClipboard(), label: 'Paste a link' },
    ]);
  });

  // ── Add-ons ───────────────────────────────────────────────────────────────────────────────────
  async function moveAddon(a: StremioAddon, to: number) {
    if (!addons) return;
    const order = addons.map((x) => x.key);
    const from = order.indexOf(a.key);
    if (from < 0 || to < 0 || to >= order.length || from === to) return;
    order.splice(to, 0, order.splice(from, 1)[0]!);
    addons = order.map((k) => addons!.find((x) => x.key === k)!);
    await mediaApi.reorderAddons(order);
  }
  async function toggleAddon(a: StremioAddon, enabled: boolean) {
    addons = addons?.map((x) => (x.key === a.key ? { ...x, enabled } : x)) ?? null;
    await mediaApi.setAddonEnabled(a.key, enabled);
  }
  let dragKey = $state<string | null>(null);
  function gripKey(e: KeyboardEvent, a: StremioAddon) {
    const i = addons?.findIndex((x) => x.key === a.key) ?? -1;
    const d = e.key === 'ArrowUp' ? -1 : e.key === 'ArrowDown' ? 1 : 0;
    if (!d) return;
    e.preventDefault();
    void moveAddon(a, i + d);
  }

  // ── Plugins ───────────────────────────────────────────────────────────────────────────────────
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
  async function saveTmdb(key: string | null) {
    await trackingApi.setTmdbKey(key);
    tmdbKey = '';
    await loadTmdb();
  }

  // ── Servers, settings ─────────────────────────────────────────────────────────────────────────
  let serverOpen = $state(false);
  let serverPrefill = $state<MediaServer | MediaShare | SuwayomiServer | null>(null);
  function openAddServer(prefill: MediaServer | MediaShare | SuwayomiServer | null = null) {
    signInDraft = null;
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
  let settingsFor = $state<MediaExtension | null>(null);
  let settingsOpen = $state(false);
  let mangaSettings = $state<{ id: string; name: string }>({ id: '', name: '' });
  let mangaSettingsOpen = $state(false);
  let novelSettingsFor = $state('');
  let novelSettingsOpen = $state(false);
  let editServer = $state<NovelOpdsServer | null>(null);
  let editServerOpen = $state(false);
  let sheetRow = $state<SourceRow | null>(null);
  let sheetOpen = $state(false);
  const openSheet = (r: SourceRow) => ((sheetRow = r), (sheetOpen = true));

  // ── Rows ──────────────────────────────────────────────────────────────────────────────────────
  function itemMenu(item: ManageItem, extra: MenuItem[] = [], all: ManageItem[] = [item]): MenuItem[] {
    return [
      ...extra,
      ...(extra.length ? [{ separator: true } as const] : []),
      { label: isSel(item.key) ? 'Deselect' : 'Select', icon: 'square-check', run: () => toggleSel(item) },
      { label: 'Remove…', icon: 'trash', danger: true, run: () => askRemove(all) },
    ];
  }
  const rowMenu = (r: SourceRow): MenuItem[] => [
    { label: 'Details', icon: 'info', run: () => openSheet(r) },
    ...choiceMenu(r),
    ...(r.item ? itemMenu(r.item, r.menu(), r.items) : r.menu()),
  ];
  /** Pin / Unpin and Hide from Browse / Show in Browse, for every kind (shared with iOS and Android, synced). */
  function choiceMenu(r: SourceRow): MenuItem[] {
    const keys = r.choiceKeys ?? [];
    if (!keys.length) return [];
    const pinned = rowPinned(r);
    const hidden = rowHidden(r);
    return [
      {
        label: pinned ? 'Unpin' : 'Pin',
        icon: pinned ? 'pin-off' : 'pin',
        run: () => sourcePrefs.setPinned(keys, !pinned, r.href ? [r.href] : []),
      },
      {
        label: hidden ? 'Show in Browse' : 'Hide from Browse',
        icon: hidden ? 'eye' : 'eye-off',
        run: () => sourcePrefs.setHidden(keys, !hidden),
      },
    ];
  }
  const rowPinned = (r: SourceRow) =>
    sourcePrefs.allPinned(r.choiceKeys ?? []) || sourcePrefs.isPinned(r.href);
  const rowHidden = (r: SourceRow) => sourcePrefs.allHidden(r.choiceKeys ?? []);
  function rowClick(e: MouseEvent, r: SourceRow) {
    if ((e.target as HTMLElement).closest('button, a, input, select, [role="switch"], label')) return;
    if (r.item && (selecting || e.metaKey || e.ctrlKey)) toggleSel(r.item);
    else openSheet(r);
  }
  const mark = (h: Health) => (h.tone === 'ok' ? '' : h.tone);

  // ── Header ────────────────────────────────────────────────────────────────────────────────────
  const installedCount = $derived(
    allRows.filter((r) => r.item?.type === 'source' || r.item?.type === 'addon').length,
  );
  const serverCount = $derived(
    (suwayomi?.length ?? 0) +
      (mediaServers?.length ?? 0) +
      (shares?.length ?? 0) +
      (opdsServers?.length ?? 0),
  );
  const repoCount = $derived(
    (mangaRepos?.length ?? 0) +
      (mediaRepos?.length ?? 0) +
      (plugins?.length ?? 0) +
      (novelRepos?.length ?? 0),
  );
  const subtitle = $derived(
    !loaded
      ? 'Loading…'
      : isWatch
        ? `${watchLabel} · ${streamSources} stream ${streamSources === 1 ? 'source' : 'sources'} · ${watchServers.length} ${watchServers.length === 1 ? 'server' : 'servers'}`
        : [
            `${installedCount} installed`,
            `${serverCount} ${serverCount === 1 ? 'server' : 'servers'}`,
            `${repoCount} ${repoCount === 1 ? 'repo' : 'repos'}`,
            healthSummary(tabRows),
          ]
            .filter(Boolean)
            .join(' · '),
  );
  $effect(() => {
    if (!mangaExts || !mediaExts || !addons || !suwayomi || !mediaServers || !shares) return;
    sourceSummary.set(
      sourceTotals(
        [...mangaExts, ...mediaExts],
        addons.length,
        (suwayomi?.length ?? 0) + (mediaServers?.length ?? 0) + (shares?.length ?? 0),
      ),
    );
  });
  function moreMenu(e: MouseEvent) {
    openMenu(e, [
      {
        label: sourcePrefs.showPinned ? 'Hide Pinned section' : 'Show Pinned section',
        icon: 'pin',
        run: () => sourcePrefs.setShow('pinned', !sourcePrefs.showPinned),
      },
      {
        label: sourcePrefs.showLast ? 'Hide Last used section' : 'Show Last used section',
        icon: 'history',
        run: () => sourcePrefs.setShow('last', !sourcePrefs.showLast),
      },
      { label: 'Source health', icon: 'shield', run: () => void goto('/sources/health') },
      { label: 'Migration', icon: 'retry', run: () => void goto('/migrate') },
      { label: 'Select', icon: 'square-check', run: () => (selecting = true) },
    ]);
  }
  async function refreshAll() {
    refreshing = true;
    await loadAll(true);
    refreshing = false;
  }

  const chips = $derived<{ value: ManageTab; label: string; dot: string }[]>([
    { value: 'all', label: 'All', dot: 'transparent' },
    ...kindModes.map((m) => ({ value: m.id as ManageTab, label: m.label, dot: `var(--mode-${m.id})` })),
    ...(novelsOn
      ? [
          { value: 'novels' as ManageTab, label: 'Books', dot: 'var(--mode-novels)' },
          { value: 'books' as ManageTab, label: 'Books', dot: 'var(--sys-blue)' },
        ]
      : []),
  ]);
  let chipButtons: HTMLButtonElement[] = $state([]);
  function chipKey(e: KeyboardEvent) {
    const d = e.key === 'ArrowRight' ? 1 : e.key === 'ArrowLeft' ? -1 : 0;
    if (!d) return;
    e.preventDefault();
    const i = chips.findIndex((t) => t.value === kind);
    const next = (i + d + chips.length) % chips.length;
    kind = chips[next]!.value;
    chipButtons[next]?.focus();
  }
</script>

{#snippet check(item: ManageItem | null)}
  {#if selecting && item}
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
  {:else if selecting}
    <span class="check placeholder"></span>
  {/if}
{/snippet}

{#snippet icon(r: SourceRow, size: number)}
  {#if r.glyph}
    <IconSquare icon={r.glyph.icon} color={r.glyph.color} {size} />
  {:else}
    <SourceIcon src={r.iconUrl} name={r.name} local={r.local} {size} />
  {/if}
{/snippet}

{#snippet status(r: SourceRow)}
  <span class="status {mark(r.health)}">
    <span class="hdot {r.health.tone}"></span>
    <span class="hlabel">{r.health.label}</span>
    {#if r.health.detail || r.meta}<span class="hmeta">· {r.health.detail ?? r.meta}</span>{/if}
  </span>
{/snippet}

{#snippet moreButton(r: SourceRow)}
  {#if !selecting}
    <button
      type="button"
      class="dots"
      aria-label="Options for {r.name}"
      onclick={(e) => openMenu(e, rowMenu(r))}
    >
      <Icon name="more" size={16} />
    </button>
  {/if}
{/snippet}

{#snippet installedRow(r: SourceRow, trail: boolean = false)}
  <!-- svelte-ignore a11y_no_static_element_interactions, a11y_click_events_have_key_events -->
  <div
    class="row"
    class:sel={r.item ? isSel(r.item.key) : false}
    class:off={r.toggle ? !r.toggle.on : false}
    use:contextMenu={() => rowMenu(r)}
    onclick={(e) => rowClick(e, r)}
  >
    {@render check(r.item)}
    {#if r.toggle && !selecting && !q}
      {@const a = addons?.find((x) => x.key === r.item?.id)}
      {#if a}
        <button
          type="button"
          class="grip"
          draggable="true"
          aria-label="Move {r.name}: drag, or use the arrow keys"
          ondragstart={() => (dragKey = a.key)}
          ondragend={() => (dragKey = null)}
          onkeydown={(e) => gripKey(e, a)}
        >
          <Icon name="grip" size={14} />
        </button>
      {/if}
    {/if}
    {@render icon(r, trail ? 36 : 38)}
    <span class="main">
      <span class="name">
        {r.name}
        {#if !trail}<span class="tagc">{r.tag}</span>{/if}
      </span>
      {@render status(r)}
    </span>
    {#if r.language && !selecting}
      <LanguageSwitch
        name={r.name}
        current={r.language.current}
        languages={r.language.languages}
        onpick={(l) => sourceLanguages.remember(r.language!.key, l)}
      />
    {/if}
    {#if r.toggle}
      {#if !selecting}
        <Toggle
          label="Enabled"
          checked={r.toggle.on}
          disabled={r.toggle.disabled}
          onchange={(v) => r.toggle?.set(v)}
        />
      {/if}
    {/if}
    {#if !selecting && r.health.actionLabel && r.fix}
      <button
        type="button"
        class="act"
        class:primary={r.health.action === 'update'}
        disabled={r.busy}
        onclick={() => void r.fix?.()}
      >
        {r.busy ? '…' : r.health.actionLabel}
      </button>
    {/if}
    {@render moreButton(r)}
  </div>
{/snippet}

{#snippet availableRow(i: AvailableItem)}
  <div class="row avail">
    <SourceIcon src={i.iconUrl} name={i.name} size={34} />
    <span class="main">
      <span class="name">{i.name}<span class="tagc">{KIND_TAG[i.kind]}</span></span>
      <span class="sub">{i.meta}</span>
    </span>
    <button type="button" class="get" disabled={busy[i.id]} onclick={() => void get(i)}>
      {busy[i.id] ? '…' : 'Get'}
    </button>
  </div>
{/snippet}

{#snippet skeleton()}
  <div class="list">
    {#each [0, 1, 2] as i (i)}<div class="row"><Skeleton width="50%" /></div>{/each}
  </div>
{/snippet}

{#snippet getMoreCard(title: string)}
  <div class="blk">
    <div class="bh">
      <h2>{title}</h2>
      <button type="button" class="langs" onclick={languageMenu} aria-label="Languages: {langSummary}">
        {langSummary}
        <Icon name="chevron-down" size={12} stroke={2.4} />
      </button>
    </div>
    {#if !loaded}
      {@render skeleton()}
    {:else}
      <div class="list">
        {#each getMore as i (i.id)}{@render availableRow(i)}{/each}
        {#if !getMore.length}
          <div class="row">
            <span class="sub">
              {q
                ? `Nothing available matches “${q}”.`
                : repoCount
                  ? notInstalled.length
                    ? 'Nothing in your languages. Open the whole list for the rest.'
                    : 'Everything from your repos is installed.'
                  : 'Paste a repo link above to see what you can install.'}
            </span>
          </div>
        {/if}
        {#if getMoreTotal}
          <button type="button" class="foot" onclick={openBigAll}>
            <span>Browse all {getMoreTotal}, grouped by language</span><Icon name="forward" size={14} />
          </button>
        {/if}
      </div>
    {/if}
  </div>
{/snippet}

{#snippet origin()}
  {#if origins.length}
    <div class="blk">
      <h2 class="hh">Where they come from</h2>
      <div class="list">
        {#each origins as o (o.id)}
          <button
            type="button"
            class="orow"
            aria-expanded={!!originOpen[o.id]}
            onclick={() => (originOpen = { ...originOpen, [o.id]: !originOpen[o.id] })}
          >
            <span class="main">
              <span class="name">{o.name}</span>
              <span class="sub">{o.meta}</span>
            </span>
            <span class="count">{o.count} <Icon name="forward" size={13} /></span>
          </button>
          {#if originOpen[o.id]}
            <div class="nest">
              {#if o.id === 'repos'}
                {#each originRepos as r (r.item.key)}
                  <!-- svelte-ignore a11y_no_static_element_interactions, a11y_click_events_have_key_events -->
                  <div
                    class="row sm"
                    class:sel={isSel(r.item.key)}
                    use:contextMenu={() =>
                      itemMenu(r.item, [
                        ...(r.domain !== 'plugin'
                          ? [
                              {
                                label: 'Open its sources',
                                icon: 'forward',
                                run: () =>
                                  r.domain === 'serverRepo' ? openServerRepo(r) : openBigRepo(r.url),
                              } as MenuItem,
                            ]
                          : []),
                        ...(repoCheck(r)
                          ? [
                              {
                                label: 'Pass the check',
                                icon: 'shield',
                                run: () => void passRepoCheck(repoCheck(r)!),
                              } as MenuItem,
                            ]
                          : []),
                        { label: 'Copy address', icon: 'copy', run: () => copy(r.url) },
                      ])}
                    onclick={(e) => {
                      if ((e.target as HTMLElement).closest('button')) return;
                      if (selecting) toggleSel(r.item);
                      else if (r.domain === 'serverRepo') openServerRepo(r);
                      else if (r.domain !== 'plugin') openBigRepo(r.url);
                    }}
                  >
                    {@render check(r.item)}
                    <span class="main">
                      <span class="name">
                        {r.name}
                        {#if r.domain === 'serverRepo'}<span class="tagc">Yorin server</span>{/if}
                      </span>
                      <span class="sub" class:warnText={!!repoCheck(r)} title={r.url}>{repoStats(r)}</span>
                    </span>
                    {#if !selecting && repoCheck(r)}
                      <Button size="sm" variant="secondary" onclick={() => void passRepoCheck(repoCheck(r)!)}>
                        Pass the check
                      </Button>
                    {/if}
                    {#if !selecting}
                      <button
                        type="button"
                        class="dots"
                        aria-label="Options for {r.name}"
                        onclick={(e) =>
                          openMenu(
                            e,
                            itemMenu(r.item, [
                              ...(repoCheck(r)
                                ? [
                                    {
                                      label: 'Pass the check',
                                      icon: 'shield',
                                      run: () => void passRepoCheck(repoCheck(r)!),
                                    } as MenuItem,
                                  ]
                                : []),
                              { label: 'Copy address', icon: 'copy', run: () => copy(r.url) },
                            ]),
                          )}
                      >
                        <Icon name="more" size={16} />
                      </button>
                    {/if}
                  </div>
                {:else}
                  {#if !pausedServer}
                    <div class="row sm">
                      <span class="sub">No repos yet. Paste a repo link in the box above.</span>
                    </div>
                  {/if}
                {/each}
                {#if pausedServer}
                  <div class="row sm">
                    <span class="main">
                      <span class="name">Yorin server repositories</span>
                      <span class="sub">Paused: the Yorin server is off</span>
                    </span>
                    <Button size="sm" onclick={() => void goto('/settings/server')}>
                      Turn on Yorin server
                    </Button>
                  </div>
                {/if}
              {:else if o.id === 'addons'}
                {#each addons ?? [] as a (a.key)}
                  <div class="row sm">
                    <span class="main">
                      <span class="name">{a.name}</span><span class="sub">
                        {a.builtIn ? 'Built in' : a.host}
                      </span>
                    </span>
                  </div>
                {/each}
              {:else if o.id === 'servers'}
                {#each originServers as s (s.key)}
                  <button type="button" class="row sm linkrow" onclick={() => openSheet(s)}>
                    <span class="main">
                      <span class="name">{s.name}</span><span class="sub">{s.meta}</span>
                    </span>
                  </button>
                {/each}
              {:else}
                <div class="row sm">
                  <span class="main"><span class="name">Show every language</span></span>
                  <Toggle
                    label="Show every language"
                    checked={sourceLanguages.showEvery}
                    onchange={(v) => sourceLanguages.setShowEvery(v)}
                  />
                </div>
                <div class="langchips">
                  {#each langOptions as [l] (l)}
                    <button
                      type="button"
                      class="chip"
                      class:on={sourceLanguages.has(l)}
                      aria-pressed={sourceLanguages.has(l)}
                      onclick={() => sourceLanguages.toggle(l)}
                    >
                      {langLabel(l)}
                    </button>
                  {/each}
                </div>
              {/if}
            </div>
          {/if}
        {/each}
      </div>
    </div>
  {/if}
{/snippet}

{#snippet pluginRepoRows(repos: PluginRepo[])}
  {#each repos as r (r.url)}
    <div class="nest">
      <div class="row sm head">
        <span class="main">
          <span class="name">{r.name}</span>
          <span class="sub">
            {[r.host, r.version ? `v${r.version}` : null, `${r.providers.length} providers`]
              .filter(Boolean)
              .join(' · ')}
          </span>
        </span>
        <IconButton
          icon="refresh"
          label="Update {r.name}"
          class={busy[`plugin:${r.url}`] ? 'spinning' : ''}
          onclick={() => void updatePlugins(r)}
        />
        <IconButton icon="trash" label="Remove {r.name}" onclick={() => askRemove([pluginRepoItem(r)])} />
      </div>
      {#each r.providers.filter((p) => matches(q, p.name) || matches(q, r.name)) as p (p.id)}
        <div class="row sm nested">
          <SourceIcon src={p.logo} name={p.name} size={28} />
          <span class="main">
            <span class="name">{p.name}</span>
            <span class="sub" class:warnText={p.offByRepository || p.unsupported || !p.ready}>
              {p.offByRepository
                ? 'Turned off by the repository'
                : p.unsupported
                  ? 'Not available on desktop'
                  : !p.ready
                    ? (p.error ?? 'Not downloaded')
                    : [
                        p.types.map((t) => (t === 'tv' ? 'TV' : 'Movies')).join(' & '),
                        p.version ? `v${p.version}` : null,
                      ]
                        .filter(Boolean)
                        .join(' · ')}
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
    </div>
  {/each}
{/snippet}

{#if big}
  <div class="bigwrap">
    <BigRepo
      title={big.title}
      subtitle={big.subtitle}
      items={big.items}
      onback={() => (big = null)}
      oninstalled={() => void loadAll()}
    />
  </div>
{:else}
  <Page title="Sources" {subtitle}>
    {#snippet actions()}
      {#if selecting}
        <Button variant="ghost" onclick={selectAllShown}>
          {allShownSelected ? 'Select none' : 'Select all'}
        </Button>
        <Button variant="secondary" onclick={clearSel}>Done</Button>
      {:else}
        <IconButton
          icon="refresh"
          label="Check for updates"
          class={refreshing ? 'spinning' : ''}
          disabled={refreshing}
          onclick={() => void refreshAll()}
        />
        <IconButton icon="more" label="More: Migration, Select" onclick={moreMenu} />
        <Button variant="mode" icon="plus" onclick={() => openAdd('')}>Add</Button>
      {/if}
    {/snippet}

    {#if loaded}
      <p class="showing">
        Showing {sourceLanguages.showEvery ? 'every language' : langSummary} ·
        <button type="button" class="linkbtn" onclick={languageMenu}>Source languages</button>
      </p>
    {/if}

    <div class="toolbar">
      <div class="chips" role="tablist" aria-label="Kind" tabindex="-1" onkeydown={chipKey}>
        {#each chips as t, i (t.value)}
          <button
            bind:this={chipButtons[i]}
            type="button"
            role="tab"
            class="chip"
            class:on={kind === t.value}
            aria-selected={kind === t.value}
            tabindex={kind === t.value ? 0 : -1}
            style:--tab-c={t.value === 'all' ? 'var(--color-text)' : t.dot}
            onclick={() => (kind = t.value)}
          >
            {#if t.value !== 'all'}<span class="cdot"></span>{/if}
            {t.label}
            {#if loaded}<span class="tn tabular">{tabCount(t.value)}</span>{/if}
          </button>
        {/each}
      </div>
      <label class="field">
        <Icon name="search" size={16} stroke={2.2} />
        <input
          bind:value={query}
          type="text"
          placeholder={isWatch
            ? 'Search, or paste an add-on, repo or server link'
            : 'Search, or paste any link: repo, add-on, plugin list, server'}
          aria-label="Search, or paste any link"
          spellcheck="false"
          onpaste={fieldPaste}
          onkeydown={fieldKey}
        />
        {#if !query}<Kbd combo="Mod+V" />{/if}
      </label>
    </div>

    {#if loadError}
      <EmptyState icon="alert" title="Couldn't load the sources" message={loadError}>
        {#snippet actions()}<Button variant="primary" onclick={() => loadAll(true)}>
            Try again
          </Button>{/snippet}
      </EmptyState>
    {:else if loaded && !allRows.length && !repoCount && !q}
      <div class="first">
        <h2>Add your first source</h2>
        <p>Sources come from repos you add. Yorin has none built in.</p>
        <div class="ways">
          <button
            type="button"
            class="way"
            disabled={!accountSetup.line}
            onclick={() => accountSetup.value?.review()}
          >
            <Icon name="refresh" size={20} />
            <strong>Copy from your other devices</strong>
            <span>{accountSetup.line ?? 'Sign in to copy your setup'}</span>
          </button>
          <button type="button" class="way" onclick={() => openAdd('')}>
            <Icon name="link" size={20} />
            <strong>Paste a link</strong>
            <span>A repo, add-on, plugin list or server</span>
          </button>
          <button type="button" class="way" onclick={() => void openLink('https://yorin.app/sources')}>
            <Icon name="external" size={20} />
            <strong>Where to find sources</strong>
            <span>yorin.app</span>
          </button>
        </div>
      </div>
    {:else}
      {#if (accountSetup.line || updateRows.length) && !selecting}
        <div class="cards">
          {#if accountSetup.line}
            <div class="card acct">
              <span class="ring"><Icon name="refresh" size={16} stroke={2.2} /></span>
              <div class="grow"><strong>From your account</strong><span>{accountSetup.line}</span></div>
              <button type="button" class="linkbtn" onclick={() => accountSetup.value?.review()}>
                Review
              </button>
            </div>
          {/if}
          {#if updateRows.length}
            <div class="card banner" role="status">
              <Icon name="download" size={20} stroke={2.2} />
              <div class="grow">
                <strong>
                  {updateRows.length === 1
                    ? `${updateRows[0]!.name} has an update`
                    : `${updateRows.length} sources have updates`}
                </strong>
              </div>
              <Button variant="mode" size="sm" onclick={() => void updateAll()}>
                {updateRows.length === 1 ? 'Update' : 'Update all'}
              </Button>
            </div>
          {/if}
        </div>
      {/if}

      {#if kind === 'anime' || kind === 'movies'}
        <SourceTiles {addons} mode={kind} />
      {/if}

      {#if isWatch}
        <div class="how">
          <div class="step">
            <span class="s find">1 · FIND</span><strong>Catalogs</strong><span>
              Built-in discovery{catalogAddons
                ? ` and ${catalogAddons} ${catalogAddons === 1 ? 'add-on' : 'add-ons'}`
                : ''}
            </span>
          </div>
          <div class="step">
            <span class="s stream">2 · STREAM</span><strong>
              {streamSources} stream {streamSources === 1 ? 'source' : 'sources'}
            </strong><span>Add-ons, providers, plugins</span>
          </div>
          <div class="step">
            <span class="s boost">3 · BOOST</span><strong>TorBox</strong><span>
              {torboxOn ? 'Cached streams start faster' : 'Not connected'}
            </span>
          </div>
          <div class="order">
            <span class="sub">Stream order</span>
            <strong>Quality first, then your languages</strong>
            <button type="button" class="linkbtn" onclick={() => void goto('/settings/player#torrents')}>
              Change
            </button>
          </div>
        </div>
      {/if}

      <div class="cols">
        {#if isWatch}
          <section class="stack">
            <div class="blk">
              <div class="bh">
                <h2>Add-ons <span class="n">{watchAddons.length + watchSources.length}</span></h2>
                <span class="hint">Drag to set the order · Stremio-compatible</span>
              </div>
              {#if !addons}
                {@render skeleton()}
              {:else}
                <div class="list">
                  {#each watchAddons as r (r.key)}
                    {@const idx = addons.findIndex((x) => x.key === r.item?.id)}
                    <!-- svelte-ignore a11y_no_static_element_interactions -->
                    <div
                      class="dz"
                      class:dragging={dragKey === r.item?.id}
                      ondragover={(e) => dragKey && e.preventDefault()}
                      ondrop={(e) => {
                        e.preventDefault();
                        const a = addons?.find((x) => x.key === dragKey);
                        if (a) void moveAddon(a, idx);
                        dragKey = null;
                      }}
                    >
                      {@render installedRow(r, true)}
                    </div>
                  {:else}
                    {#if !watchSources.length}
                      <div class="row">
                        <span class="sub">
                          {q
                            ? `No add-on matches “${q}”.`
                            : 'No add-ons yet. Paste an add-on link in the box above.'}
                        </span>
                      </div>
                    {/if}
                  {/each}
                  {#each watchSources as r (r.key)}{@render installedRow(r, true)}{/each}
                </div>
                <p class="note">
                  Streams are listed in this order, web and debrid streams before torrents. Torrent results
                  stay hidden unless torrent streaming is on.
                </p>
              {/if}
            </div>

            <div class="blk">
              <div class="bh">
                <h2>Providers and plugins <span class="n">{providerCount}</span></h2>
                <span class="hint">Nuvio, SkyStream</span>
              </div>
              <div class="list">
                {#each providerFolds as f (f.format)}
                  <button
                    type="button"
                    class="orow"
                    aria-expanded={!!expanded[f.format]}
                    onclick={() => (expanded = { ...expanded, [f.format]: !expanded[f.format] })}
                  >
                    <span class="gl">
                      <IconSquare icon="wand" color={f.format === 'nuvio' ? 'brown' : 'teal'} size={36} />
                    </span>
                    <span class="main">
                      <span class="name">
                        {f.format === 'nuvio' ? 'Nuvio providers' : 'SkyStream plugins'}
                      </span>
                      <span class="status">
                        <span class="hdot ok"></span>
                        <span class="hlabel">{f.working} working</span>
                        <span class="hmeta">· from {f.repos.map((r) => r.name).join(', ')}</span>
                      </span>
                    </span>
                    <span class="count">{f.providers.length} <Icon name="forward" size={13} /></span>
                  </button>
                  {#if expanded[f.format]}{@render pluginRepoRows(f.repos)}{/if}
                {:else}
                  <div class="row">
                    <span class="sub">
                      {q
                        ? `No plugin matches “${q}”.`
                        : 'Plugins find extra streams. Paste a Nuvio or SkyStream repo link in the box above.'}
                    </span>
                  </div>
                {/each}
                <div class="row">
                  <span class="main">
                    <span class="name">TMDB API key</span><span class="sub">
                      {tmdbSet ? 'Saved in the keychain' : 'Providers look titles up with your own key'}
                    </span>
                  </span>
                  {#if tmdbSet}
                    <Button size="sm" variant="ghost" onclick={() => void saveTmdb(null)}>Remove</Button>
                  {:else}
                    <input
                      class="key"
                      placeholder="Paste key"
                      aria-label="TMDB API key"
                      bind:value={tmdbKey}
                    />
                    <Button
                      size="sm"
                      disabled={!tmdbKey.trim()}
                      onclick={() => void saveTmdb(tmdbKey.trim())}
                    >
                      Save
                    </Button>
                  {/if}
                </div>
              </div>
              <p class="note">
                Plugins are third-party code from the repository's author. They run in a sandbox, and their
                streams are listed like add-on streams.
              </p>
            </div>

            <div class="blk">
              <div class="bh">
                <h2>Your servers <span class="n">{watchServers.length}</span></h2>
                <span class="hint">Jellyfin, Emby, WebDAV</span>
              </div>
              <div class="list">
                {#each watchServers.filter( (r) => matches(q, r.name, r.meta) ) as r (r.key)}{@render installedRow(
                    r,
                    true,
                  )}{:else}
                  <button type="button" class="row addrow" onclick={() => openAddServer()}>
                    <span class="gl"><IconSquare icon="plus" color="gray" size={36} /></span>
                    <span class="main">
                      <span class="name">Watch from your own server</span><span class="sub">
                        Sign in to Jellyfin or Emby, or add a WebDAV shared folder
                      </span>
                    </span>
                  </button>
                {/each}
              </div>
            </div>
          </section>

          <section class="stack">
            {@render getMoreCard(`Get more for ${watchLabel}`)}
            <div class="blk">
              <h2 class="hh">Faster streams</h2>
              <a class="list tor" href="/settings/player#torrents">
                <span class="gl"><IconSquare icon="rocket" color="teal" size={36} /></span>
                <span class="main">
                  <span class="name">TorBox</span>
                  <span class="sub">
                    {torboxOn ? 'Connected · the key stays on this computer' : 'Not connected'} · torrents {downloads
                      .prefs.torrent.enabled
                      ? 'on'
                      : 'off'}
                  </span>
                </span>
                <Icon name="forward" size={14} />
              </a>
            </div>
            {@render origin()}
          </section>
        {:else}
          <section class="blk">
            <div class="bh">
              <h2>Installed <span class="n">{tabRows.length}</span></h2>
              <span class="hint">By repository</span>
            </div>
            {#if !loaded}
              {@render skeleton()}
            {:else}
              <div class="list">
                {#if lastUsedRow}
                  <div class="ghead static">
                    <span class="gname">Last used</span>
                    <button type="button" class="hide" onclick={() => sourcePrefs.setShow('last', false)}>
                      Hide
                    </button>
                  </div>
                  {@render installedRow(lastUsedRow)}
                {/if}
                {#if pinnedRows.length}
                  <div class="ghead static">
                    <span class="gname">Pinned</span>
                    <button type="button" class="hide" onclick={() => sourcePrefs.setShow('pinned', false)}>
                      Hide
                    </button>
                  </div>
                  {#each pinnedRows as r (r.key)}{@render installedRow(r)}{/each}
                {/if}
                {#each groupedRows as g (g.id)}
                  {@const open = isGroupExpanded(g.rows.length, !!q, !!flipped[g.id])}
                  <button
                    type="button"
                    class="ghead"
                    aria-expanded={open}
                    onclick={() => (flipped = { ...flipped, [g.id]: !flipped[g.id] })}
                  >
                    <Icon name={open ? 'chevron-down' : 'forward'} size={12} stroke={2.4} />
                    <span class="gname">{g.title}</span>
                    <span class="gcount">{g.rows.length}</span>
                  </button>
                  {#if open}
                    {#each g.rows as gr (gr.row.key)}{@render installedRow(gr.row)}{/each}
                  {/if}
                {/each}
                {#each otherRows as r (r.key)}{@render installedRow(r)}{/each}
                {#if !groupedRows.length && !otherRows.length}
                  <div class="row">
                    <span class="sub">
                      {q
                        ? `Nothing installed matches “${q}”.`
                        : 'Nothing installed here yet. Get some from the list, or paste a link.'}
                    </span>
                  </div>
                {/if}
              </div>
            {/if}
          </section>

          <section class="stack">
            {#if kind !== 'books'}{@render getMoreCard('Get more')}{/if}
            {@render origin()}
          </section>
        {/if}
      </div>
    {/if}
  </Page>
{/if}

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
<SourceSheet
  bind:open={sheetOpen}
  row={sheetRow}
  onremove={(r) => r.item && askRemove(r.items ?? [r.item])}
/>
<AddDialog
  bind:open={addOpen}
  link={addLink}
  onchanged={() => loadAll()}
  onbig={(url) => queueMicrotask(() => openBigRepo(url))}
/>
<SourceSettingsSheet bind:open={settingsOpen} source={settingsFor} />
<MangaSettingsSheet bind:open={mangaSettingsOpen} sourceId={mangaSettings.id} name={mangaSettings.name} />
<NovelSettingsSheet
  bind:open={novelSettingsOpen}
  sourceId={novelSettingsFor}
  onchanged={() => void loadNovels()}
/>
<AddOpdsServerSheet bind:open={editServerOpen} server={editServer} onsaved={() => void loadNovels()} />
<AddOpdsServerSheet
  bind:open={signInOpdsOpen}
  draft={signInDraft}
  onsaved={() => {
    void loadNovels();
    signedIn();
  }}
/>
<AddServerSheet
  bind:open={serverOpen}
  kind="jellyfin"
  prefill={serverPrefill}
  draft={serverPrefill ? null : signInDraft}
  onadded={() => {
    void Promise.all([loadServers(), loadManga()]).then(loadCounts);
    signedIn();
  }}
/>

<style>
  .toolbar {
    display: flex;
    align-items: center;
    flex-wrap: wrap;
    gap: 12px;
    margin-top: -6px;
  }
  .showing {
    font-size: 13px;
    color: var(--color-text-2);
    text-align: right;
    margin: -4px 0;
  }
  .chips {
    display: flex;
    flex-wrap: wrap;
    gap: 6px;
  }
  .chip {
    display: inline-flex;
    align-items: center;
    gap: 6px;
    height: 32px;
    padding: 0 12px;
    border: 1px solid transparent;
    border-radius: var(--radius-pill);
    background: var(--color-fill);
    color: var(--color-text);
    font-size: 13px;
    font-weight: 600;
    transition:
      background var(--dur-base) var(--ease-out),
      border-color var(--dur-base),
      transform var(--dur-lift) var(--ease-lift);
  }
  .chip:hover {
    background: var(--color-fill-2);
  }
  .chip:active {
    transform: scale(0.97);
  }
  .chip.on {
    background: var(--color-card);
    border-color: color-mix(in srgb, var(--tab-c) 55%, var(--color-separator));
  }
  .cdot {
    width: 7px;
    height: 7px;
    border-radius: 50%;
    background: var(--tab-c);
    flex: none;
  }
  .tn {
    opacity: 0.55;
    font-weight: 600;
  }
  .field {
    flex: 1;
    min-width: 280px;
    height: 42px;
    display: flex;
    align-items: center;
    gap: 8px;
    padding: 0 8px 0 12px;
    border-radius: 12px;
    background: var(--color-card);
    box-shadow: inset 0 0 0 1px var(--color-separator);
    color: var(--color-text-3);
    transition: box-shadow var(--dur-fast);
  }
  .field:focus-within {
    box-shadow: 0 0 0 2px var(--color-focus);
  }
  .field input {
    flex: 1;
    min-width: 0;
    border: none;
    background: none;
    font-size: 14px;
    color: var(--color-text);
  }
  .cards {
    display: grid;
    grid-template-columns: repeat(auto-fit, minmax(300px, 1fr));
    gap: 12px;
  }
  .card {
    display: flex;
    align-items: center;
    gap: 12px;
    padding: 14px 16px;
    border-radius: var(--radius-lg);
    background: var(--color-card);
  }
  .card .grow {
    flex: 1;
    display: flex;
    flex-direction: column;
    font-size: 14px;
  }
  .card .grow span {
    font-size: 12px;
    color: var(--color-text-2);
  }
  .ring {
    width: 34px;
    height: 34px;
    flex: none;
    display: grid;
    place-items: center;
    border-radius: 50%;
    background: color-mix(in srgb, var(--mode-accent) 14%, transparent);
    color: var(--mode-accent);
  }
  .banner {
    background: color-mix(in srgb, var(--mode-accent) 12%, var(--color-card));
    box-shadow: inset 0 0 0 1px color-mix(in srgb, var(--mode-accent) 28%, transparent);
    color: var(--mode-accent);
    animation: yorin-fade-up var(--dur-page) var(--ease-out);
  }
  .banner .grow {
    color: var(--color-text);
  }
  .linkbtn {
    border: none;
    background: none;
    padding: 0;
    color: var(--mode-accent);
    font-size: 13px;
    font-weight: 600;
  }
  .linkbtn:hover {
    text-decoration: underline;
  }
  .cols {
    display: grid;
    grid-template-columns: minmax(0, 1.45fr) minmax(0, 1fr);
    gap: 20px;
    align-items: start;
    padding-bottom: 72px;
  }
  @media (max-width: 1100px) {
    .cols {
      grid-template-columns: minmax(0, 1fr);
    }
  }
  .stack {
    display: flex;
    flex-direction: column;
    gap: 16px;
    min-width: 0;
  }
  .blk {
    display: flex;
    flex-direction: column;
    gap: 10px;
    min-width: 0;
  }
  .bh {
    display: flex;
    align-items: baseline;
    justify-content: space-between;
    gap: 12px;
    padding: 4px 4px 0;
  }
  h2 {
    font-size: 18px;
    font-weight: 800;
    letter-spacing: -0.01em;
  }
  .hh {
    padding: 4px 4px 0;
  }
  .n {
    font-size: 13px;
    font-weight: 600;
    color: var(--color-text-3);
  }
  .hint {
    font-size: 12px;
    color: var(--color-text-2);
  }
  .langs {
    display: inline-flex;
    align-items: center;
    gap: 6px;
    height: 28px;
    padding: 0 10px;
    border: none;
    border-radius: var(--radius-pill);
    background: var(--color-fill);
    color: var(--color-text);
    font-size: 12px;
    font-weight: 600;
  }
  .langs:hover {
    background: var(--color-fill-2);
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
    min-height: 60px;
    padding: 10px 14px;
    border-bottom: 1px solid var(--color-hairline);
    content-visibility: auto;
    contain-intrinsic-size: auto 60px;
    transition: background var(--dur-fast);
  }
  .row:last-child {
    border-bottom: none;
  }
  .row:not(.avail):not(.nested):hover {
    background: var(--color-hover);
  }
  .row.sel {
    background: color-mix(in srgb, var(--mode-accent) 10%, transparent);
  }
  .row.off .main {
    opacity: 0.6;
  }
  .row.sm {
    min-height: 48px;
    padding: 6px 14px 6px 22px;
  }
  .row.nested {
    padding-left: 44px;
    background: color-mix(in srgb, var(--color-fill) 40%, transparent);
  }
  .row.head {
    background: color-mix(in srgb, var(--color-fill) 30%, transparent);
  }
  .nest {
    background: color-mix(in srgb, var(--color-fill) 30%, transparent);
    border-bottom: 1px solid var(--color-hairline);
  }
  .nest .row:last-child {
    border-bottom: none;
  }
  .linkrow,
  .addrow {
    width: 100%;
    border: none;
    background: none;
    font: inherit;
    color: inherit;
    text-align: left;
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
    font-size: 14.5px;
    font-weight: 700;
  }
  .sub {
    font-size: 12.5px;
    color: var(--color-text-2);
    white-space: nowrap;
    overflow: hidden;
    text-overflow: ellipsis;
  }
  .tagc {
    padding: 2px 6px;
    border-radius: 6px;
    background: var(--color-fill);
    color: var(--color-text-2);
    font-size: 10px;
    font-weight: 700;
    letter-spacing: 0.04em;
    white-space: nowrap;
  }
  .status {
    display: flex;
    align-items: center;
    gap: 6px;
    margin-top: 2px;
    font-size: 12px;
    color: var(--color-text-2);
    min-width: 0;
  }
  .hmeta {
    white-space: nowrap;
    overflow: hidden;
    text-overflow: ellipsis;
  }
  .hlabel {
    flex: none;
    font-weight: 500;
  }
  .status.info .hlabel {
    color: var(--mode-accent);
    font-weight: 700;
  }
  .status.warn .hlabel {
    color: var(--sys-orange);
    font-weight: 700;
  }
  .status.bad .hlabel {
    color: var(--sys-red);
    font-weight: 700;
  }
  .hdot {
    width: 8px;
    height: 8px;
    border-radius: 50%;
    flex: none;
    background: var(--sys-green);
  }
  .hdot.warn {
    background: var(--sys-orange);
  }
  .hdot.bad {
    background: var(--sys-red);
  }
  .hdot.info {
    background: var(--mode-accent);
  }
  .act,
  .get {
    height: 30px;
    padding: 0 12px;
    border: none;
    border-radius: 15px;
    background: var(--color-fill);
    color: var(--color-text);
    font-size: 12px;
    font-weight: 700;
    white-space: nowrap;
  }
  .act.primary {
    background: var(--mode-accent);
    color: var(--mode-on, #fff);
  }
  .get {
    padding: 0 14px;
    background: color-mix(in srgb, var(--mode-accent) 14%, transparent);
    color: var(--mode-accent);
  }
  .act:hover,
  .get:hover {
    filter: brightness(1.06);
  }
  .act:disabled,
  .get:disabled {
    opacity: 0.6;
  }
  .dots {
    width: 30px;
    height: 30px;
    flex: none;
    display: grid;
    place-items: center;
    border: none;
    border-radius: 15px;
    background: var(--color-fill);
    color: var(--color-text);
  }
  .dots:hover {
    background: var(--color-fill-2);
  }
  .ghead {
    border: 0;
    border-bottom: 1px solid var(--color-separator);
    outline-offset: -2px;
    display: flex;
    align-items: center;
    gap: var(--space-2);
    width: 100%;
    padding: var(--space-2) var(--space-4);
    background: var(--color-bg-raised);
    color: var(--color-text-2);
    font-weight: 600;
    text-align: left;
  }
  .ghead:hover {
    color: var(--color-text);
  }
  .ghead.static {
    cursor: default;
  }
  .hide {
    background: transparent;
    border: 0;
    color: var(--color-text-3);
    font-size: 12px;
  }
  .hide:hover {
    color: var(--color-text);
  }
  .gname {
    flex: 1;
  }
  .gcount {
    font-variant-numeric: tabular-nums;
    opacity: 0.7;
  }
  .foot {
    display: flex;
    justify-content: space-between;
    align-items: center;
    width: 100%;
    padding: 12px 14px;
    border: none;
    background: none;
    color: var(--color-text-2);
    font: inherit;
    font-size: 13px;
    text-align: left;
  }
  .foot:hover {
    background: var(--color-hover);
    color: var(--color-text);
  }
  .orow {
    display: flex;
    align-items: center;
    gap: 12px;
    width: 100%;
    padding: 12px 14px;
    border: none;
    border-bottom: 1px solid var(--color-hairline);
    background: none;
    color: inherit;
    font: inherit;
    text-align: left;
  }
  .orow:hover {
    background: var(--color-hover);
  }
  .orow .name {
    font-size: 14px;
  }
  .orow .sub {
    margin-top: 1px;
  }
  .count {
    display: inline-flex;
    align-items: center;
    gap: 4px;
    font-size: 13px;
    color: var(--color-text-3);
  }
  .langchips {
    display: flex;
    flex-wrap: wrap;
    gap: 6px;
    padding: 10px 14px;
  }
  .langchips .chip {
    height: 28px;
    font-size: 12px;
  }
  .langchips .chip.on {
    border-color: var(--mode-accent);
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
  .grip {
    display: grid;
    place-items: center;
    width: 18px;
    height: 28px;
    padding: 0;
    border: none;
    background: none;
    color: var(--color-text-3);
    cursor: grab;
  }
  .grip:focus-visible {
    outline: 2px solid var(--color-focus);
    border-radius: 4px;
  }
  .dz.dragging {
    opacity: 0.5;
  }
  .how {
    border-radius: var(--radius-xl, 18px);
    background: var(--color-card);
    padding: 16px;
    display: grid;
    grid-template-columns: repeat(3, minmax(0, 1fr)) minmax(0, 1.1fr);
    gap: 10px;
  }
  @media (max-width: 1000px) {
    .how {
      grid-template-columns: repeat(2, minmax(0, 1fr));
    }
  }
  .step {
    display: flex;
    flex-direction: column;
    gap: 3px;
    padding: 12px;
    border-radius: 12px;
    background: var(--color-fill);
  }
  .step strong {
    font-size: 15px;
    margin-top: 1px;
  }
  .step > span:last-child {
    font-size: 12px;
    color: var(--color-text-2);
  }
  .s {
    font-size: 11px;
    font-weight: 800;
    letter-spacing: 0.04em;
  }
  .s.find {
    color: var(--mode-manga-text);
  }
  .s.stream {
    color: var(--mode-movies-text);
  }
  .s.boost {
    color: var(--sys-green);
  }
  .order {
    display: flex;
    flex-direction: column;
    justify-content: space-between;
    gap: 6px;
    padding: 12px;
    border-radius: 12px;
    border: 1px dashed var(--color-separator);
  }
  .order strong {
    font-size: 14px;
  }
  .order .linkbtn {
    align-self: flex-start;
  }
  .tor {
    flex-direction: row;
    align-items: center;
    gap: 12px;
    padding: 14px;
    text-decoration: none;
    color: inherit;
  }
  .tor:hover {
    background: var(--color-hover);
  }
  .gl {
    display: inline-flex;
  }
  .note {
    font-size: 12px;
    color: var(--color-text-2);
    padding: 0 6px;
  }
  .warnText {
    color: var(--sys-orange);
  }
  .key {
    height: 32px;
    width: 180px;
    padding: 0 10px;
    border: none;
    border-radius: var(--radius-sm);
    background: var(--color-fill);
    color: var(--color-text);
  }
  .first {
    display: flex;
    flex-direction: column;
    gap: 10px;
    max-width: 820px;
  }
  .first h2 {
    font-size: 24px;
  }
  .first p {
    color: var(--color-text-2);
  }
  .ways {
    display: grid;
    grid-template-columns: repeat(auto-fit, minmax(220px, 1fr));
    gap: 12px;
    margin-top: 8px;
  }
  .way {
    display: flex;
    flex-direction: column;
    align-items: flex-start;
    gap: 6px;
    padding: 16px;
    border: none;
    border-radius: var(--radius-lg);
    background: var(--color-card);
    box-shadow: inset 0 0 0 1px var(--color-hairline);
    color: var(--color-text);
    font: inherit;
    text-align: left;
  }
  .way:hover:not(:disabled) {
    background: var(--color-hover);
  }
  .way span {
    font-size: 12.5px;
    color: var(--color-text-2);
  }
  .way:disabled {
    opacity: 0.7;
  }
  .bigwrap {
    padding: calc(var(--layout-titlebar) + 18px) var(--page-x) 64px;
    max-width: var(--layout-contentMax);
    margin: 0 auto;
  }
  :global(.spinning .yorin-icon) {
    animation: spin 0.9s linear infinite;
  }
  @keyframes spin {
    to {
      transform: rotate(360deg);
    }
  }
</style>
