/**
 * What a pasted link or deep link is across every source format (`contracts/fixtures/sources/format-links.json`, rules
 * 1 to 5; docs/sources-everywhere.md). Pure, like `detectLink`, which it falls back to; the Add dialog uses it before
 * the kind steps. `FORMATS` is this computer's column of the status table: flip an entry to `works` in the change that
 * lands the format (a test compares it with the fixture).
 */
import { apkFamily, detectLink, type LinkKind } from './detect';

export type FormatStatus = 'works' | 'server' | 'missing' | 'never';

export interface DetectedFormat {
  /** A format id (`sora`, `hayase`, `tsundoku`, `mihon` ...), `server` for a server link, or null. */
  format: string | null;
  repoUrl: string | null;
  /** True when `detectLink` answered (informational, `via` in the fixture). */
  viaDetectLink?: boolean;
}

export interface FormatInfo {
  id: string;
  name: string;
  status: FormatStatus;
  /** Shown instead of adding anything when the format is not `works`. */
  message: string;
}

const row = (id: string, name: string, status: FormatStatus): FormatInfo => ({
  id,
  name,
  status,
  message: `${name} don't run on this device yet`,
});

/** Desktop: Mihon, Aniyomi and CloudStream run through a connected Yorin server. */
export const FORMATS: readonly FormatInfo[] = [
  row('mihon', 'Mihon extensions', 'server'),
  row('aniyomi', 'Aniyomi extensions', 'server'),
  row('cloudstream', 'CloudStream repositories', 'server'),
  row('yorin-js', 'Yorin JS repositories', 'works'),
  row('stremio', 'Stremio add-ons', 'works'),
  row('nuvio', 'Nuvio providers', 'works'),
  row('lnreader', 'LNReader plugins', 'works'),
  row('aidoku', 'Aidoku sources', 'works'),
  // Kotatsu, Shosetsu and Tsundoku run on the Yorin server's JVM host (`hosted.*`, `novel: true` sources).
  row('tsundoku', 'Tsundoku extensions', 'works'),
  row('sora', 'Sora modules', 'works'),
  row('hayase', 'Hayase extensions', 'works'),
  row('paperback', 'Paperback repositories', 'works'),
  row('mana', 'Mana sources', 'works'),
  row('seanime', 'Seanime extensions', 'works'),
  row('ireader', 'IReader repositories', 'works'),
  row('kotatsu', 'Kotatsu parsers', 'works'),
  row('shosetsu', 'Shosetsu repositories', 'works'),
  row('suwatte', 'Suwatte runners', 'works'),
  { id: 'echo', name: 'Echo extensions', status: 'never', message: 'Needs a music player, not in Yorin yet' },
];

export const formatInfo = (id: string): FormatInfo | undefined => FORMATS.find((f) => f.id === id);

const FORMAT_SCHEMES = [
  'aidoku',
  'paperback',
  'mana',
  'suwatte',
  'hayase',
  'shosetsu',
  'lnreader',
  'aniyomi',
];
const UNWRAP_SCHEMES = ['tachiyomi', 'mihon', 'yorin'];
const KIND_FORMAT: Partial<Record<LinkKind, string>> = {
  aidokuList: 'aidoku',
  novelRepo: 'lnreader',
  nuvioRepo: 'nuvio',
  stremioAddon: 'stremio',
  skystreamRepo: 'cloudstream',
  mangaRepo: 'yorin-js',
  mediaRepo: 'yorin-js',
  jellyfinServer: 'server',
  opdsServer: 'server',
  suwayomiServer: 'server',
};

function urlParam(url: string): string | null {
  const q = url.indexOf('?');
  if (q < 0) return null;
  for (const part of (url.slice(q + 1).split('#')[0] ?? '').split('&')) {
    const [k, ...v] = part.split('=');
    if (k === 'url' || k === 'list') {
      try {
        return decodeURIComponent(v.join('=').replace(/\+/g, ' '));
      } catch {
        return v.join('=');
      }
    }
  }
  return null;
}

/** Rule 4: a JSON body that names a format by its shape. */
function byBody(body: string): string | null {
  let v: unknown;
  try {
    v = JSON.parse(body);
  } catch {
    return null;
  }
  if (Array.isArray(v)) {
    const entries = v as Record<string, unknown>[];
    const objects = entries.every((e) => e && typeof e === 'object');
    if (v.length && objects && entries.every((e) => 'type' in e && 'code' in e)) return 'hayase';
    // A Seanime marketplace: a list of manifests (`id`, `type` and `manifestURI` or `payloadURI`).
    if (
      v.length &&
      objects &&
      entries.every((e) => 'id' in e && 'type' in e) &&
      entries.some((e) => 'manifestURI' in e || 'payloadURI' in e)
    )
      return 'seanime';
    const mihon = entries.filter((e) => e && typeof e === 'object' && 'pkg' in e && 'apk' in e);
    if (mihon.length) {
      if (
        mihon.some(
          (e) =>
            'jar' in e || /^IReader:/.test(String(e.name ?? '')) || /^ireader\./.test(String(e.pkg ?? '')),
        )
      )
        return 'ireader';
      if (
        mihon.some(
          (e) =>
            /^Tsundoku:/.test(String(e.name ?? '')) ||
            ((e.sources as Record<string, unknown>[] | undefined) ?? []).some(
              (s) => s && s.isNovelSource === true,
            ),
        )
      )
        return 'tsundoku';
    }
    return null;
  }
  if (!v || typeof v !== 'object') return null;
  const o = v as Record<string, unknown>;
  if ('sourceName' in o && ('scriptUrl' in o || 'searchBaseUrl' in o)) return 'sora';
  if (Array.isArray(o.extensions) && 'manifestVersion' in o) return 'hayase';
  if ('builtWith' in o && Array.isArray(o.sources)) return 'paperback';
  if ('repositoryName' in o && Array.isArray(o.sources)) return 'mana';
  if ('manifestURI' in o && /-provider$/.test(String(o.type ?? ''))) return 'seanime';
  if (Array.isArray(o.runners)) return 'suwatte';
  if (Array.isArray(o.sources) && ('listName' in o || 'catalogVersion' in o)) return 'suwatte';
  if (Array.isArray(o.scripts) && Array.isArray(o.libraries)) return 'shosetsu';
  return null;
}

export function detectFormat(url: string, fetched?: string | null): DetectedFormat {
  const text = url.trim();
  const scheme = /^([a-zA-Z][a-zA-Z0-9+.-]*):/.exec(text)?.[1]?.toLowerCase();
  if (scheme && FORMAT_SCHEMES.includes(scheme)) return { format: scheme, repoUrl: urlParam(text) };
  let link = text;
  if (scheme && UNWRAP_SCHEMES.includes(scheme)) link = urlParam(text) ?? text;
  else {
    const path = link.split(/[?#]/)[0] ?? '';
    if (/\.jar$/i.test(path)) return { format: 'kotatsu', repoUrl: link };
    if (/\.eapk$/i.test(path)) return { format: 'echo', repoUrl: link };
    if (/\/versioning\.json$/i.test(path))
      return { format: 'paperback', repoUrl: path.replace(/\/versioning\.json$/i, '') };
    if (fetched) {
      const f = byBody(fetched);
      if (f) return { format: f, repoUrl: link };
    }
  }
  const kind = detectLink(link, fetched ?? null);
  const format = kind === 'unsupported' ? apkFamily(link, fetched ?? null) : (KIND_FORMAT[kind] ?? null);
  return { format, repoUrl: format ? link : null, viaDetectLink: true };
}

/** The address behind a format deep link (`hayase://…?url=`), or the text itself when it is no such link. */
export function unwrapFormatLink(text: string): string {
  // `mihon://extension-store?url=…` and `tachiyomi://add-repo?url=…`: the repository is the address.
  const scheme = /^([a-zA-Z][a-zA-Z0-9+.-]*):/.exec(text.trim())?.[1]?.toLowerCase();
  if (scheme === 'mihon' || scheme === 'tachiyomi') {
    const repo = urlParam(text.trim())?.trim();
    if (repo) return repo;
  }
  const found = detectFormat(text);
  return !found.viaDetectLink && found.format && found.repoUrl ? found.repoUrl : text;
}

/** What the Add sheet says when a page is no source repository (the same words on every platform). */
export const NO_INDEX_MESSAGE =
  "That page isn't a source repository: Yorin found no index on it. Paste the repository's index link (the .json file) instead.";
const KOTATSU_SITES_MESSAGE =
  'That is a list of Kotatsu sites, not a parsers file. Paste a Kotatsu parsers link: the .jar file, or the GitHub page of the parsers.';
const KOTATSU_CATALOG_MESSAGE =
  'That is a catalog of Kotatsu parser repositories, not one repository. Open one of them and paste its link.';
const KOTATSU_NO_FILE_MESSAGE =
  'That repository publishes no parsers file Yorin can install. Paste a link to a Kotatsu parsers .jar file instead.';
const KOTATSU_TSUKI_MESSAGE =
  "That repository's parsers are built for Usagi (Tsuki), which Yorin can't run. Paste a link to a Kotatsu parsers .jar file instead.";
const ADDON_LIST_MESSAGE =
  'That page lists several add-ons, not one. Open the add-on you want and paste its manifest link.';

/** A JSON body that is a Kotatsu list of sites or a catalog of parser repositories: a clear message, never an add. */
export function bodyNotice(body: string | null | undefined): string | null {
  if (!body) return null;
  let v: unknown;
  try {
    v = JSON.parse(body);
  } catch {
    return null;
  }
  if (!v || typeof v !== 'object' || Array.isArray(v)) return null;
  const o = v as Record<string, unknown>;
  if (Array.isArray(o.repos) && 'generatedAt' in o) return KOTATSU_CATALOG_MESSAGE;
  if (Array.isArray(o.sites) && !('sources' in o)) return KOTATSU_SITES_MESSAGE;
  return null;
}

/**
 * A repository is shared as its folder or its page (which may answer HTML or 404): the index file inside it, tried in
 * order and accepted only when its JSON has a format's shape. A trailing slash or a pasted index file name is handled.
 */
const FOLDER_INDEX_FILES = [
  'versioning.json',
  'sources.json',
  'runners.json',
  'index.json',
  'index.min.json',
  'manifest.json',
  'marketplace.json',
  'Marketplace/Main.json',
  'marketplace/main.json',
  'repo.json',
  'plugins.min.json',
];

export type FetchText = (url: string) => Promise<string | null>;
export type PageHit = { format: string; url: string; body: string } | { notice: string };

/** At most this many requests answer for one pasted link (a repository page asks the forge API, the README and guesses). */
export const PAGE_BUDGET = 32;

interface Forge {
  owner: string;
  repo: string;
  raw: (branch: string, path: string) => string;
  head: string;
  pages: string;
  api: string;
  release: string;
  /** The field of the API answer that holds the project's own site. */
  siteKey: string;
}

/** A GitHub, GitLab or Codeberg repository page: where its raw files, Pages site and API are. */
export function forgeOf(link: string): Forge | null {
  const m =
    /^https?:\/\/(?:www\.)?(github\.com|gitlab\.com|codeberg\.org|codefloe\.com)\/([^/?#]+)\/([^/?#]+?)(?:\.git)?\/?(?:[?#].*)?$/i.exec(
      link.trim(),
    );
  if (!m) return null;
  const [, host, owner, repo] = m as unknown as [string, string, string, string];
  const o = owner.toLowerCase();
  switch (host.toLowerCase()) {
    case 'github.com':
      return {
        owner,
        repo,
        head: 'HEAD',
        raw: (b, p) => `https://raw.githubusercontent.com/${owner}/${repo}/${b}/${p}`,
        pages: `https://${o}.github.io/${repo}`,
        api: `https://api.github.com/repos/${owner}/${repo}`,
        release: `https://api.github.com/repos/${owner}/${repo}/releases/latest`,
        siteKey: 'homepage',
      };
    case 'gitlab.com':
      return {
        owner,
        repo,
        head: 'HEAD',
        raw: (b, p) => `https://gitlab.com/${owner}/${repo}/-/raw/${b}/${p}`,
        pages: `https://${o}.gitlab.io/${repo}`,
        api: `https://gitlab.com/api/v4/projects/${encodeURIComponent(`${owner}/${repo}`)}`,
        release: `https://gitlab.com/api/v4/projects/${encodeURIComponent(`${owner}/${repo}`)}/releases/permalink/latest`,
        siteKey: '',
      };
    default: {
      // Codeberg and other Forgejo or Gitea hosts share their addresses; only Codeberg has a Pages domain.
      const h = host.toLowerCase();
      return {
        owner,
        repo,
        head: 'main',
        raw: (b, p) => `https://${h}/${owner}/${repo}/raw/branch/${b}/${p}`,
        pages: h === 'codeberg.org' ? `https://${o}.codeberg.page/${repo}` : '',
        api: `https://${h}/api/v1/repos/${owner}/${repo}`,
        release: `https://${h}/api/v1/repos/${owner}/${repo}/releases/latest`,
        siteKey: 'website',
      };
    }
  }
}

/** The folders a GitHub repository page may serve an index from (kept for callers of pass 1). */
export function githubPageRoots(link: string): string[] | null {
  const f = forgeOf(link);
  if (!f || !/github\.com/i.test(link)) return null;
  return [
    f.raw('HEAD', '').replace(/\/$/, ''),
    f.raw('repo', '').replace(/\/$/, ''),
    f.raw('gh-pages', '').replace(/\/$/, ''),
    f.pages,
  ];
}

/** What a file's body is: a format hit (never Mihon or Aniyomi: the index.pb work owns them), a notice, or nothing. */
function judge(url: string, body: string | null): PageHit | null {
  // A template still naming `<your-username>` is not a repository; the built index is elsewhere.
  if (!body || /https:\/\/<your/i.test(body)) return null;
  const found = detectFormat('https://probe.invalid/index', body);
  // A Paperback repository's source metadata (`websiteBaseURL`) reads like an Aidoku list; its built index is elsewhere.
  const metadata = found.format === 'aidoku' && body.includes('"websiteBaseURL"');
  if (found.format && !metadata && !['mihon', 'aniyomi', 'server'].includes(found.format))
    return { format: found.format, url, body };
  const notice = bodyNotice(body);
  return notice ? { notice } : null;
}

const FILE_HINT = /index|plugins|manifest|sources|versioning|repo|marketplace|runners/i;
const PAGES_HOST = /\.github\.io$|\.gitlab\.io$|\.codeberg\.page$/;
const DEEP_LINK =
  /(?:paperback|mana|mihon|tachiyomi|aniyomi|aidoku|cloudstreamrepo):\/\/[^\s"'<>)\]\\`]*?[?&](?:amp;)?(?:url|repo)=(https?[^\s"'<>)\]\\`&]+)/gi;

export interface DerivedLinks {
  /** Index files to ask. */
  files: string[];
  /** Pages sites and the folders that deep links name. */
  folders: string[];
  /** The folders a format deep link names, ahead of the others. */
  deep: string[];
  /** Mihon's protobuf indexes (`index.pb`), which are not text: taken as they are. */
  stores: string[];
  jars: string[];
  /** Other repositories of the same owner whose releases page is linked (`owner/repo`). */
  releases: string[];
}

function tidy(raw: string): string | null {
  let u = raw.replace(/[.,;:*]+$/, '');
  if (/%2F/i.test(u)) {
    try {
      u = decodeURIComponent(u).replace(/&.*$/, '');
    } catch {
      return null;
    }
  }
  return u.replace(/[?#].*$/, '');
}

const ownerOf = (u: string): string | null =>
  /^https?:\/\/(?:raw\.githubusercontent\.com|github\.com|gitlab\.com|codeberg\.org)\/([^/]+)\//i
    .exec(u)?.[1]
    ?.toLowerCase() ??
  /^https?:\/\/([^./]+)\.(?:github|gitlab)\.io\//i.exec(u)?.[1]?.toLowerCase() ??
  null;

/**
 * Links in a README, a homepage or a page that point at an index file or a Pages site, in order of promise. An APK
 * index is only followed to the page's own `owner` (a fork's README often still links the project it came from).
 */
export function derivedLinks(
  text: string | null | undefined,
  skip: string[] = [],
  owner: string | null = null,
): DerivedLinks {
  const d: DerivedLinks = { files: [], folders: [], deep: [], stores: [], jars: [], releases: [] };
  if (!text) return d;
  const named = new Set<string>();
  for (const m of text.matchAll(DEEP_LINK)) {
    const u = tidy(m[1] ?? '');
    if (u) named.add(u.replace(/\/+$/, ''));
  }
  const seen = new Set<string>(skip);
  // A link inside another link's parameter (`…?r=aniyomi://add-repo?url=https://…`) is a link of its own.
  const spread = text.replace(/=(?=https?(?::|%3A))/gi, '= ');
  for (const raw of spread.match(/https?(?::\/\/|%3A%2F%2F)[^\s"'<>)\]\\`]+/gi) ?? []) {
    const u = tidy(raw);
    if (!u || seen.has(u) || /shields\.io|badge|\.(svg|png|jpe?g|gif|webp|md|js|ts|css)$/i.test(u)) continue;
    seen.add(u);
    const host = /^https?:\/\/([^/]+)/i.exec(u)?.[1]?.toLowerCase() ?? '';
    const own = !owner || !ownerOf(u) || ownerOf(u) === owner.toLowerCase();
    const releases = /^https?:\/\/github\.com\/([^/]+)\/([^/]+)\/releases\/?$/i.exec(u);
    if (releases) {
      if (own) d.releases.push(`${releases[1]}/${releases[2]}`);
    } else if (/\.jar$/i.test(u) && /\/(releases\/download|raw)\//.test(u)) {
      if (!APP_JAR.test(u)) d.jars.push(u);
    } else if (/\/index\.pb$/i.test(u)) {
      if (own) d.stores.push(u);
    } else if (/\.json$/i.test(u)) {
      if (/(package|tsconfig|composer|lock)\.json$/i.test(u)) continue;
      const raw = /^https?:\/\/github\.com\/[^/]+\/[^/]+\/raw\//i.test(u);
      if (/\/index\.min\.json$/i.test(u) && !own) continue;
      if (
        raw ||
        named.has(u) ||
        /raw\.githubusercontent\.com|\.github\.io|\.gitlab\.io|\.codeberg\.page|gitlab\.com|codeberg\.org|githubusercontent/.test(
          host,
        )
      )
        d.files.push(u);
    } else if (named.has(u.replace(/\/+$/, ''))) d.deep.push(u.replace(/\/+$/, ''));
    else if (PAGES_HOST.test(host)) d.folders.push(u.replace(/\/+$/, ''));
  }
  d.files.sort((a, b) => Number(FILE_HINT.test(b)) - Number(FILE_HINT.test(a)));
  return d;
}

interface Asset {
  name: string;
  size: number;
  url: string;
}

function assetsOf(body: string | null | undefined): Asset[] {
  try {
    const v = JSON.parse(body ?? 'null') as { assets?: unknown } | null;
    if (!Array.isArray(v?.assets)) return [];
    return (v.assets as Record<string, unknown>[]).flatMap((a) => {
      const url = a?.browser_download_url;
      if (typeof url !== 'string') return [];
      return [
        {
          name: typeof a.name === 'string' ? a.name : (url.split('/').pop() ?? ''),
          size: typeof a.size === 'number' ? a.size : 0,
          url,
        },
      ];
    });
  } catch {
    return [];
  }
}

/** A Mihon or Aniyomi extension's own `.jar`: never a parsers file. */
const APP_JAR = /(^|\/)(tachiyomi|aniyomi)-[^/]*\.jar$/i;

/** The `.jar` asset a forge's latest-release answer lists: the largest when it has several. */
export function releaseJar(body: string | null | undefined): string | null {
  const jars = assetsOf(body).filter((a) => /\.jar$/i.test(a.name) && !APP_JAR.test(a.name));
  if (jars.length) return jars.reduce((best, a) => (a.size > best.size ? a : best)).url;
  const found = (body?.match(/https?:[^"'\s]+?\.jar/gi) ?? []).map((u) => u.replace(/\\\//g, '/'));
  return found.find((u) => !APP_JAR.test(u)) ?? null;
}

/**
 * A parsers library published as a zip of `classes.dex` (`parsers-*.zip`, `sources-*.zip`): the newest, by the
 * numbers in its name. The host loads it like a `.jar`.
 */
export function releaseBundle(body: string | null | undefined): string | null {
  const zips = assetsOf(body).filter((a) => /^(parsers|sources)[-_].*\.zip$/i.test(a.name));
  zips.sort((a, b) => a.name.localeCompare(b.name, 'en', { numeric: true }));
  return zips.pop()?.url ?? null;
}

function folderOf(link: string): string {
  return (link.trim().split(/[?#]/)[0] ?? '')
    .replace(
      /\/(versioning|sources|runners|index|index\.min|manifest|marketplace|repo|plugins\.min)\.json$/i,
      '',
    )
    .replace(/\/+$/, '');
}

/** The pages of a documentation site that hold its "add the repository" links. */
const DOC_PAGES = [
  'add-repo',
  'add-anime-repo',
  'add-manga-repo',
  'docs/guides/getting-started',
  'installation',
];
/** Folders Paperback builds publish their `versioning.json` in. */
const BUILD_FOLDERS = ['0.9/stable', '0.8/stable'];

const KOTATSU_REPO = /(kotatsu|kototoro)[-_ ]?(multi[-_ ])?parsers|manga parsers library/i;
const TSUKI_REPO = /\btsuki\b|\busagi app\b|\bfor usagi\b/i;

/** A Mihon or Aniyomi APK list: the store it names (`repo.json`'s `index_v2`), else the list itself. */
async function apkIndex(url: string, body: string | null, get: FetchText): Promise<PageHit | null> {
  if (!body) return null;
  const family = apkFamily(url, body);
  if (!family || !/"apk"\s*:/.test(body)) return null;
  if (family === 'mihon' && /\/index\.min\.json$/i.test(url)) {
    const store = storeOf(await get(url.replace(/index\.min\.json$/i, 'repo.json')));
    if (store) return { format: family, url: store, body: '' };
  }
  return { format: family, url, body };
}

/** The `index_v2` address of a Mihon `repo.json`. */
function storeOf(body: string | null): string | null {
  try {
    const v = JSON.parse(body ?? 'null') as { index_v2?: unknown } | null;
    return typeof v?.index_v2 === 'string' && /^https?:\/\//i.test(v.index_v2) ? v.index_v2 : null;
  } catch {
    return null;
  }
}

/**
 * Finds the index behind a pasted page. A non-forge page (a Pages site) is probed for its index files, its deep links
 * and its "add the repository" pages; a forge repository page asks its raw files, build folders and Pages site, the
 * published repository beside a source-code one, the forge API's project site and branches, the README and the latest
 * release (a `.jar` asset or a parsers zip is a Kotatsu parsers file). At most `PAGE_BUDGET` requests, in parallel,
 * and the first phase that finds something stops the rest; an answer of 403 or 429 only means less is known.
 * `pageBody` is what the link itself already answered; without it a non-forge page is asked.
 */
export async function resolveLink(
  link: string,
  fetchText: FetchText,
  pageBody?: string | null,
): Promise<PageHit | null> {
  let used = 0;
  const get: FetchText = async (u) => {
    if (used >= PAGE_BUDGET) return null;
    used += 1;
    try {
      return await fetchText(u);
    } catch {
      return null;
    }
  };
  const first = async (jobs: (() => Promise<PageHit | null>)[]) => {
    const results = await Promise.all(jobs.map((j) => j()));
    return results.find((r): r is PageHit => !!r && 'format' in r) ?? results.find((r) => r) ?? null;
  };
  const probeUrl = (u: string) => async () => judge(u, await get(u));
  const probeFiles = (folder: string, files: string[]) => files.map((f) => probeUrl(`${folder}/${f}`));
  const derived = async (d: DerivedLinks, home: string[], extra: string[]): Promise<PageHit | null> => {
    if (d.jars[0]) return { format: 'kotatsu', url: d.jars[0], body: '' };
    const quick = ['versioning.json', 'index.min.json'];
    const others = [...extra.filter((f) => !home.includes(f)), ...d.folders.slice(0, 2)];
    const jobs = [
      ...d.deep
        .slice(0, 2)
        .flatMap((f) => probeFiles(f, ['versioning.json', 'sources.json', 'index.min.json'])),
      ...home.flatMap((f) => probeFiles(f, quick)),
      ...d.files.slice(0, 3).map((u) => async () => {
        const body = await get(u);
        return judge(u, body) ?? (await apkIndex(u, body, get));
      }),
      ...others.flatMap((f) => probeFiles(f, quick)),
    ];
    const hit = jobs.length ? await first(jobs.slice(0, 8)) : null;
    if (hit) return hit;
    return d.stores[0] ? { format: 'mihon', url: d.stores[0], body: '' } : null;
  };

  const forge = forgeOf(link);
  if (!forge) {
    const folder = folderOf(link);
    const hit = await first(probeFiles(folder, FOLDER_INDEX_FILES));
    if (hit) return hit;
    const at = /^https?:\/\/([^/?#]+)\/?([^?#]*)/i.exec(link.trim());
    const host = at?.[1]?.toLowerCase() ?? '';
    const owner = PAGES_HOST.test(host) ? (host.split('.')[0] ?? null) : null;
    const page = pageBody ?? (await get(link.trim()));
    const linked = await derived(derivedLinks(page, [folder], owner), [folder], []);
    if (linked) return linked;
    if (PAGES_HOST.test(host) && !at?.[2]) {
      const pages = await Promise.all(DOC_PAGES.map((p) => get(`${folder}/${p}`)));
      const found = await derived(derivedLinks(pages.join('\n'), [folder], owner), [], []);
      if (found) return found;
    }
    const manifests = new Set((page ?? '').match(/(https|stremio):\/\/[^\s"'<>]+\/manifest\.json/gi));
    return manifests.size >= 3 ? { notice: ADDON_LIST_MESSAGE } : null;
  }

  const { head } = forge;
  const guesses: [string, string][] = [
    [head, 'index.min.json'],
    [head, 'index.json'],
    [head, 'manifest.json'],
    [head, 'marketplace.json'],
    [head, 'Marketplace/Main.json'],
    [head, 'marketplace/main.json'],
    ...BUILD_FOLDERS.map((f): [string, string] => [head, `${f}/versioning.json`]),
    ['gh-pages', '0.9/stable/versioning.json'],
  ];
  const sites = forge.pages
    ? ['index.min.json', 'sources.json', 'versioning.json', 'main/sources.json', '0.9/stable/versioning.json']
    : [];
  // A source-code repository (`…-source`, `fonte-…`) publishes its index in a sibling's `repo` branch.
  const sibling = forge.repo.replace(/-source$/i, '').replace(/^fonte-/i, '');
  const published =
    sibling !== forge.repo && /github\.com/i.test(forge.api)
      ? `https://raw.githubusercontent.com/${forge.owner}/${sibling}/repo`
      : null;
  // The repository's own published branch: a Mihon or Aniyomi list with no `index.pb` beside it is only there.
  const publishedList = forge.raw('repo', 'index.min.json');
  const publishedP = get(publishedList);
  const apiP = get(forge.api);
  const readmeP = get(forge.raw(head, 'README.md'));
  const hit = await first([
    ...guesses.map(([b, p]) => probeUrl(forge.raw(b, p))),
    async () => judge(publishedList, await publishedP),
    ...sites.map((f) => probeUrl(`${forge.pages}/${f}`)),
    // A published branch with `index.json` and `index.pb` but no `index.min.json`: its `repo.json` names the store.
    async (): Promise<PageHit | null> => {
      const store = storeOf(await get(forge.raw('repo', 'repo.json')));
      return store ? { format: 'mihon', url: store, body: '' } : null;
    },
    ...(published
      ? [
          async (): Promise<PageHit | null> => {
            const repo = await get(`${published}/repo.json`);
            const store = storeOf(repo);
            return store ? { format: 'mihon', url: store, body: '' } : null;
          },
        ]
      : []),
  ]);
  if (hit) return hit;
  const apks = await apkIndex(publishedList, await publishedP, get);
  if (apks) return apks;
  const [apiBody, readme] = await Promise.all([apiP, readmeP]);
  let site: string | null = null;
  let about = '';
  try {
    const api = JSON.parse(apiBody ?? 'null') as Record<string, unknown> | null;
    const s = api && forge.siteKey ? api[forge.siteKey] : null;
    site = typeof s === 'string' && /^https?:\/\//i.test(s) ? s.replace(/\/+$/, '') : null;
    about = typeof api?.description === 'string' ? api.description : '';
  } catch {
    /* a 403 or 429 answer is no JSON: carry on with what is found */
  }
  const skip = guesses.map(([b, p]) => forge.raw(b, p)).concat(publishedList, forge.pages);
  // The project's own site: its links lead to an index too.
  const homeBody = site ? await get(site) : null;
  const links = derivedLinks(`${readme ?? ''}\n${homeBody ?? ''}`, skip, forge.owner);
  const words = `${forge.repo}\n${about}\n${readme ?? ''}`;
  const kotatsu = KOTATSU_REPO.test(words);
  // Usagi's Tsuki parsers have another API: a file that can't load is never offered.
  const tsuki = TSUKI_REPO.test(words);
  const parsers = (url: string): PageHit =>
    tsuki ? { notice: KOTATSU_TSUKI_MESSAGE } : { format: 'kotatsu', url, body: '' };
  const home = site ? [site] : [];
  const found = await derived(links, home, home);
  if (found) return 'format' in found && found.format === 'kotatsu' ? parsers(found.url) : found;
  const branch = await publishedBranch(forge, get, judge, first);
  if (branch) return branch;
  // A source-code repository of Kotatsu parsers ships its parsers as a release asset.
  const release = await get(forge.release);
  const file = releaseJar(release) ?? (kotatsu ? releaseBundle(release) : null);
  if (file) return parsers(file);
  // Or its README points at the releases of the owner's build repository.
  const other = links.releases.find((r) => r.toLowerCase() !== `${forge.owner}/${forge.repo}`.toLowerCase());
  if (other && (kotatsu || tsuki)) {
    const jar = releaseJar(await get(`https://api.github.com/repos/${other}/releases/latest`));
    if (jar) return parsers(jar);
  }
  if (tsuki && (kotatsu || other)) return { notice: KOTATSU_TSUKI_MESSAGE };
  return kotatsu ? { notice: KOTATSU_NO_FILE_MESSAGE } : null;
}

const BRANCH_INDEX_FILES = [
  'index.min.json',
  'index.json',
  'sources.json',
  'versioning.json',
  'plugins.min.json',
  'main.json',
  'marketplace.json',
];
/** `gh-pages` folders that hold assets, never an index. */
const ASSET_FOLDER = /^(\.|icons?$|assets?$|images?$|sources$|static$|_)/i;

/**
 * A GitHub repository whose index sits where no fixed guess looks: in the `gh-pages` branch's root or one folder down
 * (`generic/sources.json`, `0.8/versioning.json`), or in the newest `plugins/v…` branch (`.dist/plugins.min.json`,
 * LNReader). Asks the GitHub API for the listings: at most four folders.
 */
async function publishedBranch(
  forge: Forge,
  get: FetchText,
  judgeFile: (url: string, body: string | null) => PageHit | null,
  first: (jobs: (() => Promise<PageHit | null>)[]) => Promise<PageHit | null>,
): Promise<PageHit | null> {
  if (!/github\.com/i.test(forge.api)) return null;
  const api = `https://api.github.com/repos/${forge.owner}/${forge.repo}`;
  const list = (body: string | null): { name: string; type: string }[] => {
    try {
      const v = JSON.parse(body ?? 'null') as unknown;
      return Array.isArray(v)
        ? v.filter(
            (e): e is { name: string; type: string } =>
              !!e && typeof e.name === 'string' && typeof e.type === 'string',
          )
        : [];
    } catch {
      return [];
    }
  };
  // The API, else GitHub's own tree page (the API allows 60 requests an hour without a sign-in).
  const entriesAt = async (path: string): Promise<{ name: string; type: string }[]> => {
    const q = path ? `/${path.split('/').map(encodeURIComponent).join('/')}` : '';
    const viaApi = list(await get(`${api}/contents${q}?ref=gh-pages`));
    if (viaApi.length) return viaApi;
    const page = (await get(`https://github.com/${forge.owner}/${forge.repo}/tree/gh-pages${q}`)) ?? '';
    const seen = new Map<string, string>();
    for (const m of page.matchAll(/"name":"([^"]+)","path":"[^"]*","contentType":"(file|directory)"/g))
      seen.set(m[1] ?? '', m[2] === 'directory' ? 'dir' : 'file');
    return [...seen].map(([name, type]) => ({ name, type }));
  };
  const indexIn = (entries: { name: string; type: string }[]) =>
    BRANCH_INDEX_FILES.find((n) => entries.some((e) => e.type === 'file' && e.name === n));
  const probe = async (path: string) => {
    const url = forge.raw('gh-pages', path);
    return judgeFile(url, await get(url));
  };
  const root = await entriesAt('');
  const top = indexIn(root);
  const atRoot = top ? await probe(top) : null;
  if (atRoot) return atRoot;
  const folders = root.filter((e) => e.type === 'dir' && !ASSET_FOLDER.test(e.name)).slice(0, 4);
  const inFolder = await first(
    folders.map((d) => async () => {
      const file = indexIn(await entriesAt(d.name));
      return file ? probe(`${d.name}/${file}`) : null;
    }),
  );
  if (inFolder) return inFolder;
  let names: string[] = [];
  try {
    const v = JSON.parse((await get(`${api}/branches?per_page=100`)) ?? 'null') as unknown;
    if (Array.isArray(v))
      names = v.map((b: { name?: unknown }) => (typeof b?.name === 'string' ? b.name : ''));
  } catch {
    /* a rate-limit answer is no JSON */
  }
  if (!names.length) {
    const page = await get(`https://github.com/${forge.owner}/${forge.repo}/branches/all?query=plugins%2Fv`);
    names = [...new Set((page ?? '').match(/plugins\/v\d+(?:\.\d+)*/g) ?? [])];
  }
  const versioned = names
    .map((n) => /^plugins\/v(\d+(?:\.\d+)*)$/.exec(n))
    .filter((m): m is RegExpExecArray => !!m)
    .sort((x, y) => compareVersions(y[1] ?? '', x[1] ?? ''))[0];
  if (!versioned) return null;
  const url = forge.raw(versioned[0], '.dist/plugins.min.json');
  return judgeFile(url, await get(url));
}

function compareVersions(a: string, b: string): number {
  const x = a.split('.').map(Number);
  const y = b.split('.').map(Number);
  for (let i = 0; i < Math.max(x.length, y.length); i++) {
    const d = (x[i] ?? 0) - (y[i] ?? 0);
    if (d) return d;
  }
  return 0;
}

/** Pass-1 entry point (a folder or a GitHub page, no API): kept for the index-only callers and tests. */
export async function probeFolder(
  link: string,
  fetchText: FetchText,
): Promise<{ format: string; url: string; body: string } | null> {
  const hit = await resolveLink(link, fetchText);
  return hit && 'format' in hit && hit.body ? hit : null;
}
