/**
 * Which pasted links are repositories the Yorin server can run (`contracts/fixtures/yorin-server/repo-links.json`, the
 * same cases as `crates/yorin-server-host/src/rules.rs`): Mihon or CloudStream. The address says some; the rest need
 * the body the address answers (read through the core, never by the webview).
 */
import { apkFamily } from '$lib/sources/detect';

export type ServerRepoKind = 'mihon' | 'cloudstream' | 'needsBody' | 'needsPluginList' | 'none';

export interface ServerRepoRead {
  kind: ServerRepoKind;
  repoUrl?: string | null;
  pluginListUrl?: string | null;
}

const MIHON_LINKS = ['tachiyomi://add-repo', 'mihon://extension-store'];

export function classifyServerLink(link: string): ServerRepoRead {
  const raw = link.trim();
  const lower = raw.toLowerCase();
  if (lower.startsWith('cloudstreamrepo://')) {
    const rest = raw.slice('cloudstreamrepo://'.length);
    const url = /^https?:\/\//i.test(rest) ? rest : `https://${rest}`;
    return { kind: 'cloudstream', repoUrl: url };
  }
  for (const prefix of MIHON_LINKS) {
    const next = lower.charAt(prefix.length);
    if (lower.startsWith(prefix) && (next === '' || next === '/' || next === '?')) {
      const query = raw.includes('?') ? raw.slice(raw.indexOf('?') + 1) : '';
      const url = (new URLSearchParams(query).get('url') ?? '').trim();
      return url ? { kind: 'mihon', repoUrl: url } : { kind: 'none', repoUrl: null };
    }
  }
  if (/^https?:\/\/\S+$/i.test(raw)) return { kind: 'needsBody', repoUrl: raw };
  return { kind: 'none', repoUrl: null };
}

type Obj = Record<string, unknown>;
const isObj = (v: unknown): v is Obj => !!v && typeof v === 'object' && !Array.isArray(v);

function isCloudStreamEntry(e: unknown): boolean {
  if (!isObj(e)) return false;
  if ('internalName' in e) return true;
  return typeof e.url === 'string' && /\.cs3$/i.test(e.url.split(/[?#]/)[0] ?? '');
}

/** What `url` answered (`body`); `pluginList` is the text of a `repo.json`'s first list once read. */
export function classifyServerBody(url: string, body: string, pluginList?: string | null): ServerRepoRead {
  const none: ServerRepoRead = { kind: 'none' };
  let root: unknown;
  try {
    root = JSON.parse(body);
  } catch {
    return none;
  }
  if (Array.isArray(root)) {
    const list = root.filter(isObj);
    if (list.some((o) => 'pkg' in o && 'apk' in o)) return { kind: 'mihon' };
    return list.some(isCloudStreamEntry) ? { kind: 'cloudstream' } : none;
  }
  if (!isObj(root)) return none;
  const meta = root.meta;
  const legacy = isObj(meta) && typeof meta.signingKeyFingerprint === 'string';
  const store =
    typeof root.signingKey === 'string' && ('extensionList' in root || 'extensionListUrl' in root);
  if (legacy || store) return { kind: 'mihon' };
  if (!Array.isArray(root.pluginLists)) return none;
  const first = root.pluginLists.find((s): s is string => typeof s === 'string' && s.trim() !== '');
  if (first === undefined) return none;
  if (pluginList == null) {
    let resolved = first.trim();
    try {
      resolved = new URL(resolved, url).toString();
    } catch {
      /* keep it as it is */
    }
    return { kind: 'needsPluginList', pluginListUrl: resolved };
  }
  try {
    const list: unknown = JSON.parse(pluginList);
    return Array.isArray(list) && list.some(isCloudStreamEntry) ? { kind: 'cloudstream' } : none;
  } catch {
    return none;
  }
}

/**
 * Reads a pasted link to the end: the address, then its body, then a `repo.json`'s plugin list. `read` fetches text
 * through the core (null when it can't).
 */
export async function readServerRepo(
  link: string,
  read: (url: string) => Promise<string | null>,
): Promise<ServerRepoRead> {
  const first = classifyServerLink(link);
  if (first.kind !== 'needsBody') return first;
  const url = first.repoUrl!;
  const body = await read(url);
  if (!body) return { kind: 'none' };
  const second = classifyServerBody(url, body);
  if (second.kind !== 'needsPluginList') return { ...second, repoUrl: url };
  const list = await read(second.pluginListUrl!);
  return { ...classifyServerBody(url, body, list), repoUrl: url };
}

export type ResolvedServerRepo = { family: 'cloudstream' | 'aniyomi' | 'mihon'; url: string };

/**
 * What a pasted link is for the server, by the same rules as the Add dialog: the shared Mihon and CloudStream rules,
 * then Sources' own detection for Aniyomi (`apkFamily`). Null when the server can't run it.
 */
export async function resolveServerRepo(
  link: string,
  read: (url: string) => Promise<string | null>,
): Promise<ResolvedServerRepo | null> {
  const got = await readServerRepo(link, read);
  if (got.kind === 'cloudstream' && got.repoUrl) return { family: 'cloudstream', url: got.repoUrl };
  const url = got.repoUrl ?? link.trim();
  if (got.kind === 'mihon') {
    // Aniyomi's repositories look like Mihon's: its own signs tell them apart.
    const body = /^https?:/i.test(url) ? await read(url) : null;
    return { family: apkFamily(url, body) === 'aniyomi' ? 'aniyomi' : 'mihon', url };
  }
  return null;
}
