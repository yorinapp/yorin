<script lang="ts">
  import { goto } from '$app/navigation';
  import { api, challengeOf, errorText } from '$lib/api';
  import Button from '$lib/ds/components/Button.svelte';
  import Icon from '$lib/ds/components/Icon.svelte';
  import IconSquare from '$lib/ds/components/IconSquare.svelte';
  import Sheet from '$lib/ds/components/Sheet.svelte';
  import Skeleton from '$lib/ds/components/Skeleton.svelte';
  import { openMenu } from '$lib/manga/menu';
  import { mediaApi } from '$lib/media';
  import { serversApi } from '$lib/media/servers';
  import { suwayomiApi } from '$lib/media/suwayomi';
  import type { HayaseManifest, PluginRepoPreview, StremioPreview } from '$lib/media/types';
  import { commands, type ShimPreview } from '$lib/ipc/bindings';
  import { novelsApi } from '$lib/novels';
  import { passCheck } from '$lib/novels/challenge';
  import { explainRepoFailure, repoLinkMessage, type RepoField } from '$lib/repoLink';
  import { yorinServerApi } from '$lib/yorinserver';
  import type { ServerRepo } from '$lib/yorinserver/types';
  import type { ExtensionInfo } from '$lib/api/types';
  import type { MediaExtension, MediaRepo } from '$lib/media/types';
  import type { NovelPlugin } from '$lib/novels/api';
  import { readServerRepo } from '$lib/yorinserver/repoLink';
  import type { ServerFamily } from '$lib/yorinserver/types';
  import { yorinServer } from '$lib/yorinserver/store.svelte';
  import AddResult from './AddResult.svelte';
  import { installMany, mergeByLanguage, type AvailableItem, type InstallState } from './available';
  import { langLabel, mangaAvailable, mediaAvailable, novelAvailable, shimAvailable } from './builders';
  import {
    apkFamily,
    detectLink,
    kindLabel,
    looksLikeLink,
    PLUGIN_KINDS,
    REPO_KINDS,
    UNKNOWN_LINK_LINE,
    type LinkKind,
  } from './detect';
  import {
    bodyNotice,
    detectFormat,
    formatInfo,
    NO_INDEX_MESSAGE,
    resolveLink,
    unwrapFormatLink,
  } from './formats';
  import { langCode, stripLanguage } from './languageGroups';
  import { sourceLanguages } from './languages.svelte';
  import { sameRepo } from './manage';
  import {
    MIHON_STORE_FILE,
    candidatesForGitHubPage,
    countIndex,
    siblingMessage,
    siblingsOf,
  } from './siblings';

  /**
   * The Add dialog: one box for every kind of link (docs/sources-page.md). The link is detected and the matching step
   * shows: a repo is added and its sources are picked and installed; a Stremio add-on shows what it provides; a
   * Nuvio or SkyStream repo shows its providers; a Jellyfin, Suwayomi or OPDS server asks for sign-in. Anything else
   * gets one plain line saying what links work.
   */
  let {
    open = $bindable(false),
    link = '',
    onchanged,
    onbig,
  }: {
    open?: boolean;
    /** A link to start from (pasted on the page). */
    link?: string;
    /** Something was added or installed: the page reloads. */
    onchanged: () => void | Promise<void>;
    /** "N more": opens a repo's whole list on its own page. */
    onbig: (repoUrl: string) => void;
  } = $props();

  let text = $state('');
  /** A format deep link (hayase://…?url=…) stands for the repository address it names. */
  const url = $derived(unwrapFormatLink(text.trim()));
  let kind = $state<LinkKind>('unknown');
  /** What the link answered, when it was fetched to tell its kind (says whose APK extensions it has). */
  let fetched = $state<string | null>(null);
  let addon = $state<StremioPreview | null>(null);
  let plugin = $state<PluginRepoPreview | null>(null);
  /** A Sora module: its JSON as fetched, read for the card (docs/sources-everywhere.md, step 2). */
  let sora = $state<{ name: string; detail: string; icon: string | null } | null>(null);
  /** A Hayase manifest: its torrent, subtitle and web-seed extensions. */
  let hayase = $state<HayaseManifest | null>(null);
  /** A Paperback, Mana, Suwatte, Seanime or IReader address: what it offers (step 3). */
  let shim = $state<ShimPreview | null>(null);
  /** A format this computer cannot run yet: said in words instead of adding anything. */
  let formatLine = $state<string | null>(null);
  let working = $state(false);
  let error = $state<string | null>(null);
  /** The browser check a novel repository is behind (it is saved anyway); "Pass the check" opens it and adds again. */
  let checkUrl = $state<string | null>(null);

  // A repo that was added: its name, whether it is signed, and what to pick.
  let added = $state<{
    name: string;
    url: string;
    signed: boolean | null;
    /** The Yorin server runs it. */
    server?: ServerFamily;
    /** Read, not added yet: the main button adds it and installs the picked ones. */
    pending?: boolean;
    items: AvailableItem[];
  } | null>(null);
  /** What was added without a pick list (an add-on, a module, plugins, a server): said in the card. */
  let done = $state<string | null>(null);
  let picked = $state<Record<string, true>>({});
  let states = $state<Record<string, InstallState>>({});
  let installing = $state(false);

  // Server sign-in.
  let user = $state('');
  let password = $state('');
  let serverName = $state('');

  const host = $derived.by(() => {
    try {
      return new URL(url).host;
    } catch {
      return '';
    }
  });

  // Mihon, Aniyomi and CloudStream repositories run on this computer's Yorin server (Settings › Yorin server): when it
  // is on, a pasted link is added to it; when it is off, the dialog offers to turn it on. Only without a server at all
  // does it say the extensions can't run.
  $effect(() => (open ? yorinServer.follow() : undefined));
  const serverReady = $derived(yorinServer.view?.phase === 'running');
  const serverRunning = $derived(yorinServer.view?.phase === 'running');
  const hasServer = $derived(!!yorinServer.view);
  /** Set by `analyse` when a GitHub page or raw folder holds Mihon's protobuf store index (`index.pb`). */
  let mihonStore = $state<{ url: string; name: string; count: number | null } | null>(null);
  const mihonLink = $derived(
    !!mihonStore || (kind === 'unsupported' && !!url && apkFamily(url, fetched) === 'mihon'),
  );
  const aniyomiLink = $derived(kind === 'unsupported' && !!url && apkFamily(url, fetched) === 'aniyomi');
  /** Set by `analyse` when the shared rules (contracts/fixtures/yorin-server/repo-links.json) say CloudStream. */
  let cloudstreamUrl = $state<string | null>(null);
  /** Set by `openFormat`: Kotatsu, Shosetsu and IReader (APK/JAR entries) run on the server's JVM host. */
  let hostedFormat = $state<ServerFamily | null>(null);
  const serverFamily = $derived<ServerFamily | null>(
    hostedFormat ?? (cloudstreamUrl ? 'cloudstream' : aniyomiLink ? 'aniyomi' : mihonLink ? 'mihon' : null),
  );
  const familyLine: Record<ServerFamily, string> = {
    cloudstream: 'a CloudStream extension repository',
    aniyomi: 'an Aniyomi anime extension repository',
    mihon: 'a Mihon extension repository',
    kotatsu: 'a Kotatsu parsers file',
    shosetsu: 'a Shosetsu repository',
    ireader: 'an IReader repository with extensions for the server',
  };
  const serverCloudstreamOn = $derived(!!yorinServer.view?.prefs.cloudstream);

  async function addToServer() {
    if (serverFamily) return addServerRepo(serverFamily);
  }

  /** Mihon, CloudStream and Aniyomi repositories: added to the server, then their page lists the extensions to install. */
  async function addServerRepo(family: ServerFamily) {
    working = true;
    error = null;
    try {
      const address =
        family === 'cloudstream'
          ? (cloudstreamUrl ?? url)
          : family === 'mihon' && mihonStore
            ? mihonStore.url
            : url;
      // An IReader index with JS entries is also kept as a novel repo, which runs those.
      if (family === 'ireader' && shim)
        await commands.shimAdd(shim.format, shim.url, []).catch(() => undefined);
      const r = await yorinServerApi.addRepo(family, address);
      await onchanged();
      const full = r.extensions.length ? r : await yorinServerApi.repo(family, r.url).catch(() => r);
      added = {
        name: full.name,
        url: full.url,
        signed: null,
        server: family,
        items: serverAvailable(full, family),
      };
    } catch (e) {
      error = errorText(e);
    } finally {
      working = false;
    }
  }

  const serverAvailable = (r: ServerRepo, family: ServerFamily): AvailableItem[] =>
    r.extensions.map((e) => ({
      id: `server:${e.id}`,
      name: e.name,
      lang: e.language ?? '',
      installed: e.installed,
      reason: e.error,
      version: `v${e.version}`,
      kind: family === 'mihon' || family === 'kotatsu' ? 'manga' : family === 'aniyomi' ? 'anime' : 'movies',
      iconUrl: e.iconUrl,
      nsfw: false,
      repoUrl: r.url,
      repoName: r.name,
      meta: '',
      install: async () => void (await yorinServerApi.extension('install', family, r.url, e.id)),
    }));

  function openServerSettings() {
    open = false;
    void goto('/settings/server');
  }

  let wasOpen = false;
  $effect(() => {
    if (open && !wasOpen) {
      text = link;
      user = password = serverName = '';
    }
    wasOpen = open;
  });

  // Detect the link (a short pause after typing), then ask the core about the kinds that can be previewed.
  let seq = 0;
  /** Bumped by Try again: reads the link once more. */
  let attempt = $state(0);
  /** Other index files found beside the pasted repo; adding the repo adds them too (iOS RepositorySiblings). */
  let siblings = $state<{ kind: LinkKind; url: string; count: number }[]>([]);

  async function findSiblings(value: string, own: LinkKind, mine: number) {
    const cands = [...siblingsOf(value), ...candidatesForGitHubPage(value)].filter((c) => c.kind !== own);
    const found: { kind: LinkKind; url: string; count: number }[] = [];
    for (const c of cands) {
      if (found.some((f) => f.kind === c.kind)) continue;
      for (const u of c.urls) {
        const body = await mediaApi.linkText(u).catch(() => null);
        if (mine !== seq) return;
        const count = body ? countIndex(body) : 0;
        if (body && count > 0 && detectLink(u, body) === c.kind) {
          found.push({ kind: c.kind, url: u, count });
          break;
        }
      }
    }
    if (mine === seq) siblings = found;
  }
  $effect(() => {
    const value = url;
    const mine = ++seq;
    addon = plugin = added = null;
    done = null;
    void attempt;
    sora = hayase = shim = null;
    hostedFormat = null;
    formatLine = null;
    fetched = null;
    siblings = [];
    error = null;
    checkUrl = null;
    picked = {};
    states = {};
    working = false;
    kind = looksLikeLink(value) ? detectLink(value) : 'unknown';
    cloudstreamUrl = null;
    mihonStore = null;
    if (!open || !looksLikeLink(value)) return;
    const t = setTimeout(() => void analyse(value, mine), 350);
    return () => clearTimeout(t);
  });

  async function analyse(value: string, mine: number) {
    working = true;
    try {
      let k = detectLink(value);
      // The body wins over the address: fetch it (through the core) when the address alone can't say.
      // A repo.json may be a Mihon repository (index_v2) as well as a SkyStream one.
      const shared = k === 'skystreamRepo' && /\/repo\.json(\?|$)/i.test(value);
      if (
        (['unknown', 'stremioAddon', 'mangaRepo', 'aidokuList'].includes(k) || shared) &&
        /^https?:\/\//i.test(value)
      ) {
        const body = await mediaApi.linkText(value).catch(() => null);
        if (mine !== seq) return;
        if (body) {
          fetched = body;
          k = detectLink(value, body);
        }
      }
      // A Kotatsu list of sites or catalog of parser repositories is no repository: say so.
      const notice = bodyNotice(fetched);
      if (notice) {
        kind = 'unknown';
        formatLine = notice;
        return;
      }
      // Sora, Hayase and the formats this computer cannot run yet are named by the shape of what the link answered.
      const format = detectFormat(value, fetched);
      if (!format.viaDetectLink && format.format) {
        kind = 'unknown';
        await openFormat(format.format, value, mine);
        return;
      }
      if (!format.format && k === 'unknown' && /^https?:\/\//i.test(value)) {
        const index = await resolveLink(value, (u) => mediaApi.linkText(u).catch(() => null), fetched);
        if (mine !== seq) return;
        if (index && 'notice' in index) {
          kind = 'unknown';
          formatLine = index.notice;
          return;
        }
        if (index) {
          fetched = index.body;
          kind = 'unknown';
          // A found index of a format the usual flow reads (Aidoku, Nuvio, CloudStream, LNReader) opens as that link.
          const viaKind = detectFormat(index.url, index.body).viaDetectLink;
          if (!viaKind || index.format === 'kotatsu') {
            await openFormat(index.format, index.url, mine);
            return;
          }
          text = index.url;
          return;
        }
      }
      kind = k;
      if (k === 'unknown') {
        // A GitHub page or raw folder of a repository that publishes only Mihon's protobuf `index.pb` (binary, so
        // the core reads it).
        const pb = candidatesForGitHubPage(value).find((c) => c.urls[0]?.endsWith(`/${MIHON_STORE_FILE}`));
        for (const u of pb?.urls ?? []) {
          const peek = await mediaApi.mihonStorePeek(u).catch(() => null);
          if (mine !== seq) return;
          if (peek) {
            mihonStore = { url: u, ...peek };
            kind = 'unsupported';
            return;
          }
        }
      }
      if (REPO_KINDS.includes(k)) void findSiblings(value, k, mine);
      if (PREVIEWED.includes(k)) {
        await previewRepo(k, value, mine);
        return;
      }
      if (k === 'skystreamRepo' || k === 'unknown') {
        // CloudStream repositories share repo.json with SkyStream's: the shared rules tell them apart.
        const read = await readServerRepo(value, (u) => mediaApi.linkText(u).catch(() => null));
        if (mine !== seq) return;
        if (read.kind === 'cloudstream') {
          cloudstreamUrl = read.repoUrl ?? value;
          return;
        }
        // A web page with no index anywhere: say so (the same words on every platform), not "unknown link".
        if (k === 'unknown' && /^https?:\/\//i.test(value) && !formatLine) formatLine = NO_INDEX_MESSAGE;
      }
      if (k === 'stremioAddon') {
        const p = await mediaApi.previewAddon(value).catch((e) => {
          error = errorText(e);
          return null;
        });
        if (mine === seq) addon = p;
      } else if (PLUGIN_KINDS.includes(k)) {
        const p = await mediaApi.previewPluginRepo(value).catch((e) => {
          error = errorText(e);
          return null;
        });
        if (mine !== seq) return;
        if (p) {
          plugin = p;
          if (p.format === 'skystream') kind = 'skystreamRepo';
          else if (p.format === 'nuvio') kind = 'nuvioRepo';
        }
      }
    } finally {
      if (mine === seq) working = false;
    }
  }

  async function openFormat(format: string, value: string, mine: number) {
    if (format === 'sora' && fetched) {
      try {
        const m = JSON.parse(fetched) as Record<string, unknown>;
        const text = (k: string) => (typeof m[k] === 'string' ? (m[k] as string) : '');
        const parts = [text('language'), text('type'), text('version') ? `v${text('version')}` : ''].filter(
          Boolean,
        );
        sora = { name: text('sourceName'), detail: parts.join(' · '), icon: text('iconUrl') || null };
      } catch (e) {
        error = errorText(e);
      }
    } else if (format === 'hayase') {
      const p = await mediaApi.hayasePreview(value).catch((e) => {
        error = errorText(e);
        return null;
      });
      if (mine === seq) hayase = p;
    } else if (SHIM_FORMATS.includes(format)) {
      const p = await commands.shimPreview(format, value).catch((e) => {
        error = errorText(e);
        return null;
      });
      if (mine === seq && p) {
        shim = p;
        picked = Object.fromEntries(
          mergeByLanguage(shimItems(p), sourceLanguages.value, sourceLanguages.showEvery)
            .filter((i) => !i.installed && !i.reason)
            .map((i) => [i.id, true as const]),
        );
      }
      // An IReader index lists JVM entries (`apk` or `jar`) the server runs besides its JS ones.
      if (format === 'ireader' && /"(apk|jar)"\s*:/.test(fetched ?? '')) hostedFormat = 'ireader';
    } else if (format === 'kotatsu' || format === 'shosetsu') {
      hostedFormat = format;
    } else {
      const info = formatInfo(format);
      if (info && (info.status === 'missing' || info.status === 'never')) formatLine = info.message;
      else if (info?.status === 'server') formatLine = null;
    }
  }

  async function addSora() {
    working = true;
    error = null;
    try {
      await mediaApi.addSora(url);
      await onchanged();
      done = 'Added';
    } catch (e) {
      error = errorText(e);
    } finally {
      working = false;
    }
  }

  const SHIM_FORMATS = ['paperback', 'mana', 'suwatte', 'seanime', 'ireader'];
  const shimName = (f: string) =>
    ({
      paperback: 'Paperback',
      mana: 'Mana',
      suwatte: 'Suwatte',
      seanime: 'Seanime',
      ireader: 'IReader',
    })[f] ?? f;
  const shimItems = (p: ShimPreview) => shimAvailable(p, (id) => commands.shimAdd(p.format, p.url, [id]));

  async function addHayase() {
    working = true;
    error = null;
    try {
      await mediaApi.hayaseAdd(url);
      await onchanged();
      done = 'Added';
    } catch (e) {
      error = errorText(e);
    } finally {
      working = false;
    }
  }

  const hayaseKind = (k: string) =>
    ({
      torrent: 'Torrent source',
      subtitle: 'Subtitle source',
      webseed: 'Web-seed source',
      nzb: 'Usenet source',
    })[k] ?? 'Unknown';
  const hayaseRunnable = $derived(hayase?.entries.filter((e) => e.supported).length ?? 0);

  const field = (k: LinkKind): RepoField => (k === 'mediaRepo' ? 'media' : 'manga');

  async function passRepoCheck() {
    const address = checkUrl;
    if (!address) return;
    try {
      await passCheck(address);
    } catch (e) {
      error = errorText(e);
      return;
    }
    await addRepo();
  }

  const PREVIEWED: LinkKind[] = ['mangaRepo', 'aidokuList', 'mediaRepo', 'novelRepo'];
  const manga = (r: { url: string; name: string }, exts: ExtensionInfo[]) => ({
    name: r.name,
    url: r.url,
    signed: true,
    items: mangaAvailable(exts, [r]),
  });
  const media = (r: MediaRepo, exts: MediaExtension[]) => ({
    name: r.name || host,
    url: r.url,
    signed: r.kind !== 'zangetsu',
    items: mediaAvailable(exts, [r]),
  });
  const novel = (r: { url: string; name: string }, plugins: NovelPlugin[]) => ({
    name: r.name || host,
    url: r.url,
    signed: null,
    items: novelAvailable(plugins, [r]),
  });

  const popular = (items: AvailableItem[]) =>
    Object.fromEntries(
      mergeByLanguage(items, sourceLanguages.value, sourceLanguages.showEvery)
        .filter((i) => i.popular && !i.installed)
        .map((i) => [i.id, true as const]),
    );

  /** Reads a repository's index without adding it: its pick list. */
  async function previewRepo(k: LinkKind, value: string, mine: number) {
    try {
      let found: ReturnType<typeof manga> | ReturnType<typeof media> | ReturnType<typeof novel>;
      if (k === 'mediaRepo') {
        const r = await mediaApi.previewRepo(value);
        found = media(r, r.extensions);
      } else if (k === 'novelRepo') {
        const r = await novelsApi.previewRepo(value);
        found = novel(r, r.plugins);
      } else {
        const r = await api.previewRepo(value);
        found = manga(r, r.extensions);
      }
      if (mine !== seq) return;
      added = { ...found, pending: true };
      picked = popular(found.items);
    } catch (e) {
      if (mine === seq) repoFailed(k, e);
    }
  }

  /** Why a repository couldn't be read or added. A Mihon one is offered to the Yorin server instead. */
  function repoFailed(k: LinkKind, e: unknown) {
    const check = k === 'novelRepo' ? challengeOf(e) : null;
    if (check) {
      checkUrl = check.url || (check.host ? `https://${check.host}/` : null);
      error = `${check.host || host} needs a quick check before it shows its plugins.`;
      return;
    }
    const why = explainRepoFailure(url, field(k), e);
    if (why.kind === 'mihon' && serverReady) hostedFormat = 'mihon';
    else error = why.text;
  }

  /** "Add repo and install N": adds it, then installs what was picked. */
  async function addAndInstall() {
    const keep = picked;
    await addRepo();
    if (!added || added.pending) return;
    picked = keep;
    if (pickedItems.length) await installPicked();
  }

  /** "Only add the repo". */
  async function addOnly() {
    await addRepo();
    picked = {};
  }

  async function addRepo() {
    working = true;
    error = null;
    checkUrl = null;
    try {
      let found: ReturnType<typeof manga> | ReturnType<typeof media> | ReturnType<typeof novel>;
      if (kind === 'mediaRepo') {
        const r = await mediaApi.addRepo(added?.url ?? url);
        const exts = (await mediaApi.extensions(true)).filter((e) => sameRepo(e.repoUrl, r.url));
        found = media(r, exts);
      } else if (kind === 'novelRepo') {
        const r = await novelsApi.addRepo(added?.url ?? url);
        const all = (await novelsApi.catalog(true)).plugins;
        found = novel(
          r,
          all.filter((p) => sameRepo(p.repository, r.url)),
        );
      } else {
        const r = await api.addRepo(added?.url ?? url);
        const exts = (await api.extensions(true)).filter((e) => sameRepo(e.repoUrl, r.url));
        found = manga(r, exts);
      }
      for (const sb of siblings) {
        try {
          if (sb.kind === 'mediaRepo') await mediaApi.addRepo(sb.url);
          else if (sb.kind === 'novelRepo') await novelsApi.addRepo(sb.url);
          else await api.addRepo(sb.url);
        } catch {
          /* a sibling that fails to add must not block the repo itself */
        }
      }
      added = found;
      picked = popular(found.items);
      await onchanged();
    } catch (e) {
      // The repository may be saved (a site check comes after): the page shows it.
      if (kind === 'novelRepo' && challengeOf(e)) await onchanged();
      repoFailed(kind, e);
    } finally {
      working = false;
    }
  }

  // ── The pick list (one row per source, in your languages) ──────────────────────────────────────
  const offered = $derived(added ? added.items : shim ? shimItems(shim) : []);
  const merged = $derived(mergeByLanguage(offered, sourceLanguages.value, sourceLanguages.showEvery));
  const langsIn = $derived(
    new Set(offered.flatMap((i) => (i.langs?.length ? i.langs : [i.lang])).map(langCode)),
  );
  const hiddenLanguages = $derived([...langsIn].filter((l) => !sourceLanguages.shows(l)).length);
  const pickedItems = $derived(merged.filter((i) => picked[i.id] && !i.installed && !i.reason));

  function languageMenu(e: MouseEvent) {
    openMenu(e, [
      ...[...langsIn]
        .filter((l) => l !== 'all')
        .sort()
        .map((l) => ({
          label: langLabel(l),
          icon: sourceLanguages.has(l) ? 'check' : undefined,
          run: () => sourceLanguages.toggle(l),
        })),
      { separator: true },
      { label: 'Show every language', run: () => sourceLanguages.setShowEvery(true) },
    ]);
  }

  async function installPicked() {
    const list = pickedItems;
    if (!list.length) return keepMarketplace();
    installing = true;
    const failed = await installMany(list, (id, st) => (states = { ...states, [id]: st }));
    installing = false;
    await onchanged();
    const lost = failed.map((f) => f.item.name);
    const ok = list.map((i) => i.name).filter((n) => !lost.includes(n));
    // Installed rows stay listed, marked.
    const names = (i: AvailableItem) => ok.includes(stripLanguage(i.name, i.lang));
    if (added) added.items = added.items.map((i) => (names(i) ? { ...i, installed: true } : i));
    if (shim)
      shim = {
        ...shim,
        entries: shim.entries.map((e) =>
          ok.includes(stripLanguage(e.name, e.lang)) ? { ...e, installed: e.supported } : e,
        ),
      };
    picked = Object.fromEntries(failed.map((f) => [f.item.id, true as const]));
    error = failed.length
      ? `Could not install ${failed.length === 1 ? failed[0]!.item.name : `${failed.length} sources`}: ${errorText(failed[0]!.error)}`
      : null;
  }
  /** A marketplace is kept as a repository even when nothing is installed from it. */
  async function keepMarketplace() {
    if (shim?.format === 'seanime') {
      try {
        await mediaApi.keepMarketplace(shim.url);
        await onchanged();
      } catch (e) {
        error = errorText(e);
        return;
      }
    }
    finish();
  }
  function finish() {
    open = false;
  }

  /** "Mihon extensions · 214 sources · 31 languages · host" */
  const factsLine = (what: string, sources: number) =>
    [
      what,
      `${sources} ${sources === 1 ? 'source' : 'sources'}`,
      langsIn.size > 1 ? `${langsIn.size} languages` : '',
      host,
    ]
      .filter(Boolean)
      .join(' · ');
  const already = $derived(merged.filter((i) => i.installed).length);
  const listProps = $derived({
    rows: merged,
    selectable: true,
    states,
    languages: sourceLanguages.value,
    hiddenLanguages,
    onlanguages: languageMenu,
    selected: pickedItems.length,
  });

  async function installAddon() {
    working = true;
    error = null;
    try {
      await mediaApi.installAddon(url);
      await onchanged();
      done = addon?.replaces ? 'Updated' : 'Added';
    } catch (e) {
      error = errorText(e);
    } finally {
      working = false;
    }
  }

  async function addPlugin() {
    working = true;
    error = null;
    try {
      const list = await mediaApi.addPluginRepo(url);
      await onchanged();
      const failed = list.flatMap((r) => r.providers).filter((p) => p.error).length;
      done = failed
        ? `Added · ${failed} provider${failed === 1 ? '' : 's'} could not be downloaded`
        : 'Added';
    } catch (e) {
      error = errorText(e);
    } finally {
      working = false;
    }
  }

  async function signIn() {
    working = true;
    error = null;
    try {
      const name = serverName.trim() || host;
      let saved: string;
      if (kind === 'jellyfinServer') saved = (await serversApi.add(url, user, password)).name;
      else if (kind === 'suwayomiServer') saved = (await suwayomiApi.add(name, url, user, password)).name;
      else saved = (await novelsApi.opdsServerSave(null, name, url, user, password)).server.name;
      password = '';
      await onchanged();
      done = `${saved} added`;
    } catch (e) {
      error = errorText(e);
    } finally {
      working = false;
    }
  }

  async function paste() {
    try {
      text = (await navigator.clipboard.readText()).trim();
    } catch {
      /* clipboard not available */
    }
  }

  const isServer = $derived(kind === 'jellyfinServer' || kind === 'suwayomiServer' || kind === 'opdsServer');
  const CLOUDSTREAM_LINE =
    "This is a CloudStream repository. CloudStream extensions are Android code made for the CloudStream app, and Yorin can't run them without the Yorin server. Yorin runs Nuvio and SkyStream plugins.";
  const unsupportedLine = $derived(repoLinkMessage(apkFamily(url, fetched), 'manga'));
  const showUnknown = $derived(
    !!url &&
      !working &&
      !addon &&
      !plugin &&
      !sora &&
      !hayase &&
      !shim &&
      !formatLine &&
      !added &&
      (kind === 'unknown' || !looksLikeLink(url)),
  );
  const nothing = $derived(!added && !addon && !plugin && !sora && !hayase && !shim);
  const serverCard = $derived(!added && !!serverFamily);
  function retry() {
    error = null;
    if (added) void addRepo();
    else attempt++;
  }
  function editLink() {
    error = null;
    linkInput?.focus();
    linkInput?.select();
  }
  let linkInput = $state<HTMLInputElement>();

  const kinds = [
    'Manga and anime repos',
    'Stremio add-ons',
    'Aidoku lists',
    'Nuvio and SkyStream repos',
    'Book plugin lists',
    'OPDS book servers',
    'Jellyfin and Emby',
    'Suwayomi',
  ];
</script>

<Sheet bind:open label="Add" width={760}>
  <div class="dlg">
    <div class="top">
      <h2 class="t-title3">Add</h2>
      <span class="hint">Esc to close</span>
    </div>

    <div class="field" class:bad={!!error}>
      <Icon name="search" size={16} />
      <input
        bind:this={linkInput}
        bind:value={text}
        placeholder="Paste a link: repo, add-on, plugin list, server"
        aria-label="Link to add"
        spellcheck="false"
        data-autofocus
      />
      {#if !text.trim()}
        <button type="button" class="paste" onclick={paste}>Paste</button>
      {/if}
    </div>
    {#if !text.trim()}
      <p class="hint">
        One box for everything: repos, add-ons, plugin lists and servers. Yorin works out what the link is.
      </p>
    {/if}

    {#if (working || (PREVIEWED.includes(kind) && !error && !serverFamily)) && nothing && !isServer}
      <div class="loading" role="status" aria-label="Reading the repo">
        <p class="hint">Reading the repo…</p>
        {#each [0, 1, 2] as i (i)}<Skeleton height="50px" radius="12px" />{/each}
      </div>
    {:else if error && nothing && !isServer}
      <div class="failed" role="alert">
        <Icon name="alert" size={20} />
        <strong>Couldn’t read this repo</strong>
        <p>{error}</p>
        <div class="acts">
          <Button variant="mode" size="sm" onclick={retry}>Try again</Button>
          <Button variant="secondary" size="sm" onclick={editLink}>Edit link</Button>
          {#if checkUrl}
            <Button size="sm" variant="secondary" onclick={() => void passRepoCheck()}>Pass the check</Button>
          {/if}
        </div>
      </div>
    {:else if serverCard}
      {@const family = serverFamily!}
      {@const off = family === 'cloudstream' && serverRunning && !serverCloudstreamOn}
      {#if serverRunning && !off}
        <AddResult
          name={mihonStore?.name || host}
          line={[mihonStore?.count ? `${mihonStore.count} extensions` : '', host].filter(Boolean).join(' · ')}
          pills={[{ text: 'Runs on Yorin Server' }]}
          notes={[
            mihonStore && family === 'mihon'
              ? `This is ${mihonStore.name || 'a Mihon extension repository'}${mihonStore.count != null ? ` (${mihonStore.count} extensions)` : ''}, a Mihon extension repository. Your Yorin server can run its extensions.`
              : `This is ${familyLine[family]}. Your Yorin server can run its extensions.`,
          ]}
          primary={{ label: 'Add to Yorin server', run: () => void addToServer(), loading: working }}
        />
      {:else if hasServer}
        <AddResult
          name={host}
          line={familyLine[family].replace(/^an? /, '')}
          pills={[{ text: 'Needs Yorin Server', tone: 'warn' }]}
          warn={off
            ? 'This is a CloudStream extension repository. Turn on CloudStream extensions in the Yorin server settings to add it.'
            : `This is ${familyLine[family]}. Your Yorin server runs these extensions; it is off.`}
          primary={{
            label: serverRunning ? 'Open Yorin server settings' : 'Turn on Yorin server',
            run: openServerSettings,
          }}
        />
      {:else}
        <AddResult
          name={host}
          line={familyLine[family].replace(/^an? /, '')}
          warn={family === 'cloudstream' ? CLOUDSTREAM_LINE : unsupportedLine}
        />
      {/if}
    {:else if added}
      <AddResult
        name={added.name}
        line={factsLine(
          added.server ? familyLine[added.server].replace(/^an? /, '') : kindLabel(kind),
          added.items.length,
        )}
        pills={[
          ...(added.signed === true ? [{ text: 'Signed', tone: 'ok' as const }] : []),
          ...(added.signed === false ? [{ text: 'Unverified', tone: 'warn' as const }] : []),
          { text: added.server ? 'Runs on Yorin Server' : 'Works on this computer' },
        ]}
        notes={[
          ...(added.pending ? siblings.map((sb) => siblingMessage(sb.kind, sb.count)) : []),
          ...(added.pending && siblings.length ? ['Adding the repository adds these too.'] : []),
          ...(already
            ? [
                added.pending
                  ? `${already} already installed.`
                  : `Already added · ${already} installed. Pick more below.`,
              ]
            : []),
          ...(merged.length
            ? []
            : [
                added.items.length
                  ? 'Nothing in your languages. Change Source languages to see the rest.'
                  : 'This repository lists nothing to install yet.',
              ]),
        ]}
        {...listProps}
        bind:picked
        more={0}
        onmore={added.server || added.pending ? undefined : () => (onbig(added!.url), (open = false))}
        primary={added.pending
          ? {
              label: pickedItems.length ? `Add repo and install ${pickedItems.length}  ↵` : 'Add repo  ↵',
              run: () => void addAndInstall(),
              loading: working || installing,
            }
          : {
              label: pickedItems.length ? `Install ${pickedItems.length}  ↵` : 'Done',
              run: () => void installPicked(),
              loading: installing,
            }}
        secondary={pickedItems.length
          ? { label: 'Only add the repo', run: added.pending ? () => void addOnly() : finish }
          : undefined}
      />
    {:else if shim}
      <AddResult
        name={shim.name}
        line={factsLine(shimName(shim.format), shim.entries.length)}
        notes={[
          ...(already ? [`Already added · ${already} installed. Pick more below.`] : []),
          'Yorin runs these from their code. Trust only repositories you chose yourself.',
        ]}
        {...listProps}
        bind:picked
        primary={{
          label: pickedItems.length ? `Install ${pickedItems.length}  ↵` : 'Done',
          run: () => void installPicked(),
          loading: installing,
        }}
        secondary={shim.format === 'seanime' && pickedItems.length
          ? { label: 'Only add the repo', run: () => void keepMarketplace() }
          : undefined}
      />
    {/if}

    {#if sora}
      <AddResult
        name={sora.name}
        icon={sora.icon}
        line={['Sora module', sora.detail, host].filter(Boolean).join(' · ')}
        pills={[{ text: 'Unverified', tone: 'warn' }]}
        warn="Unverified: the module's own script runs on this computer."
        primary={done
          ? { label: 'Done', run: finish }
          : { label: 'Add source', run: () => void addSora(), loading: working }}
        notes={done ? [done] : []}
      />
    {/if}

    {#if hayase}
      <AddResult
        name={hayase.name ?? host}
        line={`Hayase extensions · ${hayase.entries.length} · ${host}`}
        notes={[
          ...(done ? [done] : []),
          'Torrent sources add streams to the anime player; subtitle sources add subtitles.',
        ]}
        rows={hayase.entries.map((e) => ({
          id: e.id,
          name: e.name,
          iconUrl: e.iconUrl ?? null,
          detail: e.supported ? hayaseKind(e.kind) : '',
          reason: e.supported ? null : (e.reason ?? 'Not supported'),
          installed: !!done && e.supported,
        }))}
        primary={done
          ? { label: 'Done', run: finish }
          : {
              label: hayaseRunnable
                ? `Add ${hayaseRunnable} extension${hayaseRunnable === 1 ? '' : 's'}`
                : 'Nothing to add',
              run: () => void addHayase(),
              loading: working,
              disabled: !hayaseRunnable,
            }}
      />
    {/if}

    {#if addon}
      <AddResult
        name={addon.name}
        icon={addon.logo}
        line={`Add-on · ${addon.types.join(' and ') || 'movies and series'} · ${addon.host}`}
        description={addon.description}
        pills={addon.resources.map((r) => ({
          text:
            (
              {
                catalog: 'Catalogs',
                meta: 'Show info',
                stream: 'Streams',
                subtitles: 'Subtitles',
              } as Record<string, string>
            )[r] ?? r,
        }))}
        warn={addon.configurationRequired ? 'This add-on needs to be configured on its site first.' : null}
        notes={done ? [done] : []}
        primary={done
          ? { label: 'Done', run: finish }
          : {
              label: addon.replaces ? 'Update add-on' : 'Install add-on',
              run: () => void installAddon(),
              loading: working,
            }}
      />
    {/if}

    {#if plugin}
      <AddResult
        name={plugin.name}
        line={`${kindLabel(kind)} · ${
          plugin.bundle.length
            ? `${plugin.bundle.length} repos in this list`
            : `${plugin.providers.length} ${plugin.providers.length === 1 ? 'provider' : 'providers'}`
        }`}
        description={plugin.description}
        notes={[
          ...(done ? [done] : []),
          ...(plugin.added && !done ? ['Already added.'] : []),
          'Providers are third-party code. They run in a sandbox, and each can be turned off in Sources.',
        ]}
        rows={plugin.providers.map((p) => ({ id: p.id, name: p.name, iconUrl: null, installed: !!done }))}
        primary={done
          ? { label: 'Done', run: finish }
          : {
              label: plugin.added ? 'Update repo' : 'Add repo',
              run: () => void addPlugin(),
              loading: working,
            }}
      />
    {/if}

    {#if isServer}
      <div class="card">
        <div class="head">
          <IconSquare
            icon={kind === 'opdsServer' ? 'book' : 'server'}
            color={kind === 'jellyfinServer' ? 'purple' : kind === 'suwayomiServer' ? 'orange' : 'indigo'}
            size={44}
          />
          <span class="main">
            <span class="name">{host}</span>
            <span class="sub">{done ?? kindLabel(kind)}</span>
          </span>
        </div>
        {#if done}
          <Button variant="mode" full onclick={finish}>Done</Button>
        {:else}
          <form
            class="form"
            onsubmit={(e) => {
              e.preventDefault();
              void signIn();
            }}
          >
            {#if kind !== 'jellyfinServer'}
              <label>Name<input bind:value={serverName} placeholder={host} /></label>
            {/if}
            <label>User<input bind:value={user} autocomplete="username" /></label>
            <label>
              Password<input bind:value={password} type="password" autocomplete="current-password" />
            </label>
            <Button
              variant="mode"
              full
              type="submit"
              loading={working}
              disabled={kind === 'jellyfinServer' && !user.trim()}
            >
              {kind === 'jellyfinServer' ? 'Sign in and add' : 'Add'}
            </Button>
          </form>
        {/if}
      </div>
    {/if}

    {#if formatLine}<p class="warnText">{formatLine}</p>{/if}
    {#if showUnknown && !error && !serverFamily}<p class="hint">{UNKNOWN_LINK_LINE}</p>{/if}
    {#if error && !(nothing && !isServer)}<p class="err" role="alert">{error}</p>{/if}

    {#if !text.trim()}
      <div class="eyebrow">THE SAME BOX ALSO TAKES</div>
      <div class="pills">
        {#each kinds as k (k)}<span class="pill dark">{k}</span>{/each}
      </div>
    {/if}
  </div>
</Sheet>

<style>
  .dlg {
    display: flex;
    flex-direction: column;
    gap: 12px;
  }
  .top {
    display: flex;
    align-items: center;
    justify-content: space-between;
  }
  .field {
    display: flex;
    align-items: center;
    gap: 10px;
    height: 44px;
    padding: 0 8px 0 14px;
    border-radius: 12px;
    background: var(--color-fill);
    color: var(--color-text-2);
    box-shadow: 0 0 0 1px color-mix(in srgb, var(--mode-accent) 45%, transparent);
  }
  .field.bad {
    box-shadow: 0 0 0 1.5px var(--color-danger);
  }
  .field input {
    flex: 1;
    min-width: 0;
    border: none;
    background: none;
    font-size: 14px;
    color: var(--color-text);
  }
  .paste {
    height: 28px;
    padding: 0 12px;
    border: none;
    border-radius: var(--radius-pill);
    background: var(--color-fill-2);
    color: var(--color-text);
    font-weight: 600;
    font-size: 12px;
  }
  .hint {
    font-size: 12.5px;
    color: var(--color-text-2);
    line-height: 1.4;
  }
  .err {
    font-size: 13px;
    color: var(--color-danger);
  }
  .warnText {
    font-size: 13px;
    color: var(--sys-orange);
  }
  .card {
    display: flex;
    flex-direction: column;
    gap: 10px;
    padding: 14px;
    border-radius: 16px;
    background: var(--color-card);
    box-shadow: inset 0 0 0 1px var(--color-hairline);
  }
  .head {
    display: flex;
    align-items: center;
    gap: 12px;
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
    gap: 6px;
    font-size: 16px;
    font-weight: 700;
  }
  .sub {
    font-size: 12px;
    color: var(--color-text-2);
  }
  .pills {
    display: flex;
    flex-wrap: wrap;
    gap: 6px;
  }
  .pill {
    display: inline-flex;
    align-items: center;
    gap: 5px;
    padding: 5px 9px;
    border-radius: 10px;
    background: var(--color-fill);
    color: var(--color-text-2);
    font-size: 12px;
    font-weight: 600;
  }
  .pill.dark {
    color: var(--color-text);
  }
  .eyebrow {
    font-size: 12px;
    font-weight: 600;
    letter-spacing: 0.06em;
    color: var(--color-text-3);
  }
  .form {
    display: flex;
    flex-direction: column;
    gap: 8px;
  }
  .form label {
    display: flex;
    flex-direction: column;
    gap: 4px;
    font-size: 12px;
    color: var(--color-text-3);
  }
  .form input {
    height: 40px;
    padding: 0 12px;
    border: none;
    border-radius: 12px;
    background: var(--color-fill);
    color: var(--color-text);
    font-size: 14px;
  }
  .loading {
    display: flex;
    flex-direction: column;
    gap: 8px;
  }
  .failed {
    display: flex;
    flex-direction: column;
    align-items: center;
    gap: 8px;
    padding: 24px;
    border-radius: 12px;
    background: var(--color-card);
    text-align: center;
  }
  .failed p {
    font-size: 13px;
    color: var(--color-text-2);
  }
  .acts {
    display: flex;
    gap: 8px;
  }
</style>
