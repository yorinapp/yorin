import type { LinkKind } from './detect';

/**
 * A repository link often has siblings: a repo that publishes `index.json` for manga usually also publishes
 * `index.min.json` (Aidoku), `media.json` and `plugins.json` beside it. These are the addresses worth probing so one
 * paste can add them all. Pure (iOS `RepositorySiblings`): the app does the probing, through the core.
 */
export interface Candidate {
  kind: LinkKind;
  /** Tried in order; the first that answers wins. */
  urls: string[];
}

export const INDEX_FILES: { kind: LinkKind; names: string[] }[] = [
  { kind: 'mangaRepo', names: ['index.json'] },
  { kind: 'aidokuList', names: ['index.min.json'] },
  { kind: 'mediaRepo', names: ['media.json'] },
  { kind: 'novelRepo', names: ['plugins.json', 'plugins.min.json'] },
];

const RAW_BRANCHES = ['HEAD', 'repo'];
const RESERVED = new Set([
  'orgs',
  'settings',
  'marketplace',
  'topics',
  'sponsors',
  'features',
  'about',
  'login',
  'pricing',
  'search',
  'explore',
  'notifications',
  'pulls',
  'issues',
  'apps',
]);

const parse = (url: string): URL | null => {
  try {
    return new URL(url.trim());
  } catch {
    return null;
  }
};

export const kindOfIndexFile = (name: string): LinkKind | null => {
  const lower = name.toLowerCase();
  return INDEX_FILES.find((f) => f.names.includes(lower))?.kind ?? null;
};

/** The other kinds' index files in the folder of `url`, when `url` itself is an index file; else none. */
export function siblingsOf(url: string): Candidate[] {
  const u = parse(url);
  if (!u) return [];
  const last = u.pathname.split('/').pop() ?? '';
  const kind = kindOfIndexFile(last);
  if (!kind) return [];
  const folder = `${u.origin}${u.pathname.slice(0, u.pathname.length - last.length)}`;
  return INDEX_FILES.filter((f) => f.kind !== kind).map((f) => ({
    kind: f.kind,
    urls: f.names.map((n) => folder + n),
  }));
}

export interface GitHubRepo {
  owner: string;
  repo: string;
  branch: string | null;
  path: string;
}

const isGitHub = (u: URL) => u.hostname === 'github.com' || u.hostname === 'www.github.com';

/** `github.com/<owner>/<repo>[/tree/<branch>[/folder]]`; null for other addresses, file links or GitHub's own pages. */
export function githubRepo(url: string): GitHubRepo | null {
  const u = parse(url);
  if (!u || !isGitHub(u)) return null;
  const parts = u.pathname.split('/').filter(Boolean);
  if (parts.length < 2 || RESERVED.has(parts[0]!.toLowerCase())) return null;
  const repo = parts[1]!.endsWith('.git') ? parts[1]!.slice(0, -4) : parts[1]!;
  if (!repo) return null;
  if (parts.length === 2) return { owner: parts[0]!, repo, branch: null, path: '' };
  if (parts[2] !== 'tree' || parts.length < 4) return null;
  return { owner: parts[0]!, repo, branch: parts[3]!, path: parts.slice(4).join('/') };
}

/** The raw file behind a `github.com/<owner>/<repo>/blob/<branch>/<path>` link. */
export function rawUrlForBlob(url: string): string | null {
  const u = parse(url);
  if (!u || !isGitHub(u)) return null;
  const parts = u.pathname.split('/').filter(Boolean);
  if (parts.length < 5 || parts[2] !== 'blob' || RESERVED.has(parts[0]!.toLowerCase())) return null;
  return `https://raw.githubusercontent.com/${parts[0]}/${parts[1]}/${parts[3]}/${parts.slice(4).join('/')}`;
}

/**
 * Mihon's protobuf store index (`index.pb`): many Mihon repositories publish only this file. Probed on repository
 * pages and raw folders after the other kinds; when it answers it names the repository (its `index.json`, if any, is
 * the same store in JSON).
 */
export const MIHON_STORE_FILE = 'index.pb';

/**
 * Every kind's index files for a GitHub repository page: default branch and `repo`, or the branch and folder named.
 * A raw GitHub folder (`raw.githubusercontent.com/<owner>/<repo>/<branch>[/folder]`) gets the same files in that
 * folder. Mihon's `index.pb` comes last, as `unsupported` (an APK repository).
 */
export function candidatesForGitHubPage(url: string): Candidate[] {
  const r = githubRepo(url);
  let bases: string[];
  if (r) {
    const base = (branch: string) =>
      `https://raw.githubusercontent.com/${r.owner}/${r.repo}/${branch}/${r.path ? `${r.path}/` : ''}`;
    bases = r.branch ? [base(r.branch)] : RAW_BRANCHES.map(base);
  } else {
    const folder = rawFolder(url);
    if (!folder) return [];
    bases = [folder];
  }
  const files = [...INDEX_FILES, { kind: 'unsupported' as LinkKind, names: [MIHON_STORE_FILE] }];
  return files.map((f) => ({ kind: f.kind, urls: bases.flatMap((b) => f.names.map((n) => b + n)) }));
}

/** `https://raw.githubusercontent.com/<owner>/<repo>/<branch>[/folder]/` for a raw folder link; null for a file. */
export function rawFolder(url: string): string | null {
  const u = parse(url);
  if (!u || u.hostname.toLowerCase() !== 'raw.githubusercontent.com') return null;
  const parts = u.pathname.split('/').filter(Boolean);
  if (parts.length < 3 || (parts.length > 3 && parts[parts.length - 1]!.includes('.'))) return null;
  return `https://raw.githubusercontent.com/${parts.join('/')}/`;
}

/** How many sources an index lists (a list, or an object holding `sources`, `extensions` or `plugins`); 0 if none. */
export function countIndex(body: string): number {
  try {
    const v: unknown = JSON.parse(body);
    if (Array.isArray(v)) return v.length;
    if (v && typeof v === 'object') {
      for (const k of ['sources', 'extensions', 'plugins', 'items']) {
        const x = (v as Record<string, unknown>)[k];
        if (Array.isArray(x)) return x.length;
      }
    }
  } catch {
    /* not JSON */
  }
  return 0;
}

export const siblingMessage = (kind: LinkKind, count: number): string => {
  const noun = kind === 'mediaRepo' ? 'anime and movie' : kind === 'novelRepo' ? 'book' : 'manga';
  return `This repository also has ${count} ${noun} source${count === 1 ? '' : 's'}`;
};
