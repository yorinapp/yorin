// @ts-nocheck -- a dev script; Playwright types are not worth the noise here.
// Screenshots of every screen in light and dark against the Vite dev server: `pnpm shots [outDir] [filter]`.
// Uses Playwright's Chromium; the browser build mocks Tauri, so no network or Rust is needed.
import { mkdirSync } from 'node:fs';
import { chromium } from 'playwright';

const base = process.env.YORIN_URL ?? 'http://localhost:5174';
const out = process.argv[2] ?? 'shots';
const filter = process.argv[3];
mkdirSync(out, { recursive: true });

const settings = (scheme, extra = {}) => ({
  version: 1,
  themeMode: scheme,
  onboarded: true,
  seenRelease: '2026-11-desktop-m0',
  checkUpdates: true,
  ...extra,
});

/** Novels on and current (what's new already seen, so no sheet covers the screen). */
const novels = {
  mode: 'novels',
  enabledModes: { manga: true, anime: true, movies: true, novels: true },
  seenRelease: '2026-12-desktop-0.1.21',
};

/** The latest release already seen, so no What's new sheet covers the screen. */
const current = { seenRelease: '2026-12-desktop-0.1.21' };

/** The newest release already seen (library extras screens). */
const fresh = { seenRelease: '2026-12-desktop-0.1.21' };

/** The newest release already seen (the Suggestions screens). */
const latest = '2027-01-desktop-0.1.31';

/** Setup sync (docs/setup-sync.md): the browser mock's account, signed in and let in from the waitlist. */
async function signedIn(p) {
  await p.getByRole('switch', { name: 'Yorin account (beta)' }).click();
  await p.getByRole('button', { name: 'Continue with Google' }).click();
  await p.waitForTimeout(1200);
  await p.getByLabel('Invite code').fill('YORIN2026');
  await p.getByRole('button', { name: 'Join' }).click();
  await p.waitForTimeout(1200);
}

/** The mock catalogue's first titles as personal data names them (`source\nurl`): queue, lists and scores. */
const mockSources = [
  '4871203394512287041',
  '4871203394512287041',
  '6120558790013345312',
  '2290017744560012238',
  '5004433221100998877',
  '4871203394512287041',
];
const mockTitles = [
  'Lanternfall Station',
  "The Clockmaker's Second Apprentice",
  'Saltwind Ledger',
  'Nine Bells Under Kessa',
  'Moth and Meridian',
  'Paper Crane Protocol',
];
const slug = (t) =>
  t
    .toLowerCase()
    .normalize('NFD')
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-|-$/g, '');
const mockKey = (i) => `${mockSources[i]}\n/title/${slug(mockTitles[i])}`;
const personal = {
  ratings: {
    [mockKey(0)]: { score: 9, note: 'Slow start, worth it.' },
    [mockKey(2)]: { score: 8, note: '' },
  },
  queue: [mockKey(2), mockKey(0), mockKey(4), mockKey(3)],
  lists: [
    { id: 'l1', name: 'Top 10 mystery', series: [mockKey(0), mockKey(2), mockKey(5)] },
    { id: 'l2', name: 'Comfort reads', series: [mockKey(4)] },
  ],
};

/** [name, path, settings overrides, optional action] */
const screens = [
  ['home-manga', '/', { mode: 'manga' }],
  [
    'stats',
    '/stats',
    { mode: 'manga', seenRelease: '2026-12-desktop-0.1.21' },
    async (p) => {
      await p.waitForTimeout(600);
    },
  ],
  [
    'home-habits',
    '/',
    { mode: 'manga', seenRelease: '2026-12-desktop-0.1.21', habits: { goalEnabled: true, dailyGoal: 5 } },
    async (p) => {
      await p.waitForTimeout(1500);
    },
  ],
  [
    'settings-habits',
    '/settings/habits',
    {
      mode: 'manga',
      seenRelease: '2026-12-desktop-0.1.21',
      habits: { goalEnabled: true, readingLock: true },
    },
  ],
  [
    'stats-year',
    `/stats/year/${new Date().getFullYear()}`,
    { mode: 'manga', seenRelease: '2026-12-desktop-0.1.21' },
  ],
  ['recaps', '/recaps', { mode: 'manga', seenRelease: '2026-12-desktop-0.1.21' }],
  [
    'recap-detail',
    '/recaps',
    { mode: 'manga', seenRelease: '2026-12-desktop-0.1.21' },
    async (p) => {
      await p.waitForTimeout(600);
      await p.locator('button.row').nth(1).click();
      await p.waitForTimeout(800);
    },
  ],
  ['home-anime', '/', { mode: 'anime' }],
  ['home-movies', '/', { mode: 'movies' }],
  ['library-manga', '/library', { mode: 'manga' }],
  ['library-movies', '/library', { mode: 'movies' }],
  ['update-preview', '/library/update-preview', { mode: 'manga', ...fresh }],
  [
    'update-preview-skipped',
    '/library/update-preview',
    { mode: 'manga', ...fresh },
    async (p) => {
      await p.getByRole('radio', { name: 'Skipped' }).click();
    },
  ],
  ['upcoming', '/library/upcoming', { mode: 'manga', ...fresh }],
  ['surprise-me', '/library/surprise', { mode: 'manga', ...fresh }],
  [
    'plan',
    '/plan',
    {
      mode: 'manga',
      personal: {
        ...personal,
        dailyCounts: { [mockKey(2)]: 2, [mockKey(0)]: 1, [mockKey(4)]: 3, [mockKey(3)]: 1 },
      },
      habits: { goalEnabled: true, goalMode: 'queue' },
      ...fresh,
    },
    async (p) => {
      await p.waitForTimeout(1200);
    },
  ],
  ['binge-queue', '/library/queue', { mode: 'manga', personal, ...fresh }],
  ['top-lists', '/library/lists', { mode: 'manga', personal, ...fresh }],
  ['top-list', '/library/lists/l1', { mode: 'manga', personal, ...fresh }],
  ['manga-extras', '/manga/1', { mode: 'manga', personal, ...fresh }],
  // Suggestions (docs/suggestions.md): the section on a title page, the menu on a recommendation, See all, states.
  ...[
    ['suggestions-title', '', {}],
    ['suggestions-loading', '?sugg=loading', {}],
    ['suggestions-empty', '?sugg=empty', {}],
    ['suggestions-partial', '?sugg=partial', {}],
    ['suggestions-error', '?sugg=error', {}],
    ['suggestions-collapsed', '', { suggestions: { collapsed: true } }],
  ].map(([name, query, extra]) => [
    name,
    `/manga/1${query}`,
    { mode: 'manga', seenRelease: latest, ...extra },
    async (p) => {
      await p.locator('section[aria-label="Suggestions"]').scrollIntoViewIfNeeded();
      await p.waitForTimeout(1600);
      await p.locator('section[aria-label="Suggestions"]').scrollIntoViewIfNeeded();
    },
  ]),
  [
    'suggestions-menu',
    '/manga/1',
    { mode: 'manga', seenRelease: latest },
    async (p) => {
      await p.locator('section[aria-label="Suggestions"]').scrollIntoViewIfNeeded();
      await p.waitForTimeout(1600);
      await p.locator('section[aria-label="Suggestions"] button[title*="AL"]').first().click();
      await p.waitForTimeout(400);
    },
  ],
  [
    'suggestions-all',
    '/suggestions?row=recommended&kind=manga&manga=1&title=Lanternfall%20Station&source=4871203394512287041%7CExample%20Source',
    { mode: 'manga', seenRelease: latest },
    async (p) => {
      await p.waitForTimeout(1500);
    },
  ],
  [
    'suggestions-all-source',
    '/suggestions?row=source&kind=manga&manga=1&title=Lanternfall%20Station&source=4871203394512287041%7CExample%20Source',
    { mode: 'manga', seenRelease: latest },
    async (p) => {
      await p.waitForTimeout(1500);
    },
  ],
  [
    'suggestions-settings',
    '/settings/library',
    { mode: 'manga', seenRelease: latest },
    async (p) => {
      await p.getByText('From the source').first().scrollIntoViewIfNeeded();
    },
  ],
  ['manga-page', '/title/manga/witch-hat', { mode: 'manga' }],
  ['anime-page', '/title/anime/1', { mode: 'anime', ...current }],
  ['movie-page', '/title/movie/5', { mode: 'movies' }],
  [
    'watch-episode',
    '/watch?episode=2',
    { mode: 'anime' },
    async (p) => {
      await p.waitForTimeout(4000);
    },
  ],
  [
    'watch-playing-from',
    '/watch?episode=2&media=1',
    { mode: 'anime', ...current },
    async (p) => {
      await p.waitForTimeout(1200);
    },
  ],
  [
    'watch-switch-source',
    '/watch?episode=2&media=1',
    { mode: 'anime', ...current },
    async (p) => {
      await p.waitForTimeout(4000);
      await p.getByRole('button', { name: 'Sources and quality' }).click();
      await p.waitForTimeout(600);
    },
  ],
  [
    'addon-browse',
    '/addon/https%3A%2F%2Fext.example.invalid%2Fanimehub%2Fmanifest.json',
    { mode: 'anime', ...current },
  ],
  ['discover-movies', '/discover', { mode: 'movies', ...current }],
  ['tv-page', '/title/tv/3', { mode: 'movies' }],
  // Title pages (Settings › Appearance › Title pages) and the edit sheet.
  [
    'titlepages-editor',
    '/settings/appearance',
    { mode: 'manga', ...current },
    async (p) => {
      await p.getByRole('button', { name: /Customize title pages/ }).click();
      await p.waitForTimeout(500);
    },
  ],
  [
    'titlepages-editor-compact',
    '/settings/appearance',
    {
      mode: 'manga',
      ...current,
      titlePages: {
        manga: {
          barStyle: 'compact',
          iconColor: 'white',
          barButtons: ['library', 'tracking', 'webView', 'edit'],
          topShare: true,
        },
      },
    },
    async (p) => {
      await p.getByRole('button', { name: /Customize title pages/ }).click();
      await p.waitForTimeout(500);
    },
  ],
  [
    'manga-title-tiles',
    '/manga/1',
    {
      mode: 'manga',
      ...current,
      titlePages: { manga: { barStyle: 'tiles', barButtons: ['library', 'tracking', 'webView', 'edit'] } },
    },
    async (p) => {
      await p.waitForTimeout(900);
    },
  ],
  [
    'books-title-bar',
    '/novel/1',
    {
      ...novels,
      ...current,
      titlePages: {
        books: { barStyle: 'tiles', barButtons: ['library', 'tracking', 'webView', 'download'] },
      },
    },
    async (p) => {
      await p.waitForTimeout(900);
    },
  ],
  [
    'show-title-bar',
    '/title/anime/1',
    {
      mode: 'anime',
      ...current,
      titlePages: {
        anime: {
          barStyle: 'connected',
          barButtons: ['library', 'tracking', 'download', 'selectChapters', 'webView'],
        },
      },
    },
    async (p) => {
      await p.waitForTimeout(1200);
    },
  ],
  [
    'manga-edit',
    '/manga/1',
    { mode: 'manga', ...current, titlePages: { manga: { barButtons: ['library', 'tracking', 'edit'] } } },
    async (p) => {
      await p.waitForTimeout(800);
      await p.getByRole('button', { name: 'Edit', exact: true }).first().click();
      await p.waitForTimeout(600);
    },
  ],
  ['sources-manga', '/sources?kind=manga', { mode: 'manga', seenRelease: latest }],
  ['sources-movies', '/sources?kind=movies', { mode: 'movies', seenRelease: latest }],
  ['sources-all', '/sources?kind=all', { ...novels, mode: 'manga' }],
  [
    'sources-pinned',
    '/sources?kind=manga',
    { mode: 'manga', seenRelease: latest },
    async (p) => {
      await p.getByRole('button', { name: 'Options for Atlas Scans' }).click();
      await p.getByRole('menuitem', { name: 'Pin' }).click();
      await p.waitForTimeout(400);
    },
  ],
  ['sources-health', '/sources/health', { mode: 'manga', seenRelease: latest }],
  ['sources-movies-tv', '/sources?kind=movies', { mode: 'movies', seenRelease: latest }],
  ['sources-anime', '/sources?kind=anime', { mode: 'anime', seenRelease: latest }],
  [
    'sources-add-link',
    '/sources?kind=all&add=https%3A%2F%2Fbig-repo.example%2Findex.json',
    { mode: 'manga', seenRelease: latest },
  ],
  [
    'sources-add-pick',
    '/sources?kind=all&add=https%3A%2F%2Fbig-repo.example%2Findex.json',
    { mode: 'manga', seenRelease: latest },
    async (p) => {
      // The pick list before adding.
      await p.getByRole('button', { name: /^Add repo/ }).waitFor();
      for (const i of [0, 1, 2]) await p.getByRole('checkbox').nth(i).click();
    },
  ],
  [
    'sources-bigrepo',
    '/sources?kind=all&add=https%3A%2F%2Fbig-repo.example%2Findex.json',
    { mode: 'manga', seenRelease: latest },
    async (p) => {
      await p.getByRole('button', { name: /^Add repo/ }).click();
      await p.waitForTimeout(2500);
      await p.getByRole('button', { name: /more on the repo/ }).click();
      await p.waitForTimeout(800);
    },
  ],
  [
    'sources-browse',
    '/discover',
    { mode: 'manga', seenRelease: latest, showEveryLanguage: true },
    async (p) => {
      await p.getByRole('region', { name: 'Sources' }).scrollIntoViewIfNeeded();
      await p.waitForTimeout(400);
    },
  ],
  [
    'sources-languages',
    '/sources?kind=manga',
    { mode: 'manga', seenRelease: latest, showEveryLanguage: true },
    async (p) => {
      await p
        .getByRole('button', { name: /^Language of / })
        .first()
        .click();
      await p.waitForTimeout(300);
    },
  ],
  ['library-anime', '/library', { mode: 'anime' }],
  ['discover-anime', '/discover', { mode: 'anime', ...current }],
  [
    'search',
    '/search',
    { mode: 'manga' },
    async (p) => {
      await p.keyboard.type('blue');
    },
  ],
  ['updates', '/updates', {}],
  ['downloads', '/downloads', {}],
  ['settings-appearance', '/settings/appearance', {}],
  ['settings-general', '/settings/general', {}],
  ['settings-about', '/settings/about', current],
  ['settings-discord', '/settings/discord', current],
  // Settings › Yorin server (docs/design/yorin-server): the browser mock starts in the state named in the address.
  ['yorin-server-off', '/settings/server?yorinServer=off', current],
  ['yorin-server-running', '/settings/server?yorinServer=shared', current],
  ['yorin-server-other-titles', '/settings/server?yorinServer=shared', current],
  ['yorin-server-failed', '/settings/server?yorinServer=failed', current],
  ['yorin-server-downloading', '/settings/server?yorinServer=downloading', current],
  ['account-card-signed-out', '/settings/general', { seenRelease: novels.seenRelease }],
  [
    'account-card-signed-in',
    '/settings/account',
    { seenRelease: novels.seenRelease },
    async (p) => {
      await signedIn(p);
      await p.getByRole('link', { name: 'General' }).click();
      await p.waitForTimeout(600);
    },
  ],
  [
    'account-card-needs-you',
    '/settings/account',
    { seenRelease: novels.seenRelease },
    async (p) => {
      await signedIn(p);
      await p.getByRole('button', { name: 'Sync now' }).click();
      await p.waitForTimeout(1600);
      await p.getByRole('link', { name: 'General' }).click();
      await p.waitForTimeout(600);
    },
  ],
  [
    'setup-account',
    '/settings/account',
    { seenRelease: novels.seenRelease },
    async (p) => {
      await signedIn(p);
      await p.getByRole('button', { name: 'Sync now' }).click();
      await p.waitForTimeout(1600);
      await p.getByText('Set up from your account', { exact: true }).last().scrollIntoViewIfNeeded();
    },
  ],
  [
    'setup-dialog',
    '/settings/account',
    { seenRelease: novels.seenRelease },
    async (p) => {
      await signedIn(p);
      await p.getByText('Set up from your account').first().click();
      await p.waitForTimeout(600);
      await p.getByText('Not on this device').click();
    },
  ],
  [
    'setup-dialog-set-up',
    '/settings/account',
    { seenRelease: novels.seenRelease },
    async (p) => {
      await signedIn(p);
      await p.getByText('Set up from your account').first().click();
      await p.waitForTimeout(600);
      await p.getByText('Set up', { exact: true }).click();
    },
  ],
  [
    'setup-sources-card',
    '/settings/account',
    { mode: 'manga', seenRelease: novels.seenRelease },
    async (p) => {
      await signedIn(p);
      await p
        .getByRole('link', { name: /Sources/ })
        .first()
        .click();
      await p.waitForTimeout(1500);
    },
  ],
  ['settings-player', '/settings/player', {}],
  [
    'settings-subtitles',
    '/settings/player',
    {
      player: {
        subtitles: {
          size: 26,
          weight: 'bold',
          color: 'yellow',
          background: 0.55,
          edge: 'shadow',
          position: 0.1,
          overrideAss: true,
        },
      },
    },
    async (p) => {
      await p.getByRole('button', { name: 'Reset to default' }).scrollIntoViewIfNeeded();
    },
  ],
  [
    'watch-subtitle-style',
    '/watch?episode=2',
    { mode: 'anime' },
    async (p) => {
      await p.waitForTimeout(3000);
      await p.getByRole('button', { name: 'Audio and subtitles' }).click();
      await p.waitForTimeout(400);
      await p.getByRole('button', { name: /Style…/ }).click();
      await p.waitForTimeout(500);
    },
  ],
  [
    'palette',
    '/',
    { mode: 'anime' },
    async (p) => {
      await p.keyboard.press('Meta+k');
      await p.keyboard.type('fri');
    },
  ],
  [
    'context-menu',
    '/library',
    { mode: 'manga' },
    async (p) => {
      await p.locator('[data-grid-item]').nth(1).click({ button: 'right' });
    },
  ],
  ['whatsnew-1', '/', { seenRelease: '' }],
  [
    'whatsnew-2',
    '/',
    { seenRelease: '' },
    async (p) => {
      await p.getByRole('button', { name: 'Continue' }).click();
      await p.waitForTimeout(700);
    },
  ],
  [
    'whatsnew-3',
    '/',
    { seenRelease: '' },
    async (p) => {
      for (let i = 0; i < 2; i++) {
        await p.getByRole('button', { name: 'Continue' }).click();
        await p.waitForTimeout(500);
      }
    },
  ],
  [
    'whatsnew-4',
    '/',
    { seenRelease: '' },
    async (p) => {
      for (let i = 0; i < 3; i++) {
        await p.getByRole('button', { name: 'Continue' }).click();
        await p.waitForTimeout(500);
      }
    },
  ],
  [
    'update-available',
    '/',
    {},
    async (p) => {
      await p.waitForTimeout(2600);
      await p.getByRole('button', { name: /Update available/ }).click();
    },
  ],
  [
    'update-progress',
    '/',
    {},
    async (p) => {
      await p.waitForTimeout(2600);
      await p.getByRole('button', { name: /Update available/ }).click();
      await p.getByRole('button', { name: 'Install update' }).click();
      await p.waitForTimeout(1000);
    },
  ],
  ['welcome-1', '/welcome', { onboarded: false }],
  [
    'welcome-2',
    '/welcome',
    { onboarded: false },
    async (p) => {
      await p.getByRole('button', { name: 'Get started' }).click();
      await p.waitForTimeout(600);
    },
  ],
  [
    'welcome-3',
    '/welcome',
    { onboarded: false },
    async (p) => {
      await p.getByRole('button', { name: 'Get started' }).click();
      await p.waitForTimeout(400);
      await p.getByRole('button', { name: 'Continue' }).click();
      await p.waitForTimeout(600);
    },
  ],
  [
    'welcome-4',
    '/welcome',
    { onboarded: false },
    async (p) => {
      await p.getByRole('button', { name: 'Get started' }).click();
      for (let i = 0; i < 2; i++) {
        await p.waitForTimeout(400);
        await p.getByRole('button', { name: 'Continue' }).click();
      }
      await p.waitForTimeout(600);
    },
  ],
  [
    'welcome-5',
    '/welcome',
    { onboarded: false },
    async (p) => {
      await p.getByRole('button', { name: 'Get started' }).click();
      for (let i = 0; i < 3; i++) {
        await p.waitForTimeout(400);
        await p.getByRole('button', { name: 'Continue' }).click();
      }
      await p.waitForTimeout(600);
    },
  ],
  [
    'welcome-6',
    '/welcome',
    { onboarded: false },
    async (p) => {
      await p.getByRole('button', { name: 'Get started' }).click();
      for (let i = 0; i < 4; i++) {
        await p.waitForTimeout(400);
        await p
          .getByRole('button', { name: /Continue|Skip for now/ })
          .first()
          .click();
      }
      await p.waitForTimeout(700);
    },
  ],
  // Novels (the browser build mocks the plugins, chapters and text; see src/lib/novels/mock.ts).
  ['novels-home', '/', novels],
  ['novels-library', '/library', novels],
  ['novels-title', '/novel/1', novels],
  ['novels-title-book', '/novel/7', novels],
  [
    'novels-title-bookfiles',
    '/novel/1',
    novels,
    async (p) => {
      await p.getByRole('button', { name: 'Download book' }).click();
      await p.waitForTimeout(900);
    },
  ],
  ['novels-sources', '/sources?kind=novels', novels],
  [
    'novels-add-server',
    '/sources?kind=novels',
    novels,
    async (p) => {
      await p.getByRole('button', { name: 'Add server' }).first().click();
      await p.waitForTimeout(500);
    },
  ],
  ['novels-server', '/novel-server/5101', novels],
  [
    'novels-server-books',
    '/novel-server/5101',
    novels,
    async (p) => {
      await p.getByRole('button', { name: /New books/ }).click();
      await p.waitForTimeout(900);
    },
  ],
  [
    'novels-server-book',
    '/novel-server/5101',
    novels,
    async (p) => {
      await p.getByRole('button', { name: /New books/ }).click();
      await p.waitForTimeout(900);
      await p.locator('.grid a.card').first().click();
      await p.waitForTimeout(500);
    },
  ],
  ['novels-server-auth', '/novel-server/5102', novels],
  ['novels-server-offline', '/novel-server/5103', novels],
  ['novels-gutenberg', '/sources/novel/gutenberg', novels],
  [
    'novels-gutenberg-book',
    '/sources/novel/gutenberg',
    novels,
    async (p) => {
      await p.locator('.grid a.card').first().click();
      await p.waitForTimeout(900);
    },
  ],
  ['novels-title-pdf', '/novel/8', novels],
  [
    'novels-reader-pdf',
    '/novel-reader?chapter=228',
    { ...novels, novels: { theme: 'paper', followSystem: false } },
    async (p) => {
      await p.waitForTimeout(1500);
      await p.keyboard.press('Escape');
    },
  ],
  [
    'novels-reader-pdf-night',
    '/novel-reader?chapter=228',
    { ...novels, novels: { theme: 'night', followSystem: false } },
    async (p) => {
      await p.waitForTimeout(1500);
      await p.keyboard.press('p');
      await p.waitForTimeout(500);
    },
  ],
  ['novels-browse', '/sources/novel/1101', novels],
  ['novels-updates', '/updates', novels],
  [
    'novels-reader-paper',
    '/novel-reader?chapter=13',
    { ...novels, novels: { theme: 'paper', followSystem: false } },
    async (p) => {
      await p.waitForTimeout(800);
    },
  ],
  [
    'novels-reader-night',
    '/novel-reader?chapter=13',
    { ...novels, novels: { theme: 'night', followSystem: false } },
    async (p) => {
      await p.waitForTimeout(800);
      await p.keyboard.press('Escape');
    },
  ],
  // The reader's settings sheet, one shot per section (a custom theme with a low-contrast text colour shows the warning).
  ...['Text', 'Page', 'Colours', 'Content', 'Reading', 'Profiles'].map((tab) => [
    `reader-${tab.toLowerCase()}`,
    '/novel-reader?chapter=13',
    {
      ...novels,
      novels: {
        theme: 'custom',
        customBg: '#FFFFFF',
        customFg: '#8A8A8A',
        followSystem: false,
        fontSize: 20,
        profiles: [
          { name: 'Night reading', settings: { theme: 'black', fontSize: 22 } },
          { name: 'Large print', settings: { fontSize: 32, lineSpacing: 1.9 } },
        ],
      },
    },
    async (p) => {
      await p.waitForTimeout(800);
      await p.keyboard.press('s');
      await p.waitForTimeout(400);
      await p.getByRole('tab', { name: tab }).click();
      await p.waitForTimeout(400);
    },
  ]),
  [
    'reader-aloud',
    '/novel-reader?chapter=13',
    { ...novels, novels: { theme: 'sepia', followSystem: false, status: 'timeLeft', clock: true } },
    async (p) => {
      await p.waitForTimeout(800);
      await p.keyboard.press('a');
      await p.waitForTimeout(800);
    },
  ],
  [
    'reader-aloud-controls',
    '/novel-reader?chapter=13',
    { ...novels, novels: { theme: 'night', followSystem: false } },
    async (p) => {
      await p.waitForTimeout(800);
      await p.keyboard.press('a');
      await p.keyboard.press('Escape');
      await p.waitForTimeout(800);
    },
  ],
  // Reader layouts and status lines (the status line, header and clock live in the shared reader).
  ...[
    ['two-col', { columns: '2' }],
    ['scroll', { mode: 'scroll', status: 'percent' }],
    ['status-percent', { status: 'percent' }],
    ['status-page', { status: 'page' }],
    ['status-time', { status: 'timeLeft', clock: true, header: true }],
  ].map(([name, prefs]) => [
    `reader-${name}`,
    '/novel-reader?chapter=13',
    { ...novels, novels: { theme: 'paper', followSystem: false, ...prefs } },
    async (p) => {
      await p.waitForTimeout(900);
    },
  ]),
  [
    'reader-autoscroll',
    '/novel-reader?chapter=13',
    { ...novels, novels: { theme: 'paper', followSystem: false, mode: 'scroll', autoScroll: 4 } },
    async (p) => {
      await p.waitForTimeout(800);
      await p.keyboard.press('Escape');
      await p.getByRole('button', { name: 'Start auto-scroll' }).click();
      await p.waitForTimeout(600);
    },
  ],
  [
    'reader-aloud-bars',
    '/novel-reader?chapter=13',
    { ...novels, novels: { theme: 'paper', followSystem: false, status: 'percent' } },
    async (p) => {
      await p.waitForTimeout(800);
      await p.keyboard.press('Escape');
      await p.keyboard.press('a');
      await p.waitForTimeout(800);
    },
  ],
  [
    'novels-categories',
    '/library',
    novels,
    async (p) => {
      await p.getByRole('button', { name: /Edit categories/ }).click();
      await p.waitForTimeout(500);
    },
  ],
  // Novels Phase 3: Discover rows, a catalogue book's sheet with Find a copy, tracking (Hardcover) and book search.
  ['novels-discover', '/discover', novels],
  [
    'novels-book-sheet',
    '/discover',
    novels,
    async (p) => {
      await p.waitForTimeout(1200);
      await p
        .getByRole('link', { name: /Lanterns of the Ninth Moon/ })
        .first()
        .click();
      await p.waitForTimeout(400);
    },
  ],
  [
    'novels-track-book',
    '/novel/7',
    novels,
    async (p) => {
      await p.waitForTimeout(600);
      await p.getByTitle(/^Track this/).click();
      await p.waitForTimeout(600);
    },
  ],
  [
    'novels-track-light',
    '/novel/3',
    novels,
    async (p) => {
      await p.waitForTimeout(600);
      await p.getByTitle(/^Track this/).click();
      await p.waitForTimeout(600);
    },
  ],
  [
    'settings-tracking-hardcover',
    '/settings/tracking',
    novels,
    async (p) => {
      await p.waitForTimeout(500);
      // Hardcover is the fourth Log in button (MyAnimeList, Kitsu, MangaUpdates, Hardcover, then Simkl).
      await p.getByRole('button', { name: 'Log in' }).nth(3).click();
      await p.waitForTimeout(500);
    },
  ],
  ['novels-search-books', '/search?q=lantern&scope=novels', novels],
  ['novels-title-other', '/novel/9', novels],
  ['novels-title-missing', '/novel/10', novels],
  ['novels-title-longtitle', '/novel/11', novels],
  ['novels-history', '/history', novels],
  [
    'novels-source-settings',
    '/sources?kind=novels',
    novels,
    async (p) => {
      await p.waitForTimeout(600);
      await p
        .getByRole('button', { name: /^Settings for/ })
        .first()
        .click();
      await p.waitForTimeout(500);
    },
  ],
  // Import from Stremio (docs/stremio-import.md): the browser mock stops at each step with ?mockStremio=.
  [
    'stremio-import-settings',
    '/settings/tracking',
    current,
    async (p) => {
      await p.getByText('Import from Stremio').first().scrollIntoViewIfNeeded();
    },
  ],
  ...[
    ['link', 'link', null],
    [
      'preview',
      'preview',
      async (p) => {
        // Keyboard modality, so the focus ring on Import shows as it does for a keyboard user.
        await p.keyboard.press('Shift+Tab');
        await p.keyboard.press('Tab');
      },
    ],
    ['progress', 'progress', null],
    [
      'result',
      'result',
      async (p) => {
        await p.getByRole('button', { name: 'Show skipped' }).click();
      },
    ],
    ['failed', 'failed', null],
    [
      'connected',
      'result',
      async (p) => {
        await p.getByRole('button', { name: 'Done' }).click();
        await p.waitForTimeout(400);
      },
    ],
  ].map(([name, state, more]) => [
    `stremio-import-${name}`,
    `/settings/tracking?mockStremio=${state}`,
    current,
    async (p) => {
      await p.waitForTimeout(400);
      await p.getByRole('button', { name: 'Sign in…' }).click();
      await p.waitForTimeout(700);
      if (more) await more(p);
    },
  ]),
  [
    'live-text-download',
    '/reader?mock',
    current,
    async (p) => {
      await p.waitForTimeout(600);
      await p.keyboard.press('l');
      await p.waitForTimeout(700);
    },
  ],
  [
    'live-text-selected',
    '/reader?mock',
    current,
    async (p) => {
      await p.waitForTimeout(600);
      await p.keyboard.press('l');
      await p.getByRole('button', { name: /Download/ }).click();
      await p.getByText('Select text with the mouse').waitFor({ timeout: 8000 });
      const line = p.locator('.live .line').first();
      const box = await line.boundingBox();
      await p.mouse.move(box.x + 2, box.y + box.height / 2);
      await p.mouse.down();
      await p.mouse.move(box.x + box.width * 0.6, box.y + box.height / 2, { steps: 8 });
      await p.mouse.up();
    },
  ],
  [
    'parity-e-reader-panel',
    '/reader?mock',
    current,
    async (p) => {
      await p.waitForTimeout(600);
      await p.keyboard.press('s');
      await p.waitForTimeout(500);
      await p.getByRole('radio', { name: '30 m' }).click();
      await p.getByLabel('Enhance low-resolution pages').scrollIntoViewIfNeeded();
    },
  ],
  [
    'parity-e-reader-sleep',
    '/reader?mock',
    current,
    async (p) => {
      await p.waitForTimeout(600);
      await p.keyboard.press('s');
      await p.waitForTimeout(400);
      await p.getByRole('radio', { name: 'Chapter' }).click();
      await p.keyboard.press('Escape');
      await p.keyboard.press('End');
      await p.waitForTimeout(900);
    },
  ],
  [
    'parity-e-send-to-tv',
    '/settings/sync',
    current,
    async (p) => {
      await p.getByRole('button', { name: 'Send…' }).click();
      await p
        .getByLabel("The code's link")
        .fill('yorin-transfer://192.168.1.20:41234?t=abc&k=AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8&v=1');
      await p.getByRole('button', { name: 'Continue' }).click();
      await p.waitForTimeout(600);
    },
  ],
  [
    'parity-e-paperback',
    '/settings/sync',
    current,
    async (p) => {
      await p.evaluate(() => localStorage.setItem('yorin-mock-pick', 'pas4'));
      await p.getByRole('button', { name: 'Choose file…' }).click();
      await p.waitForTimeout(1600);
      await p.getByRole('button', { name: 'Restore', exact: true }).click();
      await p.waitForTimeout(2600);
    },
  ],
  // Pin to top (right-click menu) and Home's Recently added row.
  [
    'library-pin-menu',
    '/library',
    { mode: 'manga', ...current },
    async (p) => {
      await p.waitForTimeout(600);
      await p.locator('[data-entry-id]').nth(4).click({ button: 'right' });
      await p.waitForTimeout(300);
    },
  ],
  [
    'home-recent',
    '/',
    { mode: 'manga', ...current },
    async (p) => {
      await p.waitForTimeout(1200);
      await p.getByRole('heading', { name: 'Recently added' }).scrollIntoViewIfNeeded();
      await p.evaluate(() => {
        const h = [...document.querySelectorAll('h2')].find((x) => x.textContent === 'Recently added');
        h?.scrollIntoView({ block: 'start' });
        window.scrollBy(0, -40);
      });
    },
  ],
  // Update errors: the banner on Updates, and its sheet.
  ['updates-errors-banner', '/updates', { mode: 'manga', ...current }],
  [
    'update-errors',
    '/updates',
    { mode: 'manga', ...current },
    async (p) => {
      await p.getByRole('button', { name: 'View errors' }).click();
      await p.waitForTimeout(500);
    },
  ],
  // Anime / Movies & TV categories: where each shows, and the Show in menu.
  [
    'media-categories-show-in',
    '/settings/library',
    { mode: 'anime', ...current },
    async (p) => {
      await p
        .getByRole('button', { name: /Edit categories/ })
        .nth(1)
        .click();
      await p.waitForTimeout(500);
      await p
        .getByRole('button', { name: /^Show in/ })
        .nth(2)
        .click();
      await p.waitForTimeout(300);
    },
  ],
  // Translation (docs/translation-engine.md): the browser build mocks the engine; `?mockTranslation=full` adds a key,
  // a downloaded model, a local Ollama and a filled cache.
  [
    'translation-settings',
    '/settings/translation?mockTranslation=full',
    { seenRelease: '2026-12-desktop-0.1.21' },
  ],
  [
    'translation-key-sheet',
    '/settings/translation?mockTranslation=full',
    { seenRelease: '2026-12-desktop-0.1.21' },
    async (p) => {
      await p.getByRole('button', { name: 'My AI keys' }).first().click();
      await p
        .getByRole('button', { name: /Google Gemini/ })
        .first()
        .click();
      await p.waitForTimeout(500);
    },
  ],
  [
    'translation-keys',
    '/settings/translation?mockTranslation=full',
    { seenRelease: '2026-12-desktop-0.1.21' },
    async (p) => {
      await p.getByRole('button', { name: 'My AI keys' }).first().click();
      await p.waitForTimeout(400);
    },
  ],
  [
    'translation-ondevice',
    '/settings/translation?mockTranslation=full',
    { seenRelease: '2026-12-desktop-0.1.21' },
    async (p) => {
      await p
        .getByRole('button', { name: /^On device/ })
        .first()
        .click();
      await p.waitForTimeout(400);
      await p.getByRole('button', { name: 'Use', exact: true }).first().click();
      await p.getByRole('button', { name: 'Download' }).first().click();
      await p.waitForTimeout(1500);
    },
  ],
  [
    'translation-popover',
    '/watch?episode=2&mockTranslation=full',
    { mode: 'anime', seenRelease: '2026-12-desktop-0.1.21' },
    async (p) => {
      await p.waitForTimeout(4000);
      await p.keyboard.press('t');
      await p.waitForTimeout(600);
    },
  ],
  [
    'translation-partial',
    '/watch?episode=2&mockTranslation=full',
    { mode: 'anime', seenRelease: '2026-12-desktop-0.1.21' },
    async (p) => {
      await p.waitForTimeout(4000);
      await p.keyboard.press('t');
      await p.waitForTimeout(400);
      await p.getByRole('button', { name: 'Translate', exact: true }).click();
      await p.waitForTimeout(1200);
    },
  ],
  [
    'translation-book',
    '/novel-reader?chapter=13&mockTranslation=full',
    { ...novels, novels: { theme: 'night', followSystem: false } },
    async (p) => {
      await p.waitForTimeout(900);
      await p.keyboard.press('Meta+t');
      await p.waitForTimeout(2200);
    },
  ],
  [
    'translation-manga',
    '/reader?mock=paged&mockTranslation=full',
    { mode: 'manga', seenRelease: '2026-12-desktop-0.1.21' },
    async (p) => {
      await p.waitForTimeout(1500);
      await p.keyboard.press('Meta+t');
      await p.waitForTimeout(700);
    },
  ],
  ['ds', '/dev/ds', {}],
  ['home-narrow', '/', { mode: 'anime' }, null, { width: 980, height: 640 }],
  ['home-ultrawide', '/', { mode: 'movies' }, null, { width: 2560, height: 1080 }],
  ['home-windows', '/?platform=windows', { mode: 'manga' }],
];

// PLAYWRIGHT_CHROMIUM lets an already-downloaded Chromium be reused (`npx playwright install chromium` otherwise).
const browser = await chromium.launch(
  process.env.PLAYWRIGHT_CHROMIUM ? { executablePath: process.env.PLAYWRIGHT_CHROMIUM } : {},
);
for (const scheme of ['light', 'dark']) {
  for (const [name, path, extra, action, viewport] of screens) {
    if (filter && !name.includes(filter)) continue;
    const context = await browser.newContext({
      viewport: process.env.YORIN_VP
        ? Object.fromEntries(process.env.YORIN_VP.split('x').map((v, i) => [i ? 'height' : 'width', +v]))
        : (viewport ?? { width: 1440, height: 900 }),
      deviceScaleFactor: 1,
      colorScheme: scheme,
    });
    const page = await context.newPage();
    page.on('pageerror', (e) => console.error(`[${name}] pageerror:`, e.message));
    await page.addInitScript(
      (s) => localStorage.setItem('yorin.settings', JSON.stringify(s)),
      settings(scheme, extra),
    );
    await page.goto(base + path, { waitUntil: 'networkidle' });
    await page.waitForTimeout(name.startsWith('whatsnew') ? 1500 : 900);
    if (action)
      await action(page).catch((e) => console.error(`[${name}] action failed:`, e.message.split('\n')[0]));
    await page.waitForTimeout(500);
    await page.screenshot({ path: `${out}/${name}-${scheme}.png` });
    await context.close();
  }
}
await browser.close();
console.log('screenshots written to', out);
