// Renders the Yorin Nightly icon set into brand/nightly from app-icon-nightly.svg (the master).
//   PATH=/opt/homebrew/bin:$PATH node brand/nightly/generate.mjs
// Same rasteriser as brand/press-kit/generate.mjs: Playwright's headless Chromium from apps/web's node_modules.
// Outputs: app-icon-nightly-<size>.png for 1024 512 256 192 180 128 64 48 32 16 (the NIGHTLY text is dropped at 64 and
// below, only the stripes stay), tv-banner-nightly.svg and tv-banner-nightly.png (320x180, the Android TV banner with
// the same strip in the corner).
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { homedir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const repo = join(here, '../..');
const web = join(repo, 'apps/web');
const { chromium } = createRequire(join(web, 'package.json'))('playwright');
const executablePath =
  process.env.CHROMIUM_PATH ??
  `${homedir()}/Library/Caches/ms-playwright/chromium_headless_shell-1228/chrome-headless-shell-mac-arm64/chrome-headless-shell`;

const SIZES = [1024, 512, 256, 192, 180, 128, 64, 48, 32, 16];
const TEXT_MAX_SIZE = 64; // at this size and below: stripes only
const outfit = readFileSync(join(web, 'static/fonts/Outfit-Variable.woff')).toString('base64');

const master = readFileSync(join(here, 'app-icon-nightly.svg'), 'utf8');
const textRe = /<text id="nightly-text"[\s\S]*?<\/text>/;
if (!textRe.test(master)) throw new Error('app-icon-nightly.svg lost its #nightly-text element');
const noText = (svg) => svg.replace(textRe, '');

// TV banner (apps/android/app/src/main/res/drawable/tv_banner.xml): gradient, crescent scaled 2x at (57, -7.2),
// plus the strip across the bottom-right corner (mid right edge to about 3/4 along the bottom edge).
const ring = 'M19.2,51.8a29,29 0 1,0 58,0a29,29 0 1,0 -58,0ZM32,47.2a20.8,20.8 0 1,0 41.6,0a20.8,20.8 0 1,0 -41.6,0Z';
const star =
  'M75.42,16.38C76.74,23.26 76.74,23.26 83.62,24.58C76.74,25.89 76.74,25.89 75.42,32.78C74.11,25.89 74.11,25.89 67.22,24.58C74.11,23.26 74.11,23.26 75.42,16.38Z';
const banner = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 320 180" width="320" height="180" role="img" aria-label="Yorin Nightly"><defs><linearGradient id="tile" gradientUnits="userSpaceOnUse" x1="0" y1="0" x2="320" y2="180"><stop offset="0" stop-color="#2A2B6E"/><stop offset="1" stop-color="#121338"/></linearGradient><pattern id="stripes" width="14" height="14" patternUnits="userSpaceOnUse" patternTransform="rotate(135)"><rect width="14" height="14" fill="#FFC27A"/><rect width="7" height="14" fill="#F5A94F"/></pattern><filter id="shadow" x="-20%" y="-20%" width="140%" height="140%"><feDropShadow dx="-1" dy="-1" stdDeviation="2.4" flood-color="#000" flood-opacity="0.45"/></filter><clipPath id="frame"><rect width="320" height="180"/></clipPath></defs><rect width="320" height="180" fill="url(#tile)"/><g transform="translate(57 -7.2) scale(2)"><path d="${ring}" fill="#F3EAD3" fill-rule="evenodd"/><path d="${star}" fill="#FFC27A"/></g><g clip-path="url(#frame)"><g filter="url(#shadow)"><path d="M320,70 L320,130 L270,180 L210,180 Z" fill="url(#stripes)"/></g><text id="nightly-text" transform="translate(272 135) rotate(-45)" text-anchor="middle" dominant-baseline="central" font-family="Outfit, 'Helvetica Neue', Arial, sans-serif" font-weight="900" font-size="15" letter-spacing="2" fill="#1A1208">NIGHTLY</text></g></svg>\n`;
writeFileSync(join(here, 'tv-banner-nightly.svg'), banner);

const page = (svg, w, h) => `<!doctype html><html><head><style>
  @font-face { font-family: Outfit; src: url(data:font/woff;base64,${outfit}) format('woff'); font-weight: 100 900; }
  html, body { margin: 0; width: ${w}px; height: ${h}px; overflow: hidden; background: transparent; }
  body > svg { display: block; width: 100%; height: 100%; }
</style></head><body>${svg}</body></html>`;

mkdirSync(here, { recursive: true });
const browser = await chromium.launch({ executablePath });
const pg = await (await browser.newContext({ deviceScaleFactor: 1 })).newPage();
const shot = async (svg, w, h, name) => {
  await pg.setViewportSize({ width: w, height: h });
  await pg.setContent(page(svg, w, h), { waitUntil: 'load' });
  await pg.evaluate(() => document.fonts.ready);
  await pg.screenshot({ path: join(here, name), omitBackground: true });
  console.log(name);
};
try {
  for (const size of SIZES) {
    await shot(size <= TEXT_MAX_SIZE ? noText(master) : master, size, size, `app-icon-nightly-${size}.png`);
  }
  await shot(banner, 320, 180, 'tv-banner-nightly.png');
} finally {
  await browser.close();
}
