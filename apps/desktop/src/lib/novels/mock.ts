import { coverUrl } from '$lib/api/covers';
import type { ApiError } from '$lib/api/types';
import type {
  Novel,
  NovelCard,
  NovelBook,
  NovelBookResults,
  NovelCatalog,
  NovelCategory,
  NovelChapter,
  NovelChapterOpen,
  NovelContentsNode,
  NovelCopy,
  NovelCopyPlace,
  NovelFilterDef,
  NovelGutenbergPage,
  NovelHistoryItem,
  NovelKind,
  NovelLibraryEntry,
  NovelNavLink,
  NovelOpdsFeed,
  NovelOpdsServer,
  NovelPlugin,
  NovelPublication,
  NovelRepo,
  NovelSetting,
  NovelSource,
  NovelUpdateItem,
  NovelsApi,
} from './api';
import { OPDS_AUTH_PREFIX } from './api';
import type { NovelDetails, NovelDetailsResults, NovelDetailsView } from './api';
import { samplePdfUrl } from './mock-pdf';

/**
 * The browser implementation of `NovelsApi`. Everything is invented (titles, authors, text) and lives in memory: the
 * repository is `novels.example`, the plugins are made up, and the artwork is generated, so screenshots never show a
 * real site, book or cover. `chapterOpen` returns an empty `readerUrl`: the reader frame needs the app's
 * `yorin-book://` protocol, so the browser build shows the chapter text itself.
 */

const DAY = 86_400_000;
const wait = (ms: number) => new Promise<void>((r) => setTimeout(r, ms));
/** `window.__mockSlow = 20` (a test or screenshot hook) stretches every mock answer, to look at loading states. */
const slow = () => Number((globalThis as { __mockSlow?: number }).__mockSlow) || 1;
const latency = (min = 60, spread = 160) => wait((min + Math.random() * spread) * slow());
const fail = (e: ApiError): never => {
  throw e;
};
const notFound = (what: string) => fail({ kind: 'NotFound', message: `${what} isn't here any more` });

const REPO_URL = 'https://novels.example/repo/plugins.json';

interface PluginDef {
  sourceId: string;
  pluginId: string;
  name: string;
  site: string;
  lang: string;
  version: string;
}

const PLUGINS: PluginDef[] = [
  {
    sourceId: '1101',
    pluginId: 'lantern-stories',
    name: 'Lantern Stories',
    site: 'https://lantern.novels.example',
    lang: 'en',
    version: '1.2.0',
  },
  {
    sourceId: '1102',
    pluginId: 'moonlit-reads',
    name: 'Moonlit Reads',
    site: 'https://moonlit.novels.example',
    lang: 'en',
    version: '0.9.4',
  },
  {
    sourceId: '1103',
    pluginId: 'kitsune-letters',
    name: 'Kitsune Letters',
    site: 'https://letters.novels.example',
    lang: 'ja',
    version: '2.0.1',
  },
  // Installed sources with no books of their own: search shows them as "no results", a check and a failure.
  {
    sourceId: '1104',
    pluginId: 'night-shelf',
    name: 'Night Shelf',
    site: 'https://shelf.novels.example',
    lang: 'en',
    version: '1.0.0',
  },
  {
    sourceId: '1105',
    pluginId: 'pine-library',
    name: 'Pine Library',
    site: 'https://pine.novels.example',
    lang: 'en',
    version: '1.1.0',
  },
  {
    sourceId: '1106',
    pluginId: 'salt-archive',
    name: 'Salt Archive',
    site: 'https://salt.novels.example',
    lang: 'en',
    version: '0.3.2',
  },
];

const BOOKS_SOURCE = '1999';
const OPDS_OK = '5101';
const OPDS_AUTH = '5102';
const OPDS_OFFLINE = '5103';
const GUTENBERG = '5201';
/** Chapters of PDF books: the reader shows the sample PDF for them. */
const pdfChapters = new Set<number>();

interface Seed {
  title: string;
  author: string;
  kind: NovelKind;
  status: number;
  genres: string[];
  chapters: number;
  source: string;
  blurb: string;
}

const SEEDS: Seed[] = [
  {
    title: 'The Lantern Keeper',
    author: 'Mira Alder',
    kind: 'web',
    status: 1,
    genres: ['Fantasy', 'Slice of life'],
    chapters: 48,
    source: '1101',
    blurb:
      'Every dusk a keeper climbs the lighthouse stair, and every dusk the sea sends back a different question.',
  },
  {
    title: 'Orchard of Silver Tides',
    author: 'Tomas Wren',
    kind: 'web',
    status: 2,
    genres: ['Fantasy', 'Adventure'],
    chapters: 32,
    source: '1101',
    blurb: 'A harvest that only grows when the tide is out, and a family who forgot why.',
  },
  {
    title: 'A Winter of Paper Birds',
    author: 'Sana Ito',
    kind: 'light',
    status: 1,
    genres: ['Romance', 'Drama'],
    chapters: 24,
    source: '1102',
    blurb: 'Folded notes, a cold school, and a classmate who answers every one of them.',
  },
  {
    title: "The Clockmaker's Apprentice",
    author: 'Edda Marsh',
    kind: 'light',
    status: 1,
    genres: ['Mystery', 'Fantasy'],
    chapters: 40,
    source: '1102',
    blurb: 'Seven clocks in the town square, and each one tells a different hour.',
  },
  {
    title: 'Harbour Lights',
    author: 'Kai Fixture',
    kind: 'web',
    status: 6,
    genres: ['Drama'],
    chapters: 18,
    source: '1103',
    blurb: 'Three ferries, one pier, and the people who wait for them.',
  },
  {
    title: 'Letters from the Ninth Floor',
    author: 'Rin Okabe',
    kind: 'web',
    status: 1,
    genres: ['Mystery', 'Slice of life'],
    chapters: 60,
    source: '1103',
    blurb: 'An apartment block where the lift only stops for those with something to say.',
  },
];

const PARAGRAPHS = [
  'The lamp was lit at dusk, as it had been every evening for longer than anyone in the village could say.',
  'Nobody asked who lit it. The question had worn smooth with asking, and the answer, whatever it was, had stopped mattering.',
  'Rain came in from the west, thin at first, then steady, tapping the roof in a rhythm that was almost a sentence.',
  'She counted the stairs the way she always did, and as always arrived one short of the number she remembered.',
  'There was a letter on the table, folded twice, with her name written in a hand that was not quite her own.',
  'Outside, the harbour bell rang once, and every window on the street went dark at the same moment.',
  '"You were not supposed to find this," he said, and then, more quietly, "but I am glad that you did."',
  'By morning the tide had taken the footprints, and the story with them. Only the lamp remained, still warm.',
];

type MChapter = NovelChapter;

interface MNovel {
  novel: Novel;
  chapters: MChapter[];
}

/** Pinned titles: pin time (ms) by id. */
const pins = new Map<number, number>();

const store = {
  repos: [{ url: REPO_URL, name: 'Example repository' }] as NovelRepo[],
  installed: new Map<string, string>([
    ['1101', '1.2.0'],
    ['1104', '1.0.0'],
    ['1105', '1.1.0'],
    ['1106', '0.3.2'],
  ]),
  novels: new Map<number, MNovel>(),
  categories: [
    { id: 1, name: 'Reading', sort: 0 },
    { id: 2, name: 'Later', sort: 1 },
  ] as NovelCategory[],
  history: new Map<number, number>(),
  nextId: 1,
  nextChapterId: 1,
  nextCategoryId: 3,
};

const listeners = new Set<() => void>();
const changed = () => listeners.forEach((l) => l());

function makeChapters(novelId: number, count: number, now: number): MChapter[] {
  return Array.from({ length: count }, (_, i) => ({
    id: store.nextChapterId++,
    novelId,
    url: `chapter/${novelId}/${i + 1}`,
    name: `Chapter ${i + 1}: ${['Dusk', 'The Stair', 'Salt', 'A Letter', 'The Bell', 'Low Tide', 'Paper', 'Morning'][i % 8]}`,
    number: i + 1,
    volume: Math.floor(i / 12) + 1,
    order: i,
    dateUpload: now - (count - i) * DAY,
    dateFetch: 0,
    read: false,
    bookmark: false,
    locator: null,
    progress: 0,
    lastRead: 0,
    downloaded: false,
  }));
}

function addNovel(seed: Seed, favorite: boolean, now: number): MNovel {
  const id = store.nextId++;
  const novel: Novel = {
    id,
    sourceId: seed.source,
    sourceName: PLUGINS.find((p) => p.sourceId === seed.source)?.name ?? null,
    kind: seed.kind,
    url: `novel/${id}`,
    title: seed.title,
    author: seed.author,
    artist: null,
    description: seed.blurb,
    genres: seed.genres,
    status: seed.status,
    coverUrl: coverUrl(`novel-${id}`, seed.title),
    favorite,
    initialized: true,
    dateAdded: favorite ? now - 20 * DAY : 0,
    lastUpdate: now,
    categoryIds: [],
    webUrl: `${PLUGINS.find((p) => p.sourceId === seed.source)?.site ?? 'https://novels.example'}/novel/${id}`,
    fileMissing: false,
    hasBookFiles: seed.kind !== 'book' && seed.source === PLUGINS[0]?.sourceId,
    fileFormat: seed.kind === 'book' ? (seed.chapters > 1 ? 'epub' : 'pdf') : null,
  };
  const entry = { novel, chapters: makeChapters(id, seed.chapters, now) };
  store.novels.set(id, entry);
  return entry;
}

function seedStore() {
  if (store.novels.size) return;
  const now = Date.now();
  const mine = SEEDS.map((s, i) => addNovel(s, i < 4, now));
  const at = (n: number): MNovel => mine[n] as MNovel;
  // Some reading state, and two chapters that appeared after the novels were added.
  at(0).novel.categoryIds = [1];
  at(2).novel.categoryIds = [1, 2];
  for (const [n, read] of [
    [0, 12],
    [2, 5],
    [3, 3],
  ] as const) {
    const list = at(n).chapters;
    for (const c of list.slice(0, read)) c.read = true;
    const cur = list[read] as MChapter;
    cur.progress = 0.4;
    cur.locator = JSON.stringify({ chapter: String(cur.id), block: 3, offset: 12, progression: 0.4 });
    cur.lastRead = now - (n + 1) * 3_600_000;
    store.history.set(cur.id, cur.lastRead);
  }
  for (const n of [0, 3]) {
    for (const c of at(n).chapters.slice(-2)) c.dateFetch = now - (n + 1) * 5_400_000;
  }
  // A book (imported EPUB), so the library shows all three kinds.
  const book = addNovel(
    {
      title: 'Two Harbours',
      author: 'Kai Fixture',
      kind: 'book',
      status: 2,
      genres: [],
      chapters: 5,
      source: BOOKS_SOURCE,
      blurb: '',
    },
    true,
    now,
  );
  pins.set(at(1).novel.id, now - 86_400_000);
  book.novel.url = 'sha256:' + '0'.repeat(63) + '1';
  book.novel.sourceName = 'Books';
  book.novel.webUrl = null;
  // A PDF from an OPDS server: one chapter, its position a page.
  const pdf = addNovel(
    {
      title: 'Field Notes on Salt',
      author: 'Rae Fixture',
      kind: 'book',
      status: 0,
      genres: [],
      chapters: 1,
      source: OPDS_OK,
      blurb: 'Notes from a salt pan: the rakes, the rain, the ledger.',
    },
    true,
    now,
  );
  origins.set(pdf.novel.id, 'urn:uuid:7d3a0000-0000-4000-8000-000000000102');
  pdf.novel.url = 'sha256:' + '0'.repeat(63) + '5';
  pdf.novel.sourceName = 'Example Library';
  pdf.novel.webUrl = null;
  const chapter = pdf.chapters[0] as MChapter;
  chapter.name = 'Field Notes on Salt';
  pdfChapters.add(chapter.id);
  // Other-format book (the reader cannot open it), a book whose file went missing, and a very long title.
  const extra = (title: string, author: string, format: string | null, url: string) => {
    const b = addNovel(
      { title, author, kind: 'book', status: 0, genres: [], chapters: 1, source: BOOKS_SOURCE, blurb: '' },
      true,
      now,
    );
    b.novel.url = url;
    b.novel.sourceName = 'Books';
    b.novel.webUrl = null;
    b.novel.fileFormat = format;
    return b;
  };
  extra('Almanac of Tides', 'Rin Okabe', 'mobi', 'sha256:' + '0'.repeat(63) + '2');
  extra('The Lost Edition', 'Ola Berg', 'epub', 'sha256:' + '0'.repeat(63) + '3').novel.fileMissing = true;
  extra(
    'A Very Long Title for a Book About Lighthouses, Harbour Bells, Salt Pans and the Quiet Hours Between Tides',
    'Edda Marsh and a Long Line of Contributing Translators and Editors',
    'epub',
    'sha256:' + '0'.repeat(63) + '4',
  );
  // An EPUB with a nested table of contents and some reading done (the title page's Contents).
  const way = extra('Wayfarers', 'Kai Fixture', 'epub', 'sha256:' + '0'.repeat(63) + '6');
  const wayNovel = way.novel;
  wayNovel.description =
    'Four travellers share one road and a single map, and each of them has already decided where it ends. A slow, warm novel of ferries, ledgers and the people who keep the lamps lit between towns.';
  wayNovel.genres = ['Literary', 'Adventure'];
  wayNovel.status = 2;
  way.chapters = makeChapters(wayNovel.id, 14, now);
  for (const c of way.chapters.slice(0, 4)) c.read = true;
  const wayCur = way.chapters[4] as MChapter;
  wayCur.progress = 0.38;
  wayCur.locator = JSON.stringify({ chapter: String(wayCur.id), block: 3, offset: 12, progression: 0.38 });
  wayCur.lastRead = now - 3_600_000;
  for (const c of way.chapters.slice(0, 4)) c.lastRead = now - 86_400_000;
}

function paragraphsFor(chapter: MChapter, kind: NovelKind = 'web'): string {
  const start = chapter.order % PARAGRAPHS.length;
  const paras = Array.from({ length: 22 }, (_, i) => PARAGRAPHS[(start + i) % PARAGRAPHS.length] as string);
  if (kind !== 'book') return paras.map((p) => `<p>${p}</p>`).join('\n');
  // A book's chapter: a scene break and a footnote, like an EPUB's, so the reader's book typography has something to draw.
  return paras
    .map((p, i) =>
      i === 1
        ? `<p>${p}<a href="#fn1" epub:type="noteref">1</a></p>`
        : i === 8
          ? `<p>* * *</p>\n<p>${p}</p>`
          : `<p>${p}</p>`,
    )
    .concat(
      '<aside epub:type="footnote" id="fn1"><p>1. The pans were raked at low water, and the ledger kept the count of every rake.</p></aside>',
    )
    .join('\n');
}

function find(id: number): MNovel {
  seedStore();
  return store.novels.get(id) ?? notFound('This novel');
}

function findChapter(chapterId: number): { n: MNovel; c: MChapter } {
  seedStore();
  for (const n of store.novels.values()) {
    const c = n.chapters.find((x) => x.id === chapterId);
    if (c) return { n, c };
  }
  return notFound('This chapter');
}

const clone = <T>(v: T): T => structuredClone(v);

// ── OPDS servers and Project Gutenberg (invented catalogs; nothing here is a real server or book) ───────────

const servers: NovelOpdsServer[] = [
  {
    sourceId: OPDS_OK,
    name: 'Example Library',
    url: 'https://books.example/opds',
    host: 'books.example',
    user: 'reader',
    hasPassword: true,
  },
  {
    sourceId: OPDS_AUTH,
    name: 'Home Kavita',
    url: 'https://kavita.example/api/opds/0000-demo',
    host: 'kavita.example',
    user: '',
    hasPassword: false,
  },
  {
    sourceId: OPDS_OFFLINE,
    name: 'Komga on the NAS',
    url: 'http://192.168.1.20:25600/opds/v1.2/catalog',
    host: '192.168.1.20',
    user: 'reader',
    hasPassword: true,
  },
];

const CATALOG: { title: string; author: string; language: string; formats: string[]; blurb: string }[] = [
  {
    title: 'The Lantern Keeper',
    author: 'Mira Tanaka',
    language: 'en',
    formats: ['EPUB', 'PDF'],
    blurb: 'A lighthouse keeper finds a door in the fog.',
  },
  {
    title: 'Tide & Tallow',
    author: 'Ruth Alder',
    language: 'fr',
    formats: ['EPUB'],
    blurb: 'Eleven short stories from the harbour town, with an afterword.',
  },
  {
    title: 'Field Notes on Salt',
    author: 'Rae Fixture',
    language: 'en',
    formats: ['PDF'],
    blurb: 'Notes from a salt pan: the rakes, the rain, the ledger.',
  },
  {
    title: 'A Map of Quiet Rooms',
    author: 'Ines Varga',
    language: 'en',
    formats: ['EPUB'],
    blurb: 'Twelve rooms, one house, no doors that stay put.',
  },
  {
    title: 'The Cartographer’s Apprentice',
    author: 'Ola Berg',
    language: 'sv',
    formats: ['EPUB', 'PDF'],
    blurb: 'A map-maker’s student inherits a blank atlas.',
  },
  {
    title: 'Winter Almanac',
    author: 'Sam Idowu',
    language: 'en',
    formats: ['PDF'],
    blurb: 'Tides, frosts and feast days for a village that keeps its own calendar.',
  },
  {
    title: 'Harbour Lights (collected)',
    author: 'Kai Fixture',
    language: 'en',
    formats: ['EPUB'],
    blurb: 'Three ferries, one pier, and the people who wait for them.',
  },
  {
    title: 'Paper Birds',
    author: 'Sana Ito',
    language: 'ja',
    formats: ['EPUB'],
    blurb: 'Folded notes, a cold school, and a classmate who answers every one.',
  },
];

function publication(source: string, i: number, base = 0): NovelPublication {
  const b = CATALOG[i % CATALOG.length] as (typeof CATALOG)[number];
  const id = `urn:uuid:7d3a0000-0000-4000-8000-${String(100 + base + i).padStart(12, '0')}`;
  const owned = [...store.novels.values()].find(
    (n) => n.novel.sourceId === source && (origins.get(n.novel.id) ?? n.novel.url) === id,
  );
  return {
    id,
    title: b.title,
    authors: [b.author],
    summary: b.blurb,
    language: b.language,
    coverUrl: coverUrl(`opds-${source}-${i}`, b.title),
    formats: b.formats,
    canDownload: true,
    inLibrary: !!owned?.novel.favorite,
    novelId: owned?.novel.id ?? null,
  };
}

const navLink = (title: string, href: string, summary: string | null = null): NovelNavLink => ({
  title,
  href,
  summary,
});

function opdsPage(source: string, url: string | null): NovelOpdsFeed {
  const base = servers.find((s) => s.sourceId === source)?.url ?? '';
  const empty: Pick<NovelOpdsFeed, 'next' | 'previous' | 'groups' | 'canSearch'> = {
    next: null,
    previous: null,
    groups: [],
    canSearch: true,
  };
  if (!url || url === base) {
    return {
      url: base,
      title: 'Example Library',
      navigation: [
        navLink('New books', `${base}/new?page=1`, 'The latest additions to the library.'),
        navLink('Popular', `${base}/popular`, 'Most downloaded this month.'),
        navLink('Authors', `${base}/authors/`, 'Browse by author.'),
        navLink('Series', `${base}/series/`, 'Books that belong together.'),
      ],
      publications: [],
      ...empty,
    };
  }
  if (url.includes('/authors') || url.includes('/series')) {
    const authors = url.includes('/authors');
    const names = authors
      ? ['Rae Fixture', 'Mira Tanaka', 'Ines Varga', 'Ruth Alder']
      : ['Harbour Lights', 'The Lantern Years', 'Salt Atlas'];
    return {
      url,
      title: authors ? 'Authors' : 'Series',
      navigation: names.map((n) =>
        navLink(n, `${base}/${authors ? 'author' : 'series'}/${encodeURIComponent(n)}`),
      ),
      publications: [],
      ...empty,
    };
  }
  const page = Number(/page=(\d+)/.exec(url)?.[1] ?? 1);
  const per = 4;
  const items = Array.from({ length: per }, (_, i) => publication(source, (page - 1) * per + i, 0));
  return {
    url,
    title: url.includes('popular') ? 'Popular' : 'New books',
    navigation: [],
    publications: items,
    next: page < 3 ? `${base}/new?page=${page + 1}` : null,
    previous: page > 1 ? `${base}/new?page=${page - 1}` : null,
    groups: [],
    canSearch: true,
  };
}

async function opdsGuard(source: string) {
  await latency(120, 220);
  if (source === OPDS_AUTH) {
    throw {
      kind: 'Source',
      message: `${OPDS_AUTH_PREFIX}: kavita.example asked for a username and password, or did not accept the ones saved.`,
    } satisfies ApiError;
  }
  if (source === OPDS_OFFLINE) {
    throw {
      kind: 'Network',
      message: 'Could not reach 192.168.1.20: the connection timed out.',
    } satisfies ApiError;
  }
}

/** A catalog book's row url is its origin; the DTO shows `sha256:<hex>` like the core (`service::page_url`). */
const origins = new Map<number, string>();

function addCatalogBook(source: string, entryId: string): Novel {
  seedStore();
  const hit = [...store.novels.values()].find(
    (n) => n.novel.sourceId === source && (origins.get(n.novel.id) ?? n.novel.url) === entryId,
  );
  if (hit) {
    hit.novel.favorite = true;
    return clone(hit.novel);
  }
  const index = Number(entryId.slice(-3)) - 100 || 0;
  const b = CATALOG[((index % CATALOG.length) + CATALOG.length) % CATALOG.length] as (typeof CATALOG)[number];
  const n = addNovel(
    {
      title: b.title,
      author: b.author,
      kind: 'book',
      status: 0,
      genres: [],
      chapters: b.formats.includes('EPUB') ? 9 : 1,
      source,
      blurb: b.blurb,
    },
    true,
    Date.now(),
  );
  origins.set(n.novel.id, entryId);
  n.novel.url = `sha256:${n.novel.id.toString(16).padStart(64, '0')}`;
  n.novel.sourceName = source === GUTENBERG ? 'Project Gutenberg' : 'Example Library';
  n.novel.webUrl = null;
  if (!b.formats.includes('EPUB')) pdfChapters.add((n.chapters[0] as MChapter).id);
  changed();
  return clone(n.novel);
}

// ── Book search and Find a copy (invented books; the ids look like the catalogues' but belong to nothing) ───────

const book = (
  title: string,
  authors: string[],
  year: number,
  blurb: string,
  extra: Partial<NovelBook> = {},
): NovelBook => ({
  title,
  authors,
  year,
  coverUrl: coverUrl(`book-${title}`, title),
  description: blurb,
  isbn: null,
  openlibrary: null,
  google: null,
  anilist: null,
  lightNovel: false,
  ...extra,
});

const BOOKS: NovelBook[] = [
  book('The Lantern Keeper', ['Mira Tanaka'], 2018, 'A lighthouse keeper finds a door in the fog.', {
    isbn: '9780000000011',
    openlibrary: 'OL1001W',
  }),
  book('The Salt Road', ['Rae Fixture'], 1911, 'A trader walks the salt road from the pans to the sea.', {
    openlibrary: 'OL1002W',
  }),
  book('Tide & Tallow', ['Ruth Alder'], 2009, 'Eleven short stories from the harbour town.', {
    isbn: '9780000000035',
    openlibrary: 'OL1003W',
    google: 'mockg3',
  }),
  book(
    'A Winter of Paper Birds',
    ['Sana Ito'],
    2021,
    'Folded notes, a cold school, and a classmate who answers every one.',
    {
      anilist: '90210',
      lightNovel: true,
    },
  ),
  book('Lanterns of the Ninth Moon', ['Haru Example'], 2023, 'A courier carries lamps between moons.', {
    anilist: '90211',
    lightNovel: true,
  }),
  book(
    'The Clockmaker’s Apprentice',
    ['Edda Marsh'],
    2022,
    'A girl learns to repair the town’s seven clocks.',
    {
      anilist: '90212',
      lightNovel: true,
    },
  ),
  book('Orchard Tides', ['Tomas Wren'], 2020, 'Cider, floods and a family that stays.', {
    isbn: '9780000000042',
    openlibrary: 'OL1004W',
  }),
  book('An Atlas of Small Rooms', ['Ines Varga'], 2016, 'Twelve rooms, one house.', {
    openlibrary: 'OL1005W',
  }),
  book('The Almanac of Fog', ['Sam Idowu'], 2019, 'Tides, frosts and feast days.', {
    openlibrary: 'OL1006W',
  }),
];

const sameTitle = (a: string, b: string) => {
  const n = (t: string) =>
    t
      .toLowerCase()
      .replace(/[^\p{L}\p{N}]+/gu, ' ')
      .trim();
  return n(a) === n(b) || n(a).includes(n(b)) || n(b).includes(n(a));
};

const GUTENBERG_BOOKS = [
  ['The Lamp at Dusk', 'Mira Tanaka'],
  ['Letters to a Harbour', 'Ruth Alder'],
  ['The Salt Road', 'Rae Fixture'],
  ['A Garden of Small Clocks', 'Edda Marsh'],
  ['Ninth Floor Stories', 'Rin Okabe'],
  ['The Paper Moon', 'Sana Ito'],
  ['Orchard Tides', 'Tomas Wren'],
  ['An Almanac of Fog', 'Sam Idowu'],
] as const;

function gutenbergBook(i: number, detailed = false): NovelPublication {
  const [title, author] = GUTENBERG_BOOKS[i % GUTENBERG_BOOKS.length] as readonly [string, string];
  const number = String(1001 + i);
  const owned = [...store.novels.values()].find(
    (n) => n.novel.sourceId === GUTENBERG && (origins.get(n.novel.id) ?? n.novel.url) === number,
  );
  return {
    id: number,
    title,
    authors: [author],
    summary: detailed
      ? `“${title}” is a short invented tale for the demo. (This is an automatically generated summary.)`
      : null,
    language: detailed ? 'en' : null,
    coverUrl: coverUrl(`gutenberg-${number}`, title),
    formats: detailed ? ['EPUB'] : [],
    canDownload: true,
    inLibrary: !!owned?.novel.favorite,
    novelId: owned?.novel.id ?? null,
  };
}

function card(n: MNovel): NovelCard {
  return {
    novelId: n.novel.id,
    sourceId: n.novel.sourceId,
    url: n.novel.url,
    title: n.novel.title,
    coverUrl: n.novel.coverUrl,
    inLibrary: n.novel.favorite,
  };
}

function libraryEntry(n: MNovel): NovelLibraryEntry {
  const read = n.chapters.filter((c) => c.read).length;
  const partial = n.chapters.filter((c) => !c.read).reduce((s, c) => s + c.progress, 0);
  const lastRead = Math.max(0, ...n.chapters.map((c) => c.lastRead));
  const added = n.novel.dateAdded;
  return {
    id: n.novel.id,
    sourceId: n.novel.sourceId,
    sourceName: n.novel.sourceName,
    kind: n.novel.kind,
    title: n.novel.title,
    author: n.novel.author,
    coverUrl: n.novel.coverUrl,
    status: n.novel.status,
    categoryIds: [...n.novel.categoryIds],
    total: n.chapters.length,
    unread: n.chapters.length - read,
    readCount: read,
    newChapters: n.chapters.filter(
      (c) => !c.read && c.dateFetch > 0 && c.dateFetch > Math.max(added, lastRead),
    ).length,
    progress: n.chapters.length ? Math.min(1, (read + partial) / n.chapters.length) : 0,
    dateAdded: added,
    pinnedAt: pins.get(n.novel.id) ?? 0,
    lastRead,
    latestFetch: Math.max(0, ...n.chapters.map((c) => c.dateFetch)),
    fileMissing: n.novel.fileMissing,
    url: n.novel.url,
    fileFormat: n.novel.fileFormat,
  };
}

const SETTINGS: NovelSetting[] = [
  {
    key: 'baseUrl',
    label: 'Site address',
    type: 'Text',
    options: [],
    value: 'https://lantern.novels.example',
    default: 'https://lantern.novels.example',
  },
  { key: 'showDrafts', label: 'Show drafts', type: 'Switch', options: [], value: false, default: false },
  {
    key: 'quality',
    label: 'Cover quality',
    type: 'Select',
    options: [
      { label: 'Low', value: 'low' },
      { label: 'Medium', value: 'medium' },
      { label: 'High', value: 'high' },
    ],
    value: 'medium',
    default: 'medium',
  },
  {
    key: 'languages',
    label: 'Languages',
    type: 'CheckboxGroup',
    options: [
      { label: 'English', value: 'en' },
      { label: 'Japanese', value: 'ja' },
      { label: 'Korean', value: 'ko' },
    ],
    value: ['en'],
    default: ['en'],
  },
];
const savedSettings = new Map<string, Record<string, unknown>>();
const browserHostsOn = new Set<string>();

const FILTERS: Record<string, NovelFilterDef> = {
  genre: {
    type: 'Picker',
    label: 'Genre',
    value: 'all',
    options: [
      { label: 'All', value: 'all' },
      { label: 'Fantasy', value: 'fantasy' },
      { label: 'Mystery', value: 'mystery' },
      { label: 'Romance', value: 'romance' },
    ],
  },
  completedOnly: { type: 'Switch', label: 'Completed only', value: false },
  author: { type: 'Text', label: 'Author', value: '', autocomplete: true },
};

function sourceOf(def: PluginDef): NovelSource {
  return {
    sourceId: def.sourceId,
    pluginId: def.pluginId,
    name: def.name,
    site: def.site,
    lang: def.lang,
    version: store.installed.get(def.sourceId) ?? def.version,
    iconUrl: null,
    hasPages: false,
    hasFilters: true,
    hasSettings: def.sourceId === '1101',
  };
}

function requireSource(sourceId: string): PluginDef {
  const def = PLUGINS.find((p) => p.sourceId === sourceId);
  if (!def || !store.installed.has(sourceId)) return notFound('This source');
  return def;
}

const cancelled = new Set<string>();
/** A sample plugin as the repository lists it. */
const pluginOf = (p: (typeof PLUGINS)[number]): NovelPlugin => {
  const installedVersion = store.installed.get(p.sourceId) ?? null;
  return {
    sourceId: p.sourceId,
    pluginId: p.pluginId,
    name: p.name,
    site: p.site,
    lang: p.lang,
    version: p.version,
    iconUrl: null,
    repository: REPO_URL,
    installed: installedVersion !== null,
    installedVersion,
    hasUpdate: installedVersion !== null && installedVersion !== p.version,
  };
};

const mockChecked = new Set<string>();
const progressListeners = new Set<(p: import('./api').NovelBookFileProgress) => void>();

// ── Details from catalogs (mock) ──────────────────────────────────────────────────────────────
// Which scenario a novel shows is picked by its title: The Lantern Keeper (AniList, auto), A Winter of Paper Birds
// (AniList, chosen by hand, few fields), Field Notes on Salt (Google Books), Orchard of Silver Tides (no match),
// Harbour Lights (unlinked), Letters from the Ninth Floor (offline on the first open, then fine), the rest (no match).
const catalogDetails = (
  over: Partial<NovelDetails> & Pick<NovelDetails, 'catalog' | 'id' | 'title'>,
): NovelDetails => ({
  catalogName:
    { openlibrary: 'Open Library', googlebooks: 'Google Books', anilist: 'AniList' }[over.catalog] ??
    over.catalog,
  authors: [],
  year: null,
  coverUrl: null,
  description: null,
  genres: [],
  rating: null,
  ratingCount: null,
  pages: null,
  publisher: null,
  series: null,
  isbn: null,
  linkUrl: null,
  ...over,
});

const DETAILS: Record<string, NovelDetails> = {
  'anilist:301': catalogDetails({
    catalog: 'anilist',
    id: '301',
    title: 'The Lantern Keeper',
    authors: ['Rin Example'],
    year: 2015,
    coverUrl: coverUrl('details-301', 'The Lantern Keeper', 400, 600),
    description:
      'Every dusk the keeper climbs the long stair to wake the harbour lamp, and every dawn she writes down what the sea brought in. When a letter arrives addressed to a name nobody remembers, the quiet routine of the island begins to unravel.\n\nA slow, warm story of salt, small kindnesses and the people who keep the lights on, told over six volumes.',
    genres: ['Fantasy', 'Slice of Life', 'Drama', 'Adventure'],
    rating: 4.1,
    linkUrl: 'https://anilist.co/manga/301',
  }),
  'anilist:302': catalogDetails({
    catalog: 'anilist',
    id: '302',
    title: 'A Winter of Paper Birds',
    year: 2018,
    description: 'Short blurb.',
    linkUrl: 'https://anilist.co/manga/302',
  }),
  'googlebooks:gb9': catalogDetails({
    catalog: 'googlebooks',
    id: 'gb9',
    title: 'Field Notes on Salt',
    authors: ['Ola Berg'],
    year: 2014,
    coverUrl: coverUrl('details-gb9', 'Field Notes on Salt', 400, 600),
    description:
      'A naturalist walks the salt pans of the north coast through one long summer and writes down what the evaporating light does to everything it touches.',
    genres: ['Nature', 'Essays'],
    rating: 4.5,
    ratingCount: 1203,
    pages: 352,
    publisher: 'Example House',
    series: { name: 'Wayfarers', position: 2 },
    isbn: '9780123456786',
    linkUrl: 'https://books.google.com/books?id=gb9',
  }),
};

const coverModes = new Set<string>();
const detailLinks = new Map<number, string | null>();
let letterTries = 0;

function detailsKeyFor(title: string): string | null {
  if (title === 'The Lantern Keeper') return 'anilist:301';
  if (title === 'Field Notes on Salt') return 'googlebooks:gb9';
  return null;
}

const viewOf = (
  status: NovelDetailsView['status'],
  d: NovelDetails | null = null,
  manual = false,
): NovelDetailsView => ({
  status,
  manual,
  details: d,
  stale: false,
  message: null,
});

async function detailsFor(novelId: number, retry: boolean): Promise<NovelDetailsView> {
  const n = find(novelId);
  const title = n.novel.title;
  if (detailLinks.has(novelId)) {
    const key = detailLinks.get(novelId);
    return key ? viewOf('linked', DETAILS[key] ?? null, true) : viewOf('unlinked');
  }
  await latency(title === 'The Lantern Keeper' ? 2600 : 500, 300);
  if (title === 'Letters from the Ninth Floor' && letterTries++ === 0) {
    return { ...viewOf('error'), message: 'Could not reach the catalog. Check your connection.' };
  }
  if (title === 'A Winter of Paper Birds') return viewOf('linked', DETAILS['anilist:302'] ?? null, true);
  if (title === 'Harbour Lights') return viewOf('unlinked');
  const key = detailsKeyFor(title);
  if (key) return viewOf('linked', DETAILS[key] ?? null, false);
  void retry;
  return viewOf('none');
}

export const mockNovelsApi: NovelsApi = {
  async repos() {
    await latency();
    return clone(store.repos);
  },
  async addRepo(url) {
    await latency(200);
    if (!/^https?:\/\//.test(url)) {
      return fail({ kind: 'Source', message: 'A repository is a web address (https://…/plugins.json).' });
    }
    const repo = { url, name: url === REPO_URL ? 'Example repository' : new URL(url).host };
    store.repos = [...store.repos.filter((r) => r.url !== url), repo];
    changed();
    return clone(repo);
  },
  async previewRepo(url) {
    await latency(200);
    if (!/^https?:\/\//.test(url)) {
      return fail({ kind: 'Source', message: 'A repository is a web address (https://…/plugins.json).' });
    }
    const name = url === REPO_URL ? 'Example repository' : new URL(url).host;
    return { url, name, plugins: url === REPO_URL ? PLUGINS.map(pluginOf) : [] };
  },
  async removeRepo(url) {
    await latency();
    store.repos = store.repos.filter((r) => r.url !== url);
    changed();
  },
  async refreshRepo(url) {
    await latency(300);
    return clone(store.repos.find((r) => r.url === url) ?? (notFound('This repository') as never));
  },
  async catalog() {
    await latency(250);
    const plugins: NovelPlugin[] = store.repos.some((r) => r.url === REPO_URL) ? PLUGINS.map(pluginOf) : [];
    const out: NovelCatalog = { plugins, failures: [] };
    return out;
  },
  async installPlugin(_repository, pluginId) {
    await latency(500, 300);
    const def = PLUGINS.find((p) => p.pluginId === pluginId) ?? (notFound('That plugin') as never);
    store.installed.set(def.sourceId, def.version);
    changed();
    return sourceOf(def);
  },
  async uninstallPlugin(sourceId) {
    await latency();
    store.installed.delete(sourceId);
    changed();
  },
  async sources() {
    await latency();
    return {
      installed: PLUGINS.filter((p) => store.installed.has(p.sourceId)).map(sourceOf),
      broken: [],
    };
  },
  async sourceFilters(sourceId) {
    await latency();
    requireSource(sourceId);
    return clone(FILTERS);
  },
  async sourceSettings(sourceId) {
    await latency();
    requireSource(sourceId);
    const saved = savedSettings.get(sourceId) ?? {};
    return clone(SETTINGS).map((d) => (d.key in saved ? { ...d, value: saved[d.key] } : d));
  },
  async setSourceSetting(sourceId, key, value) {
    await latency();
    requireSource(sourceId);
    savedSettings.set(sourceId, { ...savedSettings.get(sourceId), [key]: value });
  },
  async browserHosts(sourceId) {
    await latency();
    requireSource(sourceId);
    return [{ host: 'novels.example', enabled: browserHostsOn.has(sourceId) }];
  },
  async setBrowserHost(sourceId, _host, enabled) {
    await latency();
    requireSource(sourceId);
    if (enabled) browserHostsOn.add(sourceId);
    else browserHostsOn.delete(sourceId);
  },
  async passCheck() {
    await latency();
    return false;
  },
  async resetSourceSettings(sourceId) {
    await latency();
    requireSource(sourceId);
    savedSettings.delete(sourceId);
  },

  async browse(sourceId, page, latest) {
    await latency(200, 250);
    requireSource(sourceId);
    seedStore();
    if (page > 2) return [];
    const mine = [...store.novels.values()].filter((n) => n.novel.sourceId === sourceId);
    return (latest ? [...mine].reverse() : mine).map(card);
  },
  async search(sourceId, query, page) {
    await latency(200, 250);
    requireSource(sourceId);
    seedStore();
    if (page > 1) return [];
    const q = query.trim().toLowerCase();
    // Seeded states for global search: searching "lantern" gives one source a check and one a failure.
    if (q === 'lantern' && sourceId === '1105')
      fail({
        kind: 'Challenge',
        message: { host: 'pine.novels.example', url: 'https://pine.novels.example/' },
      });
    if (q === 'lantern' && sourceId === '1106')
      fail({ kind: 'Source', message: 'salt.novels.example did not answer in time.' });
    return [...store.novels.values()]
      .filter((n) => n.novel.sourceId === sourceId && n.novel.title.toLowerCase().includes(q))
      .map(card);
  },
  async filterSuggestions(sourceId, key, query) {
    await latency(80, 120);
    requireSource(sourceId);
    seedStore();
    if (key !== 'author') return [];
    const q = query.trim().toLowerCase();
    return [...new Set([...store.novels.values()].map((n) => n.novel.author ?? ''))]
      .filter((a) => a && a.toLowerCase().includes(q))
      .map((a) => ({ label: a, value: a }));
  },

  async get(id) {
    await latency(40, 80);
    return clone(find(id).novel);
  },
  async refresh(id) {
    await latency(400, 300);
    const n = find(id);
    n.novel.initialized = true;
    n.novel.lastUpdate = Date.now();
    changed();
    return { novel: clone(n.novel), added: 0 };
  },
  async chapters(id) {
    await latency(40, 100);
    return clone(find(id).chapters);
  },

  async contents(novelId) {
    await latency(60, 120);
    const n = find(novelId);
    if (
      n.novel.fileMissing ||
      !n.novel.url.startsWith('sha256:') ||
      n.chapters.some((c) => pdfChapters.has(c.id))
    )
      return [];
    if (n.novel.fileFormat !== 'epub') return [];
    const state = (c: MChapter): NovelContentsNode['readState'] =>
      c.read ? 'read' : c.progress > 0 ? 'current' : 'unread';
    const entry = (c: MChapter, level: number, title = c.name, children: NovelContentsNode[] = []) => ({
      title,
      chapterId: c.id,
      href: c.url,
      level,
      words: 1800 + ((c.id * 977) % 2600),
      readState: state(c),
      progress: c.progress,
      children,
    });
    // A book with enough sections has parts; the rest list their sections plainly.
    if (n.chapters.length < 10) return clone(n.chapters.map((c) => entry(c, 1)));
    const part = (title: string, list: MChapter[]): NovelContentsNode => ({
      title,
      chapterId: null,
      href: '',
      level: 1,
      words: 0,
      readState: list.every((c) => c.read) ? 'read' : list.some((c) => c.progress > 0) ? 'current' : 'unread',
      progress: 0,
      children: list.map((c, i) =>
        entry(
          c,
          2,
          c.name.replace(/^Chapter \d+: /, ''),
          i === 1
            ? [
                { ...entry(c, 3, 'The salt road'), words: 0 },
                { ...entry(c, 3, 'The ferry'), words: 0 },
              ]
            : [],
        ),
      ),
    });
    const ch = n.chapters;
    return clone([
      part('Part one: Departures', ch.slice(0, 5)),
      part('Part two: The Road', ch.slice(5, 10)),
      part('Part three: Arrivals', ch.slice(10, 13)),
      entry(ch[13] as MChapter, 1, 'Epilogue'),
    ]);
  },

  async chapterOpen(chapterId) {
    await latency(150, 200);
    const { n, c } = findChapter(chapterId);
    const at = n.chapters.findIndex((x) => x.id === chapterId);
    const out: NovelChapterOpen = {
      chapter: clone(c),
      novelId: n.novel.id,
      novelTitle: n.novel.title,
      kind: n.novel.kind,
      html: paragraphsFor(c, n.novel.kind),
      baseUrl: null,
      css: '',
      chapterKey: String(c.id),
      locator: c.locator,
      fromDownload: c.downloaded,
      previousId: n.chapters[at - 1]?.id ?? null,
      nextId: n.chapters[at + 1]?.id ?? null,
      index: at + 1,
      total: n.chapters.length,
      readerUrl: '',
      format: pdfChapters.has(chapterId) ? 'pdf' : 'epub',
      pdfUrl: pdfChapters.has(chapterId) ? samplePdfUrl() : null,
    };
    return out;
  },
  async savePosition(chapterId, locator, progress, markRead) {
    const { c } = findChapter(chapterId);
    const wasRead = c.read;
    c.locator = locator;
    c.progress = Math.min(1, Math.max(0, progress));
    c.read = c.read || markRead;
    c.lastRead = Date.now();
    store.history.set(c.id, c.lastRead);
    if (c.read !== wasRead) changed();
    return c.read;
  },
  async setChaptersRead(chapterIds, read) {
    await latency(40, 80);
    for (const id of chapterIds) {
      const { c } = findChapter(id);
      c.read = read;
      if (!read) {
        c.locator = null;
        c.progress = 0;
      }
    }
    changed();
  },
  async setChaptersBookmark(chapterIds, bookmark) {
    await latency(40, 80);
    for (const id of chapterIds) findChapter(id).c.bookmark = bookmark;
    changed();
  },
  async markPreviousRead(chapterId) {
    await latency(40, 80);
    const { n, c } = findChapter(chapterId);
    for (const x of n.chapters) if (x.order < c.order) x.read = true;
    changed();
  },

  async library(kinds) {
    await latency(60, 120);
    seedStore();
    return [...store.novels.values()]
      .filter((n) => n.novel.favorite && (!kinds || !kinds.length || kinds.includes(n.novel.kind)))
      .map(libraryEntry)
      .sort((a, b) => a.title.localeCompare(b.title, undefined, { sensitivity: 'base' }));
  },
  async setFavorite(id, favorite, categoryIds) {
    await latency(40, 80);
    const n = find(id);
    n.novel.favorite = favorite;
    if (!favorite) pins.delete(id);
    if (favorite) n.novel.dateAdded = Date.now();
    n.novel.categoryIds = favorite ? [...new Set(categoryIds)] : [];
    changed();
  },
  async setPinned(ids, pinned) {
    await latency(40, 80);
    const at = Date.now();
    for (const id of ids) {
      if (pinned && find(id).novel.favorite) pins.set(id, at);
      else pins.delete(id);
    }
    changed();
  },
  async setKind(id, kind) {
    await latency(40, 80);
    find(id).novel.kind = kind;
    changed();
  },
  async removeFromLibrary(ids) {
    await latency(40, 80);
    for (const id of ids) {
      const n = find(id);
      n.novel.favorite = false;
      n.novel.categoryIds = [];
    }
    changed();
  },
  async categories() {
    await latency(40, 80);
    return clone([...store.categories].sort((a, b) => a.sort - b.sort));
  },
  async createCategory(name) {
    await latency(40, 80);
    const c = { id: store.nextCategoryId++, name: name.trim(), sort: store.categories.length };
    store.categories.push(c);
    changed();
    return clone(c);
  },
  async renameCategory(id, name) {
    await latency(40, 80);
    const c = store.categories.find((x) => x.id === id);
    if (c) c.name = name.trim();
    changed();
  },
  async deleteCategory(id) {
    await latency(40, 80);
    store.categories = store.categories.filter((c) => c.id !== id);
    for (const n of store.novels.values()) n.novel.categoryIds = n.novel.categoryIds.filter((c) => c !== id);
    changed();
  },
  async reorderCategories(ids) {
    await latency(40, 80);
    ids.forEach((id, i) => {
      const c = store.categories.find((x) => x.id === id);
      if (c) c.sort = i;
    });
    changed();
  },
  async setCategories(novelIds, categoryIds) {
    await latency(40, 80);
    for (const id of novelIds) find(id).novel.categoryIds = [...new Set(categoryIds)];
    changed();
  },

  async history(limit) {
    await latency(60, 100);
    seedStore();
    const latestPerNovel = new Map<number, { c: MChapter; n: MNovel; at: number }>();
    for (const [chapterId, at] of store.history) {
      const { n, c } = findChapter(chapterId);
      const seen = latestPerNovel.get(n.novel.id);
      if (!seen || seen.at < at) latestPerNovel.set(n.novel.id, { c, n, at });
    }
    const items: NovelHistoryItem[] = [...latestPerNovel.values()]
      .sort((a, b) => b.at - a.at)
      .slice(0, limit)
      .map(({ c, n, at }) => ({
        novelId: n.novel.id,
        chapterId: c.id,
        kind: n.novel.kind,
        title: n.novel.title,
        coverUrl: n.novel.coverUrl,
        chapterName: c.name,
        chapterNumber: c.number,
        chapterRead: c.read,
        chapterProgress: c.progress,
        lastRead: at,
        readDurationMs: 25 * 60_000,
        url: n.novel.url,
        fileFormat: n.novel.fileFormat,
      }));
    return items;
  },
  async removeHistory(novelId) {
    await latency(40, 80);
    for (const c of find(novelId).chapters) store.history.delete(c.id);
    changed();
  },
  async clearHistory() {
    await latency(40, 80);
    store.history.clear();
    changed();
  },
  async updates(days, limit) {
    await latency(60, 100);
    seedStore();
    const since = Date.now() - days * DAY;
    const items: NovelUpdateItem[] = [];
    for (const n of store.novels.values()) {
      if (!n.novel.favorite) continue;
      for (const c of n.chapters) {
        if (c.dateFetch > 0 && c.dateFetch >= since && c.dateFetch > n.novel.dateAdded) {
          items.push({
            novelId: n.novel.id,
            chapterId: c.id,
            kind: n.novel.kind,
            title: n.novel.title,
            coverUrl: n.novel.coverUrl,
            chapterName: c.name,
            chapterNumber: c.number,
            dateFetch: c.dateFetch,
            dateUpload: c.dateUpload,
            read: c.read,
            bookmark: c.bookmark,
            downloaded: c.downloaded,
          });
        }
      }
    }
    return items.sort((a, b) => b.dateFetch - a.dateFetch).slice(0, limit);
  },

  async importBooks(paths) {
    await latency(300, 300);
    seedStore();
    const imported: Novel[] = [];
    const errors: string[] = [];
    for (const path of paths) {
      const name = path.split(/[\\/]/).pop() ?? path;
      if (!/\.(epub|pdf)$/i.test(name)) {
        errors.push(`${name}: Not an EPUB: the file is not a zip archive`);
        continue;
      }
      const title = name.replace(/\.(epub|pdf)$/i, '').replace(/[-_]+/g, ' ');
      const n = addNovel(
        {
          title,
          author: 'Unknown author',
          kind: 'book',
          status: 0,
          genres: [],
          chapters: 6,
          source: BOOKS_SOURCE,
          blurb: '',
        },
        true,
        Date.now(),
      );
      n.novel.sourceName = 'Books';
      n.novel.webUrl = null;
      n.novel.url = `sha256:${n.novel.id.toString(16).padStart(64, '0')}`;
      imported.push(clone(n.novel));
    }
    changed();
    return { imported, already: 0, errors };
  },
  async removeBook(id) {
    await latency(60, 100);
    store.novels.delete(id);
    changed();
  },

  async opdsServers() {
    await latency(40, 80);
    return clone(servers);
  },
  async opdsServerSave(sourceId, name, url, user, password) {
    await latency(200, 300);
    const clean = url.trim().replace(/\/+$/, '');
    const host = new URL(clean).host;
    const at = servers.findIndex((s) => s.sourceId === sourceId);
    const old = servers[at];
    const server: NovelOpdsServer = {
      sourceId: old?.sourceId ?? String(5300 + servers.length),
      name: name.trim() || host,
      url: clean,
      host,
      user: user.trim(),
      hasPassword: password === null ? (old?.hasPassword ?? false) : password !== '',
    };
    if (at >= 0) servers[at] = server;
    else servers.push(server);
    changed();
    return { server: clone(server), warning: null };
  },
  async opdsServerRemove(sourceId) {
    await latency(60, 100);
    const at = servers.findIndex((s) => s.sourceId === sourceId);
    if (at >= 0) servers.splice(at, 1);
    changed();
  },
  async opdsFeed(sourceId, url) {
    seedStore();
    await opdsGuard(sourceId);
    return clone(opdsPage(sourceId, url));
  },
  async opdsSearch(sourceId, query) {
    seedStore();
    await opdsGuard(sourceId);
    const q = query.trim().toLowerCase();
    const base = servers.find((s) => s.sourceId === sourceId)?.url ?? '';
    const hits = CATALOG.map((_, i) => publication(sourceId, i)).filter(
      (p) => p.title.toLowerCase().includes(q) || p.authors.some((a) => a.toLowerCase().includes(q)),
    );
    return {
      url: `${base}/search?q=${encodeURIComponent(query)}`,
      title: `Search results for “${query}”`,
      navigation: [],
      publications: hits,
      groups: [],
      next: null,
      previous: null,
      canSearch: true,
    };
  },
  async bookFiles(novelId) {
    await latency(300, 400);
    const n = find(novelId);
    if (n.novel.title.toLowerCase().includes('empty')) return [];
    return [
      {
        url: 'https://files.example.org/books/short-tale.epub',
        format: 'epub',
        name: `${n.novel.title}.epub`,
        size: 48213,
      },
      {
        url: 'https://novels.example/files/short-tale.pdf',
        format: 'pdf',
        name: 'short-tale.pdf',
        size: 3_200_000,
      },
      {
        url: 'https://cdn.example.org/short-tale-illustrated.epub',
        format: 'epub',
        name: 'Illustrated edition',
        size: null,
      },
      {
        url: 'https://files.example.org/books/short-tale.mobi',
        format: 'mobi',
        name: 'Kindle edition',
        size: 612_000,
      },
      { url: 'https://files.example.org/get?id=9', format: null, name: 'Unnamed file', size: null },
    ];
  },
  async bookFileDownload(novelId, url) {
    const n = find(novelId);
    const total = url.endsWith('.pdf') ? 3_200_000 : 48213;
    const say = (p: Partial<import('./api').NovelBookFileProgress>) =>
      progressListeners.forEach((l) => l({ novelId, url, received: 0, total: null, ...p }));
    // The mobi file is resolved by its plugin at download time: it waits for a link (3, 2, 1) and, the first time,
    // meets a browser check that the sheet confirms before the same download runs again.
    if (url.endsWith('.mobi')) {
      say({ phase: 'preparing', message: 'Preparing the download' });
      await latency(200, 250);
      for (let left = 3; left > 0; left--) {
        say({ phase: 'waiting', message: 'Waiting for the download link', remainingSeconds: left });
        for (let t = 0; t < 4; t++) {
          await latency(250, 250);
          if (cancelled.delete(`${novelId}|${url}`)) throw { kind: 'Source', message: 'Download cancelled.' };
        }
        if (left === 2 && !mockChecked.has(url)) {
          mockChecked.add(url);
          throw {
            kind: 'Challenge',
            message: { host: 'files.example.org', url: 'https://files.example.org/books/short-tale.mobi' },
          };
        }
      }
      say({ phase: 'resolving', message: 'Getting the download link' });
      await latency(300, 300);
    }
    for (let i = 1; i <= 10; i++) {
      await latency(120, 160);
      if (cancelled.delete(`${novelId}|${url}`)) throw { kind: 'Source', message: 'Download cancelled.' };
      say({
        phase: 'downloading',
        received: (total * i) / 10,
        total: url.includes('cdn') ? null : total,
      });
    }
    const book = addCatalogBook(n.novel.sourceId, `${n.novel.url}#file:${url}`);
    const stored = find(book.id);
    stored.novel.title = n.novel.title;
    stored.novel.author = n.novel.author;
    stored.novel.sourceName = n.novel.sourceName;
    if (!url.endsWith('.epub') && !url.endsWith('.pdf')) {
      // A format Yorin does not read: a book with its file and no chapters.
      stored.novel.fileFormat = url.endsWith('.mobi') ? 'mobi' : 'txt';
      stored.chapters = [];
    }
    // A files-only entry (no chapters of its own) gives the book its place: library, categories, date added.
    const replaced = n.chapters.length === 0;
    if (replaced) {
      stored.novel.favorite = true;
      if (n.novel.favorite) {
        stored.novel.categoryIds = [...new Set([...stored.novel.categoryIds, ...n.novel.categoryIds])].sort(
          (a, b) => a - b,
        );
        stored.novel.dateAdded = n.novel.dateAdded;
        n.novel.favorite = false;
        n.novel.categoryIds = [];
      }
    }
    changed();
    return { book: clone(stored.novel), replaced };
  },
  async importFont(path) {
    return (path.split(/[\\/]/).pop() ?? 'Custom font').replace(/\.[^.]*$/, '') || 'Custom font';
  },
  async fontUrl() {
    return null;
  },
  async clearFont() {},
  async openBookExternal() {},
  async revealBook() {},
  async bookFileCancel(novelId, url) {
    cancelled.add(`${novelId}|${url}`);
  },
  async trace() {},
  async onBookFileProgress(listener) {
    progressListeners.add(listener);
    return () => void progressListeners.delete(listener);
  },
  async opdsAdd(sourceId, _feedUrl, entryId) {
    await latency(500, 600);
    return addCatalogBook(sourceId, entryId);
  },

  async gutenbergList(query, cursor) {
    seedStore();
    await latency(250, 300);
    const q = query?.trim().toLowerCase() ?? '';
    const start = cursor ? Number(cursor.split('=')[1] ?? 0) : 0;
    const all = GUTENBERG_BOOKS.map((_, i) => gutenbergBook(i)).filter(
      (b) => !q || b.title.toLowerCase().includes(q) || b.authors.some((a) => a.toLowerCase().includes(q)),
    );
    const items = all.slice(start, start + 6);
    return {
      items,
      next: start + 6 < all.length ? `start_index=${start + 6}` : null,
    } satisfies NovelGutenbergPage;
  },
  async gutenbergDetails(number) {
    seedStore();
    await latency(250, 300);
    return gutenbergBook(Number(number) - 1001, true);
  },
  async gutenbergAdd(number) {
    await latency(900, 600);
    return addCatalogBook(GUTENBERG, number);
  },

  async bookSearch(query): Promise<NovelBookResults> {
    await latency(250, 350);
    const q = query.trim().toLowerCase();
    const books = BOOKS.filter(
      (b) => b.title.toLowerCase().includes(q) || b.authors.some((a) => a.toLowerCase().includes(q)),
    );
    return clone({ books, failed: q === 'offline' ? ['Google Books'] : [] });
  },
  async bookDiscover(row) {
    await latency(300, 400);
    return clone(row === 'anilist' ? BOOKS.filter((b) => b.lightNovel) : BOOKS.filter((b) => !b.lightNovel));
  },
  async copyPlaces(): Promise<NovelCopyPlace[]> {
    await latency(30, 60);
    return [
      { kind: 'gutenberg', sourceId: GUTENBERG, name: 'Project Gutenberg' },
      ...servers.map((s) => ({ kind: 'opds' as const, sourceId: s.sourceId, name: s.name })),
      ...PLUGINS.filter((p) => store.installed.has(p.sourceId)).map((p) => ({
        kind: 'plugin' as const,
        sourceId: p.sourceId,
        name: p.name,
      })),
    ];
  },
  async findCopy(place, wanted): Promise<NovelCopy[]> {
    seedStore();
    if (place.kind === 'gutenberg') {
      await latency(500, 700);
      return GUTENBERG_BOOKS.flatMap((_, i) => {
        const p = gutenbergBook(i);
        return sameTitle(p.title, wanted.title)
          ? [
              {
                kind: 'gutenberg' as const,
                sourceId: place.sourceId,
                sourceName: place.name,
                id: p.id,
                feedUrl: null,
                title: p.title,
                authors: p.authors,
                coverUrl: p.coverUrl,
                formats: ['EPUB'],
                canAdd: true,
                inLibrary: p.inLibrary,
                novelId: p.novelId,
              },
            ]
          : [];
      });
    }
    if (place.kind === 'opds') {
      await opdsGuard(place.sourceId);
      const base = servers.find((s) => s.sourceId === place.sourceId)?.url ?? '';
      return CATALOG.flatMap((_, i) => {
        const p = publication(place.sourceId, i);
        return sameTitle(p.title, wanted.title)
          ? [
              {
                kind: 'opds' as const,
                sourceId: place.sourceId,
                sourceName: place.name,
                id: p.id,
                feedUrl: `${base}/search?q=${encodeURIComponent(wanted.title)}`,
                title: p.title,
                authors: p.authors,
                coverUrl: p.coverUrl,
                formats: p.formats,
                canAdd: p.canDownload,
                inLibrary: p.inLibrary,
                novelId: p.novelId,
              },
            ]
          : [];
      });
    }
    await latency(300, 500);
    requireSource(place.sourceId);
    return [...store.novels.values()]
      .filter((n) => n.novel.sourceId === place.sourceId && sameTitle(n.novel.title, wanted.title))
      .map((n) => ({
        kind: 'plugin' as const,
        sourceId: place.sourceId,
        sourceName: place.name,
        id: n.novel.url,
        feedUrl: null,
        title: n.novel.title,
        authors: [],
        coverUrl: n.novel.coverUrl,
        formats: [],
        canAdd: true,
        inLibrary: n.novel.favorite,
        novelId: n.novel.id,
      }));
  },
  async attachBook(novelId, wanted) {
    await latency(40, 80);
    const n = find(novelId);
    if (wanted.lightNovel && n.novel.kind === 'web') n.novel.kind = 'light';
    changed();
  },

  async details(novelId) {
    seedStore();
    return clone(await detailsFor(novelId, false));
  },
  async detailsRefresh(novelId) {
    seedStore();
    return clone(await detailsFor(novelId, true));
  },
  async detailsSearch(novelId, query): Promise<NovelDetailsResults> {
    seedStore();
    await latency(300, 300);
    const n = find(novelId);
    const book = n.novel.kind === 'book' || n.novel.url.startsWith('sha256:');
    const q = query.trim();
    if (q.toLowerCase() === 'offline')
      throw { kind: 'Network', message: 'No catalog answered. Check your connection.' };
    const names = [q, `${q}: A Novel`, `${q} (Omnibus)`, `The Other ${q}`];
    const results = names.map((title, i) =>
      catalogDetails({
        catalog: book ? (i % 2 ? 'googlebooks' : 'openlibrary') : 'anilist',
        id: book ? (i % 2 ? `gb${i}` : `OL${i}W`) : String(400 + i),
        title,
        authors: i === 3 ? [] : ['Ada Example'],
        year: 2011 + i,
        coverUrl: i === 2 ? null : coverUrl(`details-${q}-${i}`, title, 120, 180),
      }),
    );
    return clone({ results, failed: book && q.length > 9 ? ['Google Books'] : [] });
  },
  async detailsLink(novelId, catalog, id) {
    seedStore();
    await latency(250, 200);
    const key = `${catalog}:${id}`;
    const base =
      DETAILS[key] ??
      catalogDetails({
        catalog,
        id,
        title: find(novelId).novel.title,
        year: 2012,
        rating: 3.9,
        ratingCount: 48,
      });
    detailLinks.set(novelId, key);
    DETAILS[key] = base;
    return clone(viewOf('linked', base, true));
  },
  async coverModes() {
    return [...coverModes];
  },
  async setCoverMode(sourceId, catalogFirst) {
    if (catalogFirst) coverModes.add(sourceId);
    else coverModes.delete(sourceId);
  },
  async catalogCover(novelId) {
    seedStore();
    await latency(500, 500);
    const n = find(novelId);
    if (!coverModes.has(n.novel.sourceId) || novelId % 3 === 0) return null;
    return coverUrl(`catalog-${novelId}`, n.novel.title, 200, 300);
  },
  async detailsUnlink(novelId) {
    seedStore();
    await latency(60, 60);
    detailLinks.set(novelId, null);
    return viewOf('unlinked');
  },

  async onChanged(listener) {
    listeners.add(listener);
    return () => void listeners.delete(listener);
  },
};
