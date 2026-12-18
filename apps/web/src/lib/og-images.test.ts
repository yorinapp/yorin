import { readFileSync, readdirSync } from 'node:fs';
import { join } from 'node:path';
import { describe, expect, it } from 'vitest';

// Every route that passes `image=` to Seo.svelte must ship that card in static/ at the
// 1200x630 size Seo.svelte advertises, and the cards must differ per route (#2).
const webRoot = new URL('../../', import.meta.url).pathname;

function routeFiles(dir: string): string[] {
  return readdirSync(dir, { withFileTypes: true }).flatMap((entry) => {
    const path = join(dir, entry.name);
    if (entry.isDirectory()) return routeFiles(path);
    return entry.name === '+page.svelte' ? [path] : [];
  });
}

function pngSize(path: string): { width: number; height: number } {
  const buf = readFileSync(path);
  // PNG signature, then the IHDR chunk: width and height are big-endian at bytes 16-24.
  expect([...buf.subarray(0, 8)]).toEqual([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);
  return { width: buf.readUInt32BE(16), height: buf.readUInt32BE(20) };
}

describe('og images', () => {
  const images = routeFiles(join(webRoot, 'src/routes')).flatMap((file) => {
    const match = readFileSync(file, 'utf8').match(/<Seo[\s\S]*?image="([^"]+)"/);
    return match ? [{ file, image: match[1]! }] : [];
  });

  it('gives the download and changelog routes their own card', () => {
    const byRoute = new Map(images.map(({ file, image }) => [file, image]));
    const download = [...byRoute].find(([file]) => file.includes('/download/'))?.[1];
    const changelog = [...byRoute].find(([file]) => file.includes('/changelog/'))?.[1];
    expect(download).toBeTruthy();
    expect(changelog).toBeTruthy();
    expect(download).not.toBe(changelog);
    expect(download).not.toBe('/og.png');
    expect(changelog).not.toBe('/og.png');
  });

  it('ships every referenced card in static/ at 1200x630', () => {
    expect(images.length).toBeGreaterThan(0);
    const seen = new Set<string>();
    for (const { image } of images) {
      expect(seen.has(image), `duplicate og image ${image}`).toBe(false);
      seen.add(image);
      expect(pngSize(join(webRoot, 'static', image)), image).toEqual({ width: 1200, height: 630 });
    }
  });
});
