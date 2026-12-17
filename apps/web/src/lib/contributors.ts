/** Contributors (`contracts/contributors.json`, `docs/contributors.md`): parse, group and credit lookup. Pure; same rules as the desktop app's `src/lib/contributors/contributors.ts`, both pinned by `contracts/fixtures/contributors`. */

export type Platform = 'github' | 'reddit' | 'discord' | 'other';

export interface Contribution {
  text: string;
  feature: string | null;
  kind: string | null;
}

export interface Contributor {
  id: string;
  name: string;
  handle: string;
  platform: Platform;
  url: string | null;
  avatar: string | null;
  since: string;
  contributions: Contribution[];
}

export interface ContributorGroups {
  code: Contributor[];
  ideas: Contributor[];
}

const platforms: readonly string[] = ['github', 'reddit', 'discord', 'other'];

const isRecord = (v: unknown): v is Record<string, unknown> =>
  typeof v === 'object' && v !== null && !Array.isArray(v);

function nonEmpty(v: unknown): string | null {
  if (typeof v !== 'string') return null;
  const t = v.trim();
  return t ? t : null;
}

function webUrl(v: unknown): string | null {
  const t = nonEmpty(v);
  if (!t) return null;
  try {
    const u = new URL(t);
    return u.protocol === 'http:' || u.protocol === 'https:' ? t : null;
  } catch {
    return null;
  }
}

/** An avatar must come from one of these hosts (docs/contributors.md); any other host becomes null. */
export const AVATAR_HOSTS = ['styles.redditmedia.com', 'avatars.githubusercontent.com', 'cdn.discordapp.com'];

function avatarUrl(v: unknown): string | null {
  const t = webUrl(v);
  if (!t) return null;
  const u = new URL(t);
  return u.protocol === 'https:' && AVATAR_HOSTS.includes(u.hostname) ? t : null;
}

/** Parses the file text or object; null unless it is an object with `version: 1`. */
export function parseContributors(input: unknown): Contributor[] | null {
  let root = input;
  if (typeof input === 'string') {
    try {
      root = JSON.parse(input);
    } catch {
      return null;
    }
  }
  if (!isRecord(root) || root.version !== 1 || !Array.isArray(root.contributors)) return null;
  const out: Contributor[] = [];
  for (const e of root.contributors) {
    if (!isRecord(e)) continue;
    const id = nonEmpty(e.id);
    const name = nonEmpty(e.name);
    if (!id || !name) continue;
    const contributions: Contribution[] = [];
    if (Array.isArray(e.contributions)) {
      for (const c of e.contributions) {
        if (!isRecord(c)) continue;
        const text = nonEmpty(c.text);
        if (text) contributions.push({ text, feature: nonEmpty(c.feature), kind: nonEmpty(c.kind) });
      }
    }
    const platform = typeof e.platform === 'string' && platforms.includes(e.platform) ? e.platform : 'other';
    out.push({
      id,
      name,
      handle: nonEmpty(e.handle) ?? name,
      platform: platform as Platform,
      url: webUrl(e.url),
      avatar: avatarUrl(e.avatar),
      since: typeof e.since === 'string' ? e.since : '',
      contributions,
    });
  }
  return out;
}

export const isCode = (p: Contributor) => p.contributions.some((c) => c.kind === 'code');

/** Code first, then ideas and reports; oldest `since` first in each, ties keep file order. */
export function groupContributors(people: Contributor[]): ContributorGroups {
  const sorted = (list: Contributor[]) =>
    list
      .map((p, i) => ({ p, i }))
      .sort((a, b) => (a.p.since < b.p.since ? -1 : a.p.since > b.p.since ? 1 : a.i - b.i))
      .map((x) => x.p);
  return {
    code: sorted(people.filter(isCode)),
    ideas: sorted(people.filter((p) => !isCode(p))),
  };
}

/** The first entry (file order) with a contribution for `feature`. */
export function credit(feature: string, people: Contributor[]): Contributor | null {
  return people.find((p) => p.contributions.some((c) => c.feature === feature)) ?? null;
}

export const platformName = (p: Platform) =>
  ({ github: 'GitHub', reddit: 'Reddit', discord: 'Discord', other: 'Other' })[p];
