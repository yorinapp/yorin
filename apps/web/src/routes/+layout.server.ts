import { slimDownloads } from '$lib/downloads.ts';
import { getReleases } from '$lib/server/github.ts';

/** The download links every page needs (the header's Download popover): only file names, URLs and sizes. */
export async function load() {
  const { ios, android, desktopLatest } = await getReleases();
  return { downloads: slimDownloads(ios[0] ?? null, android[0] ?? null, desktopLatest) };
}
