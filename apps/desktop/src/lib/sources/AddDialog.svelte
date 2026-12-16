<script lang="ts">
  import { goto } from '$app/navigation';
  import { api, challengeOf, errorText } from '$lib/api';
  import Button from '$lib/ds/components/Button.svelte';
  import Icon from '$lib/ds/components/Icon.svelte';
  import IconSquare from '$lib/ds/components/IconSquare.svelte';
  import Sheet from '$lib/ds/components/Sheet.svelte';
  import SourceIcon from '$lib/manga/SourceIcon.svelte';
  import { mediaApi } from '$lib/media';
  import { serversApi } from '$lib/media/servers';
  import { suwayomiApi } from '$lib/media/suwayomi';
  import type { PluginRepoPreview, StremioPreview } from '$lib/media/types';
  import { novelsApi } from '$lib/novels';
  import { passCheck } from '$lib/novels/challenge';
  import { explainRepoFailure, repoLinkMessage, type RepoField } from '$lib/repoLink';
  import { ui } from '$lib/stores/ui.svelte';
  import { yorinServerApi } from '$lib/yorinserver';
  import { readServerRepo } from '$lib/yorinserver/repoLink';
  import type { ServerFamily } from '$lib/yorinserver/types';
  import { yorinServer } from '$lib/yorinserver/store.svelte';
  import { installMany, KIND_TAG, type AvailableItem, type InstallState } from './available';
  import { langLabel, mangaAvailable, mediaAvailable, novelAvailable } from './builders';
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
  import { groupAvailable, tickedIds, VISIBLE_ROWS } from './group';
  import { sourceLanguages } from './languages.svelte';
  import { sameRepo } from './manage';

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
  const url = $derived(text.trim());
  let kind = $state<LinkKind>('unknown');
  /** What the link answered, when it was fetched to tell its kind (says whose APK extensions it has). */
  let fetched = $state<string | null>(null);
  let addon = $state<StremioPreview | null>(null);
  let plugin = $state<PluginRepoPreview | null>(null);
  let working = $state(false);
  let error = $state<string | null>(null);
  /** The browser check a novel repository is behind (it is saved anyway); "Pass the check" opens it and adds again. */
  let checkUrl = $state<string | null>(null);

  // A repo that was added: its name, whether it is signed, and what to pick.
  let added = $state<{ name: string; url: string; signed: boolean | null; items: AvailableItem[] } | null>(
    null,
  );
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
  const mihonLink = $derived(kind === 'unsupported' && !!url && apkFamily(url, fetched) === 'mihon');
  const aniyomiLink = $derived(kind === 'unsupported' && !!url && apkFamily(url, fetched) === 'aniyomi');
  /** Set by `analyse` when the shared rules (contracts/fixtures/yorin-server/repo-links.json) say CloudStream. */
  let cloudstreamUrl = $state<string | null>(null);
  const serverFamily = $derived<ServerFamily | null>(
    cloudstreamUrl ? 'cloudstream' : aniyomiLink ? 'aniyomi' : mihonLink ? 'mihon' : null,
  );
  const serverCloudstreamOn = $derived(!!yorinServer.view?.prefs.cloudstream);

  async function addToServer() {
    if (serverFamily) return addServerRepo(serverFamily);
  }

  /** Mihon, CloudStream and Aniyomi repositories: added to the server, then their page lists the extensions to install. */
  async function addServerRepo(family: ServerFamily) {
    working = true;
    error = null;
    try {
      const address = family === 'cloudstream' ? (cloudstreamUrl ?? url) : url;
      const r = await yorinServerApi.addRepo(family, address);
      await onchanged();
      ui.toast({ title: `Added ${r.name}`, detail: 'Pick the extensions to install.', tone: 'success' });
      open = false;
      void goto(`/yorin-server/repo?family=${family}&url=${encodeURIComponent(r.url)}`);
    } catch (e) {
      error = errorText(e);
    } finally {
      working = false;
    }
  }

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
  $effect(() => {
    const value = url;
    const mine = ++seq;
    addon = plugin = added = null;
    fetched = null;
    error = null;
    checkUrl = null;
    picked = {};
    states = {};
    working = false;
    kind = looksLikeLink(value) ? detectLink(value) : 'unknown';
    cloudstreamUrl = null;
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
      kind = k;
      if (k === 'skystreamRepo' || k === 'unknown') {
        // CloudStream repositories share repo.json with SkyStream's: the shared rules tell them apart.
        const read = await readServerRepo(value, (u) => mediaApi.linkText(u).catch(() => null));
        if (mine !== seq) return;
        if (read.kind === 'cloudstream') {
          cloudstreamUrl = read.repoUrl ?? value;
          return;
        }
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

  async function addRepo() {
    working = true;
    error = null;
    checkUrl = null;
    try {
      if (kind === 'mangaRepo' || kind === 'aidokuList') {
        const r = await api.addRepo(url);
        const exts = (await api.extensions(true)).filter((e) => sameRepo(e.repoUrl, r.url));
        added = { name: r.name, url: r.url, signed: true, items: mangaAvailable(exts, [r]) };
      } else if (kind === 'mediaRepo') {
        const r = await mediaApi.addRepo(url);
        const exts = (await mediaApi.extensions(true)).filter((e) => sameRepo(e.repoUrl, r.url));
        added = {
          name: r.name || host,
          url: r.url,
          signed: r.kind !== 'zangetsu',
          items: mediaAvailable(exts, [r]),
        };
      } else if (kind === 'novelRepo') {
        const r = await novelsApi.addRepo(url);
        const plugins = (await novelsApi.catalog(true)).plugins.filter((p) => sameRepo(p.repository, r.url));
        added = { name: r.name || host, url: r.url, signed: null, items: novelAvailable(plugins, [r]) };
      }
      await onchanged();
      if (added) {
        const g = groupAvailable(added.items, [...sourceLanguages.value, 'all']);
        picked = Object.fromEntries(tickedIds(g).map((id) => [id, true as const]));
      }
    } catch (e) {
      const check = kind === 'novelRepo' ? challengeOf(e) : null;
      if (check) {
        // The repository is saved: its row offers the check too.
        checkUrl = check.url || (check.host ? `https://${check.host}/` : null);
        error = `${check.host || host} needs a quick check before it shows its plugins.`;
        await onchanged();
      } else {
        const why = explainRepoFailure(url, field(kind), e);
        if (why.kind === 'mihon' && serverReady) {
          await addServerRepo('mihon');
          return;
        }
        error = why.text;
      }
    } finally {
      working = false;
    }
  }

  const grouped = $derived(added ? groupAvailable(added.items, [...sourceLanguages.value, 'all']) : null);
  const mine = $derived(grouped?.sections.filter((s) => s.open) ?? []);
  const mineItems = $derived(mine.flatMap((s) => s.sources) as AvailableItem[]);
  const folded = $derived(grouped?.sections.filter((s) => !s.open) ?? []);
  const shownRows = $derived(mineItems.slice(0, VISIBLE_ROWS + 1));
  const pickedItems = $derived((added?.items ?? []).filter((i) => picked[i.id] && !i.installed));
  const allPicked = $derived(mineItems.length > 0 && mineItems.every((i) => picked[i.id]));

  function toggle(i: AvailableItem) {
    if (installing) return;
    if (picked[i.id]) {
      const { [i.id]: _, ...rest } = picked;
      picked = rest;
    } else picked = { ...picked, [i.id]: true };
  }
  const selectAll = () =>
    (picked = allPicked ? {} : Object.fromEntries(mineItems.map((i) => [i.id, true as const])));

  async function installPicked() {
    const list = pickedItems;
    if (!list.length) return finish();
    installing = true;
    const failed = await installMany(list, (id, st) => (states = { ...states, [id]: st }));
    installing = false;
    await onchanged();
    if (failed.length) {
      ui.toast({
        title: `Could not install ${failed.length === 1 ? failed[0]!.item.name : `${failed.length} sources`}`,
        detail: errorText(failed[0]!.error),
        tone: 'danger',
      });
      picked = Object.fromEntries(failed.map((f) => [f.item.id, true as const]));
      return;
    }
    ui.toast({
      title: list.length === 1 ? `Installed ${list[0]!.name}` : `Installed ${list.length} sources`,
      detail: `From ${added?.name}`,
      tone: 'success',
    });
    open = false;
  }
  function finish() {
    if (added) ui.toast({ title: `Added ${added.name}`, tone: 'success' });
    open = false;
  }

  async function installAddon() {
    working = true;
    error = null;
    try {
      const a = await mediaApi.installAddon(url);
      await onchanged();
      ui.toast({ title: addon?.replaces ? `${a.name} updated` : `${a.name} added`, tone: 'success' });
      open = false;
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
      ui.toast({
        title: list.length === 1 ? `${list[0]?.name} added` : `${list.length} repositories added`,
        detail: failed ? `${failed} provider${failed === 1 ? '' : 's'} could not be downloaded` : undefined,
        tone: failed ? 'danger' : 'success',
      });
      open = false;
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
      let done: string;
      if (kind === 'jellyfinServer') done = (await serversApi.add(url, user, password)).name;
      else if (kind === 'suwayomiServer') done = (await suwayomiApi.add(name, url, user, password)).name;
      else {
        const saved = await novelsApi.opdsServerSave(null, name, url, user, password);
        done = saved.server.name;
      }
      password = '';
      await onchanged();
      ui.toast({ title: `${done} added`, tone: 'success' });
      open = false;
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
  const isRepo = $derived(REPO_KINDS.includes(kind));
  const mark = $derived(kind === 'mediaRepo' ? 'M' : kind === 'novelRepo' ? 'N' : 'R');
  const CLOUDSTREAM_LINE =
    "This is a CloudStream repository. CloudStream extensions are Android code made for the CloudStream app, and Yorin can't run them without the Yorin server. Yorin runs Nuvio and SkyStream plugins.";
  const unsupportedLine = $derived(repoLinkMessage(apkFamily(url, fetched), 'manga'));
  const showUnknown = $derived(
    !!url && !working && !addon && !plugin && (kind === 'unknown' || !looksLikeLink(url)),
  );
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

<Sheet bind:open label="Add" width={560}>
  <div class="dlg">
    <h2 class="t-title3">Add</h2>

    <div class="field" class:bad={!!error}>
      <Icon name="search" size={16} />
      <input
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
    <p class="hint">
      One box for everything: repos, add-ons, plugin lists and servers. Yorin works out what the link is.
    </p>

    {#if working && !added && !addon && !plugin}
      <p class="hint">Looking at the link…</p>
    {/if}

    {#if isRepo && !added}
      <div class="card">
        <div class="head">
          <span class="mono">{mark}</span>
          <span class="main">
            <span class="name">{host}</span>
            <span class="sub">{kindLabel(kind)}</span>
          </span>
        </div>
        <p class="hint">Yorin adds the repo, then you pick which of its sources to install.</p>
        <Button variant="mode" full loading={working} onclick={() => void addRepo()}>Add repo</Button>
      </div>
    {/if}

    {#if added && grouped}
      <div class="card">
        <div class="head">
          <span class="mono">{added.name.slice(0, 1).toUpperCase()}</span>
          <span class="main">
            <span class="name">{added.name}</span>
            <span class="sub">{kindLabel(kind)} · {grouped.total} sources</span>
          </span>
        </div>
        <div class="pills">
          {#if added.signed === true}
            <span class="pill ok"><Icon name="verified" size={12} stroke={2.4} /> Signed</span>
          {:else if added.signed === false}
            <span class="pill warn">Unverified</span>
          {/if}
          <span class="pill">Works on this computer</span>
          {#if grouped.leftOut}<span class="pill">{grouped.leftOut} left out: they don't run here</span>{/if}
        </div>
      </div>

      {#if mineItems.length}
        <div class="sech">
          <span class="eyebrow">PICK WHAT TO INSTALL</span>
          <button type="button" class="link" onclick={selectAll}>
            {allPicked ? 'Select none' : `Select all ${mineItems.length}`}
          </button>
        </div>
        <div class="pills">
          {#each mine as s (s.lang)}
            <span class="pill dark">{langLabel(s.lang)} {s.count}</span>
          {/each}
          {#if folded.length}
            <span class="pill">+ {folded.length} {folded.length === 1 ? 'language' : 'languages'}</span>
          {/if}
        </div>
        <div class="list">
          {#each shownRows.slice(0, VISIBLE_ROWS) as i (i.id)}
            {@const st = states[i.id]}
            <!-- svelte-ignore a11y_click_events_have_key_events, a11y_no_static_element_interactions -->
            <div class="prow" onclick={() => toggle(i)}>
              <span
                class="check"
                class:on={!!picked[i.id]}
                role="checkbox"
                aria-checked={!!picked[i.id]}
                aria-label={i.name}
              >
                {#if picked[i.id]}<Icon name="check" size={12} stroke={3} />{/if}
              </span>
              <SourceIcon src={i.iconUrl} name={i.name} size={34} />
              <span class="main">
                <span class="name">
                  {i.name}
                  {#if i.popular}<span class="tag">POPULAR</span>{/if}
                </span>
                <span class="sub">{KIND_TAG[i.kind]} · {langLabel(i.lang)}</span>
              </span>
              {#if st === 'installing'}<span class="sub">Installing…</span>{:else if st === 'done'}<span
                  class="sub ok"
                >
                  Installed
                </span>{:else if st === 'failed'}<span class="sub bad">Failed</span>{/if}
            </div>
          {/each}
          {#if mineItems.length > VISIBLE_ROWS || folded.length}
            <button type="button" class="more" onclick={() => (onbig(added!.url), (open = false))}>
              <span>
                {mineItems.length > VISIBLE_ROWS
                  ? `${mineItems.length - VISIBLE_ROWS} more in these languages`
                  : `${folded.length} more ${folded.length === 1 ? 'language' : 'languages'}`}
              </span>
              <Icon name="forward" size={14} />
            </button>
          {/if}
        </div>
      {:else}
        <p class="hint">Nothing in your languages. Open the whole list to pick from other languages.</p>
        <Button variant="secondary" onclick={() => (onbig(added!.url), (open = false))}>
          Open the whole list
        </Button>
      {/if}

      <div class="actions">
        <Button variant="mode" size="lg" full loading={installing} onclick={() => void installPicked()}>
          {pickedItems.length ? `Install ${pickedItems.length}` : 'Done'}
        </Button>
        {#if pickedItems.length}
          <Button variant="ghost" disabled={installing} onclick={finish}>Only keep the repo</Button>
        {/if}
      </div>
    {/if}

    {#if addon}
      <div class="card">
        <div class="head">
          <SourceIcon src={addon.logo} name={addon.name} size={44} />
          <span class="main">
            <span class="name">{addon.name}</span>
            <span class="sub">
              Add-on · {addon.types.join(' and ') || 'movies and series'} · {addon.host}
            </span>
          </span>
        </div>
        {#if addon.description}<p class="desc">{addon.description}</p>{/if}
        <div class="pills">
          {#each addon.resources as r (r)}
            <span class="pill">
              {(
                {
                  catalog: 'Catalogs',
                  meta: 'Show info',
                  stream: 'Streams',
                  subtitles: 'Subtitles',
                } as Record<string, string>
              )[r] ?? r}
            </span>
          {/each}
        </div>
        {#if addon.configurationRequired}
          <p class="warnText">This add-on needs to be configured on its site first.</p>
        {/if}
        <Button variant="mode" full loading={working} onclick={() => void installAddon()}>
          {addon.replaces ? 'Update add-on' : 'Install add-on'}
        </Button>
      </div>
    {/if}

    {#if plugin}
      <div class="card">
        <div class="head">
          <span class="mono">{plugin.name.slice(0, 1).toUpperCase()}</span>
          <span class="main">
            <span class="name">{plugin.name}</span>
            <span class="sub">
              {kindLabel(kind)} ·
              {plugin.bundle.length
                ? `${plugin.bundle.length} repos in this list`
                : `${plugin.providers.length} ${plugin.providers.length === 1 ? 'provider' : 'providers'}`}
            </span>
          </span>
        </div>
        {#if plugin.description}<p class="desc">{plugin.description}</p>{/if}
        {#if plugin.providers.length}
          <div class="pills">
            {#each plugin.providers.slice(0, 8) as p (p.id)}<span class="pill">{p.name}</span>{/each}
            {#if plugin.providers.length > 8}<span class="pill">+ {plugin.providers.length - 8}</span>{/if}
          </div>
        {/if}
        <p class="hint">
          Providers are third-party code. They run in a sandbox, and each can be turned off in Sources.
        </p>
        <Button variant="mode" full loading={working} onclick={() => void addPlugin()}>
          {plugin.added ? 'Update repo' : 'Add repo'}
        </Button>
      </div>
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
            <span class="sub">{kindLabel(kind)}</span>
          </span>
        </div>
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
      </div>
    {/if}

    {#if serverFamily && serverRunning && (serverFamily !== 'cloudstream' || serverCloudstreamOn)}
      <p class="hint">
        {serverFamily === 'cloudstream'
          ? 'This is a CloudStream extension repository. Your Yorin server can run its extensions.'
          : serverFamily === 'aniyomi'
            ? 'This is an Aniyomi anime extension repository. Your Yorin server can run its extensions.'
            : 'This is a Mihon extension repository. Your Yorin server can run its extensions.'}
      </p>
      <Button variant="primary" size="sm" loading={working} onclick={() => void addToServer()}>
        Add to Yorin server
      </Button>
    {:else if serverFamily && hasServer}
      <p class="warnText">
        {serverRunning
          ? 'This is a CloudStream extension repository. Turn on CloudStream extensions in the Yorin server settings to add it.'
          : `This is ${serverFamily === 'cloudstream' ? 'a CloudStream' : serverFamily === 'aniyomi' ? 'an Aniyomi' : 'a Mihon'} extension repository. Your Yorin server runs these extensions; it is off.`}
      </p>
      <Button size="sm" onclick={openServerSettings}>
        {serverRunning ? 'Open Yorin server settings' : 'Turn on Yorin server'}
      </Button>
    {:else if cloudstreamUrl}
      <p class="warnText">{CLOUDSTREAM_LINE}</p>
    {:else if kind === 'unsupported' && url}
      <p class="warnText">{unsupportedLine}</p>
    {:else if showUnknown && !error}
      <p class="hint">{UNKNOWN_LINK_LINE}</p>
    {/if}
    {#if error}<p class="err" role="alert">{error}</p>{/if}
    {#if checkUrl}
      <Button size="sm" variant="secondary" onclick={() => void passRepoCheck()}>Pass the check</Button>
    {/if}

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
  .mono {
    width: 44px;
    height: 44px;
    flex: none;
    display: grid;
    place-items: center;
    border-radius: 12px;
    background: var(--mode-accent);
    color: var(--mode-on, #fff);
    font-size: 19px;
    font-weight: 800;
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
  .sub.ok {
    color: var(--sys-green);
  }
  .sub.bad {
    color: var(--sys-red);
  }
  .desc {
    font-size: 13px;
    color: var(--color-text-2);
    display: -webkit-box;
    -webkit-line-clamp: 3;
    line-clamp: 3;
    -webkit-box-orient: vertical;
    overflow: hidden;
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
  .pill.ok {
    background: color-mix(in srgb, var(--sys-green) 16%, transparent);
    color: var(--sys-green);
  }
  .pill.warn {
    background: color-mix(in srgb, var(--sys-orange) 18%, transparent);
    color: var(--sys-orange);
  }
  .eyebrow {
    font-size: 12px;
    font-weight: 600;
    letter-spacing: 0.06em;
    color: var(--color-text-3);
  }
  .sech {
    display: flex;
    align-items: center;
    justify-content: space-between;
    margin-top: 4px;
  }
  .link {
    border: none;
    background: none;
    padding: 0;
    color: var(--mode-accent);
    font-size: 13px;
    font-weight: 600;
  }
  .list {
    border-radius: 16px;
    background: var(--color-card);
    box-shadow: inset 0 0 0 1px var(--color-hairline);
    overflow: hidden;
  }
  .prow {
    display: flex;
    align-items: center;
    gap: 12px;
    padding: 9px 14px;
    border-bottom: 1px solid var(--color-hairline);
  }
  .prow:hover {
    background: var(--color-hover);
  }
  .check {
    flex: none;
    display: grid;
    place-items: center;
    width: 22px;
    height: 22px;
    border-radius: 50%;
    border: 2px solid var(--color-text-3);
    color: var(--mode-on, #fff);
  }
  .check.on {
    border-color: var(--mode-accent);
    background: var(--mode-accent);
  }
  .tag {
    height: 17px;
    display: inline-flex;
    align-items: center;
    padding: 0 6px;
    border-radius: 6px;
    font-size: 10px;
    font-weight: 700;
    letter-spacing: 0.04em;
    background: color-mix(in srgb, var(--mode-accent) 16%, transparent);
    color: var(--mode-accent);
  }
  .more {
    display: flex;
    justify-content: space-between;
    align-items: center;
    width: 100%;
    padding: 12px 14px;
    border: none;
    background: none;
    color: var(--color-text-2);
    font: inherit;
    font-size: 14px;
  }
  .more:hover {
    background: var(--color-hover);
    color: var(--color-text);
  }
  .actions {
    position: sticky;
    bottom: calc(clamp(18px, 3vh, 28px) * -1);
    display: flex;
    flex-direction: column;
    gap: 6px;
    margin: 4px calc(clamp(18px, 3vh, 28px) * -1) calc(clamp(18px, 3vh, 28px) * -1);
    padding: 14px clamp(18px, 3vh, 28px) clamp(18px, 3vh, 28px);
    background: linear-gradient(to bottom, transparent, var(--color-bg) 28%);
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
</style>
