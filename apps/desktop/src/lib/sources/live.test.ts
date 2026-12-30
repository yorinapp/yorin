/**
 * Opt-in: resolves every link of the list in `YORIN_LIVE_SOURCES` (TSV: format, link) with the Add dialog's own
 * functions, in the dialog's order, and writes what each one is to `YORIN_LIVE_RESOLVED` (JSON). The Rust live check
 * (`crates/yorin-live-check`) runs this and then installs and reads from each. Skipped without the variables.
 */
import { readFileSync, writeFileSync } from 'node:fs';
import { describe, it } from 'vitest';
import { classifyServerLink, readServerRepo } from '$lib/yorinserver/repoLink';
import { apkFamily, detectLink, looksLikeLink } from './detect';
import { bodyNotice, detectFormat, resolveLink, unwrapFormatLink } from './formats';
import { candidatesForGitHubPage, MIHON_STORE_FILE } from './siblings';

const list = process.env.YORIN_LIVE_SOURCES;
const out = process.env.YORIN_LIVE_RESOLVED;

interface Resolved {
  family?: string;
  url?: string;
  error?: string;
}

async function response(url: string): Promise<Response | null> {
  try {
    const r = await fetch(url, {
      signal: AbortSignal.timeout(20000),
      headers: { 'User-Agent': 'Mozilla/5.0' },
    });
    return r.ok ? r : null;
  } catch {
    return null;
  }
}
const linkText = async (url: string): Promise<string | null> => {
  try {
    return (await (await response(url))?.text()) ?? null;
  } catch {
    return null;
  }
};

async function resolve(link: string, depth = 0): Promise<Resolved> {
  const server = classifyServerLink(link);
  const value = unwrapFormatLink(link);
  if (server.kind === 'cloudstream') return { family: 'cloudstream', url: server.repoUrl ?? value };
  if (!looksLikeLink(value)) return { error: 'not a link' };
  let kind = detectLink(value);
  let fetched: string | null = null;
  const shared = kind === 'skystreamRepo' && /\/repo\.json(\?|$)/i.test(value);
  if (
    (['unknown', 'stremioAddon', 'mangaRepo', 'aidokuList'].includes(kind) || shared) &&
    /^https?:\/\//i.test(value)
  ) {
    fetched = await linkText(value);
    if (fetched) kind = detectLink(value, fetched);
  }
  const notice = bodyNotice(fetched);
  if (notice) return { error: notice };
  const format = detectFormat(value, fetched);
  if (!format.viaDetectLink && format.format) return { family: format.format, url: value };
  if (!format.format && kind === 'unknown' && /^https?:\/\//i.test(value) && depth === 0) {
    const index = await resolveLink(value, linkText, fetched);
    if (index && 'notice' in index) return { error: index.notice };
    if (index) {
      const viaKind = detectFormat(index.url, index.body).viaDetectLink;
      if (!viaKind || index.format === 'kotatsu') return { family: index.format, url: index.url };
      return resolve(index.url, 1);
    }
  }
  if (kind === 'unknown') {
    const pb = candidatesForGitHubPage(value).find((c) => c.urls[0]?.endsWith(`/${MIHON_STORE_FILE}`));
    for (const u of pb?.urls ?? []) {
      if (await response(u)) return { family: apkFamily(u, null), url: u };
    }
  }
  if (kind === 'skystreamRepo' || kind === 'unknown') {
    const read = await readServerRepo(value, linkText);
    if (read.kind === 'cloudstream') return { family: 'cloudstream', url: read.repoUrl ?? value };
  }
  switch (kind) {
    case 'unsupported':
      return { family: apkFamily(value, fetched), url: value };
    case 'aidokuList':
      return { family: apkFamily(value, fetched) === 'aniyomi' ? 'aniyomi' : 'aidoku', url: value };
    case 'mangaRepo':
      return { family: 'manga', url: value };
    case 'mediaRepo':
      return { family: 'media', url: value };
    case 'novelRepo':
      return { family: 'lnreader', url: value };
    case 'nuvioRepo':
    case 'skystreamRepo':
      return { family: 'nuvio', url: value };
    case 'stremioAddon':
      return { family: 'stremio', url: value };
    default: {
      // The dialog's last word for a repository page: the other index files beside it.
      for (const c of candidatesForGitHubPage(value)) {
        for (const u of c.urls) {
          const body = await linkText(u);
          if (body && detectLink(u, body) === c.kind && depth === 0) return resolve(u, 1);
        }
      }
      return { error: 'unknown link' };
    }
  }
}

describe.skipIf(!list || !out)('live: resolve the list', () => {
  it('resolves every link', { timeout: 1_800_000 }, async () => {
    const rows = readFileSync(list!, 'utf8')
      .split('\n')
      .filter((l) => l.trim() && !l.startsWith('#'))
      .map((l) => l.split('\t') as [string, string]);
    const result: (Resolved & { format: string; link: string })[] = [];
    for (const [format, link] of rows) {
      result.push({ format, link: link.trim(), ...(await resolve(link.trim())) });
      writeFileSync(out!, JSON.stringify(result, null, 1));
    }
  });
});
