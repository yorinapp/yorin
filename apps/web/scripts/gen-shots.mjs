// Builds the site's app screenshots (static/shots/*.avif|webp|jpg and src/lib/shots.json) from raw captures:
//   pnpm shots <captures dir>
// <captures dir> holds android/*.png (1080×2400 phone, 2400×1080 player) and desktop/*.png (2880×1800) as
// described in README.md. Every capture shows only public-domain or CC-licensed works (see /credits). Resizing,
// cropping, WebP and JPEG run in Playwright's Chromium; AVIF uses macOS `sips` (skipped elsewhere, so run this
// on a Mac). The outputs are committed; normal builds need neither.
import { execFileSync } from 'node:child_process';
import { existsSync, mkdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { homedir, tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { chromium } from 'playwright';

const src = process.argv[2] ? resolve(process.argv[2]) : null;
if (!src) {
  console.error('usage: pnpm shots <captures dir>');
  process.exit(1);
}
const root = new URL('../', import.meta.url).pathname;
const outDir = join(root, 'static/shots');
const executablePath =
  process.env.CHROMIUM_PATH ??
  `${homedir()}/Library/Caches/ms-playwright/chromium_headless_shell-1228/chrome-headless-shell-mac-arm64/chrome-headless-shell`;

const phone = [360, 720];
const wide = [800, 1600];
/** name → capture, optional crop [x, y, w, h] in capture pixels, output widths, alt text. */
const shots = {
  'android-library-manga': {
    file: 'android/library-manga-dark.png',
    widths: phone,
    alt: 'Yorin on Android: the manga library with Pepper&Carrot and Little Nemo in Slumberland',
  },
  'android-library-movies': {
    file: 'android/library-movies-light.png',
    widths: phone,
    alt: 'Yorin on Android: the Movies & TV library with Continue watching and Blender open movies',
  },
  'android-manga': {
    file: 'android/manga-page-dark.png',
    widths: phone,
    alt: 'Yorin on Android: the Pepper&Carrot series page with chapters',
  },
  'android-reader-strip': {
    file: 'android/reader-longstrip-ep2.png',
    widths: phone,
    alt: 'Yorin on Android: reading Pepper&Carrot episode 2 in long-strip mode',
  },
  'android-reader-paged': {
    file: 'android/reader-paged-menu.png',
    widths: phone,
    alt: 'Yorin on Android: the paged reader with its page slider and tools',
  },
  'android-movie': {
    file: 'android/movie-sintel-dark.png',
    widths: phone,
    alt: 'Yorin on Android: the movie page for Sintel with Play, tracking and details',
  },
  'android-player': {
    file: 'android/player-subtitles-landscape.png',
    widths: [640, 1280],
    alt: 'Yorin’s player on Android playing Big Buck Bunny with subtitles',
  },
  'android-tracking': {
    file: 'android/tracking-movie-loggedout-dark.png',
    crop: [0, 1130, 1080, 1200],
    widths: [480, 960],
    alt: 'Tracking on a movie page: sign in to Trakt or Simkl to track it',
  },
  'android-addons': {
    file: 'android/addons-dark.png',
    crop: [0, 430, 1080, 850],
    widths: [480, 960],
    alt: 'Stremio add-ons in Yorin: Cinemeta, OpenSubtitles and a test add-on, each with a switch',
  },
  'android-backups': {
    file: 'android/backups-dark.png',
    crop: [0, 830, 1080, 900],
    widths: [480, 960],
    alt: 'Backup and restore in Yorin’s settings, with automatic backups',
  },
  'desktop-home': {
    file: 'desktop/home-anime-dark.png',
    widths: wide,
    alt: 'Yorin for desktop (in development): Home with Spring and a Continue row across modes',
  },
  'desktop-continue': {
    file: 'desktop/home-anime-dark.png',
    crop: [540, 880, 2340, 560],
    widths: [640, 1280],
    alt: 'Continue across all modes: Spring, Little Nemo in Slumberland, Caminandes and Sprite Fright',
  },
  'desktop-anime': {
    file: 'desktop/home-anime-dark.png',
    crop: [472, 0, 2408, 1000],
    widths: [480, 960],
    alt: 'Anime mode on desktop: Spring, a Blender open movie, ready to resume',
  },
  'desktop-manga': {
    file: 'desktop/manga-page-light.png',
    widths: wide,
    alt: 'Yorin for desktop (in development): the Pepper&Carrot page in the light theme',
  },
  // Phone captures (dark): iPhone 1206×2622, Android 1080×2220; the movie and anime players are landscape.
  // Later keys replace the older android-* names. Alt text stays generic ("the player"): footage varies.
  ...Object.fromEntries(
    [
      [
        'ios',
        'iPhone',
        phone,
        {
          manga: ['library', 'browse', 'title', 'read'],
          novels: ['library', 'browse', 'title', 'read'],
          movies: ['library', 'browse', 'title', 'read'],
          anime: ['library', 'read'],
        },
      ],
      [
        'android',
        'Android',
        phone,
        {
          manga: ['library', 'browse', 'title', 'read'],
          novels: ['library', 'browse', 'title', 'read'],
          movies: ['library', 'browse', 'title', 'read'],
          anime: ['library', 'title', 'read'],
        },
      ],
    ].flatMap(([plat, name, widths, bySec]) =>
      Object.entries(bySec).flatMap(([sec, screens]) =>
        screens.map((screen) => {
          const label = { manga: 'manga', anime: 'anime', movies: 'movies and TV', novels: 'novels' }[sec];
          const what = {
            library: `the ${label} library`,
            browse: `browsing and discovering ${label}`,
            title: `a ${label} title page`,
            read: sec === 'manga' ? 'the manga reader' : sec === 'novels' ? 'the novel reader' : 'the player',
          }[screen];
          const landscape = screen === 'read' && (sec === 'movies' || sec === 'anime');
          return [
            `${plat}-${screen}-${sec}`,
            {
              file: `${plat}/${sec}-${screen}-dark.png`,
              widths: landscape ? [640, 1280] : widths,
              alt: `Yorin on ${name}: ${what}`,
            },
          ];
        }),
      ),
    ),
  ),
  'tv-home': {
    file: 'tv/home-dark.png',
    widths: [800, 1600],
    alt: 'Yorin on Android TV: the home screen with Continue and your libraries',
  },
  'tv-title-anime': {
    file: 'tv/anime-title-dark.png',
    widths: [800, 1600],
    alt: 'Yorin on Android TV: an anime title page with episodes',
  },
  'tv-library-anime': {
    file: 'tv/anime-library-dark.png',
    widths: [800, 1600],
    alt: 'Yorin on Android TV: the anime library',
  },
  'tv-read-anime': {
    file: 'tv/anime-player-dark.png',
    widths: [800, 1600],
    alt: 'Yorin on Android TV: the player',
  },
  'tv-library-movies': {
    file: 'tv/movies-library-dark.png',
    widths: [800, 1600],
    alt: 'Yorin on Android TV: the movies and TV library',
  },
  'tv-browse-movies': {
    file: 'tv/movies-browse-dark.png',
    widths: [800, 1600],
    alt: 'Yorin on Android TV: browsing movies and TV',
  },
  'tv-title-movies': {
    file: 'tv/movies-title-dark.png',
    widths: [800, 1600],
    alt: 'Yorin on Android TV: a movies and TV title page',
  },
  'tv-read-movies': {
    file: 'tv/movies-player-dark.png',
    widths: [800, 1600],
    alt: 'Yorin on Android TV: the player',
  },
  // Browser-build captures of the desktop app (2880×1800, dark), without the native window: WindowFrame draws it.
  ...Object.fromEntries(
    ['manga', 'anime', 'movies', 'novels'].flatMap((sec) => {
      const label = { manga: 'Manga', anime: 'Anime', movies: 'Movies & TV', novels: 'Novels' }[sec];
      const read = { manga: 'reader', anime: 'player', movies: 'player', novels: 'reader' }[sec];
      return [
        ['library', `the ${label} library`],
        ['browse', `${label}: browsing and discovering`],
        ['title', `a ${label} title page`],
        ['read', `the ${label} ${read}`],
      ].map(([screen, what]) => [
        `desktop-${screen}-${sec}`,
        {
          file: `desktop/${sec}-${screen === 'read' ? read : screen}-dark.png`,
          widths: wide,
          alt: `Yorin for desktop: ${what}`,
        },
      ]);
    }),
  ),
  'desktop-setup': {
    file: 'desktop/account-continue-on-dark.png',
    crop: [1170, 390, 1640, 380],
    widths: [640, 1280],
    alt: 'Settings › Account: Sync sources and extensions, and Set up from your account with 14 of 17 ready',
  },
  'desktop-continue-on-settings': {
    file: 'desktop/account-continue-on-dark.png',
    crop: [1170, 790, 1640, 270],
    widths: [640, 1280],
    alt: 'Settings › Account: Share what I’m playing with my devices, and Show what my other devices are playing',
  },
};

mkdirSync(outDir, { recursive: true });
const tmp = join(tmpdir(), `yorin-shots-${process.pid}`);
mkdirSync(tmp, { recursive: true });
const hasSips = process.platform === 'darwin';
const browser = await chromium.launch({ executablePath });
const page = await browser.newPage();
// Entries whose raw capture is not in <dir> keep their existing files and manifest entry.
const manifestPath = join(root, 'src/lib/shots.json');
const manifest = existsSync(manifestPath) ? JSON.parse(readFileSync(manifestPath, 'utf8')) : {};
try {
  for (const [name, s] of Object.entries(shots)) {
    if (!existsSync(join(src, s.file))) {
      console.warn(`skip ${name}: ${s.file} not in ${src}`);
      continue;
    }
    const dataUrl = 'data:image/png;base64,' + readFileSync(join(src, s.file)).toString('base64');
    const info = await page.evaluate(
      async ({ dataUrl, crop, widths }) => {
        const img = new Image();
        img.src = dataUrl;
        await img.decode();
        const [x, y, w, h] = crop ?? [0, 0, img.naturalWidth, img.naturalHeight];
        const out = [];
        for (const width of widths) {
          // Even heights: Chrome on macOS paints AVIF images with an odd height black.
          const height = 2 * Math.round((h * width) / w / 2);
          const c = document.createElement('canvas');
          c.width = width;
          c.height = height;
          const g = c.getContext('2d');
          g.imageSmoothingQuality = 'high';
          g.drawImage(img, x, y, w, h, 0, 0, width, height);
          out.push({
            width,
            height,
            png: c.toDataURL('image/png'),
            webp: c.toDataURL('image/webp', 0.8),
            jpg: c.toDataURL('image/jpeg', 0.8),
          });
        }
        return { w, h, out };
      },
      { dataUrl, crop: s.crop ?? null, widths: s.widths },
    );
    for (const o of info.out) {
      const base = join(outDir, `${name}-${o.width}`);
      const bin = (d) => Buffer.from(d.slice(d.indexOf(',') + 1), 'base64');
      writeFileSync(`${base}.webp`, bin(o.webp));
      writeFileSync(`${base}.jpg`, bin(o.jpg));
      if (hasSips) {
        const png = join(tmp, `${name}-${o.width}.png`);
        writeFileSync(png, bin(o.png));
        execFileSync(
          'sips',
          ['-s', 'format', 'avif', '-s', 'formatOptions', '55', png, '--out', `${base}.avif`],
          {
            stdio: 'ignore',
          },
        );
      }
    }
    manifest[name] = { width: info.w, height: info.h, widths: s.widths, alt: s.alt };
    console.log(name);
  }
} finally {
  await browser.close();
  rmSync(tmp, { recursive: true, force: true });
}
writeFileSync(manifestPath, JSON.stringify(manifest, null, 2) + '\n');
