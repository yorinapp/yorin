/** Shapes of the translation commands (`src-tauri/src/translation`), written once without specta's split. */

export type TranslationMode = 'online' | 'device' | 'key';

export type TranslationSettings = {
  mode: string;
  source: string;
  target: string;
  provider: string;
  model: string;
  baseUrl: string;
  deviceModel: string;
  subtitlesSelectWhenReady: boolean;
  subtitlesSaveWithDownloads: boolean;
  booksShow: string;
  booksAhead: number;
  mangaOcr: string;
  mangaMinConfidence: number;
  mangaFont: string;
  mangaTextCase: string;
  mangaAhead: number;
  mangaShowOriginal: boolean;
};

export type LanguageInfo = { code: string; name: string; rtl: boolean; deepl: boolean };

export type ProviderInfo = {
  id: string;
  name: string;
  mode: string;
  key: 'required' | 'optional' | 'none' | string;
  baseUrl: string;
  baseUrlEditable: boolean;
  defaultModel: string;
  hasModelList: boolean;
  freeTier: boolean;
  keyUrl: string | null;
};

export type KeyStatus = { hasKey: boolean; last4: string };
export type LocalServer = { provider: string; baseUrl: string; models: string[] };

export type Failure = { code: string; message: string };

export type Outcome = {
  results: (string | null)[];
  /** How many texts from the start are translated. */
  done: number;
  error: Failure | null;
  fromCache: number;
  detected: string | null;
};

export type TranslateArgs = {
  texts: string[];
  kind: 'subtitles' | 'book' | 'manga';
  format: 'srt' | 'vtt' | 'ass' | 'html' | 'plain';
  source?: string | null;
  target?: string | null;
  locale?: string | null;
};

export type DevicePair = {
  from: string;
  to: string;
  fromName: string;
  toName: string;
  bytes: number;
  installed: boolean;
  version: string;
};
export type DeviceProgress = { from: string; to: string; done: number; total: number };
export type AiModel = {
  id: string;
  name: string;
  blurb: string;
  bytes: number;
  licence: string;
  minMemoryGb: number;
  /** `notDownloaded`, `downloading`, `downloaded` or `unsupported`. */
  state: 'notDownloaded' | 'downloading' | 'downloaded' | 'unsupported';
  done: number;
  total: number;
};
export type AiProgress = { id: string; done: number; total: number };
export type DeviceJob = { id: number; engine: string; source: string; target: string; texts: string[] };

export type SubtitleJobArgs = {
  sessionId: string;
  sourceUrl: string;
  sourceName: string;
  source: string;
  target: string;
  startSeconds: number;
};

export type SubtitleOptionLike = {
  id: string;
  label: string;
  lang: string | null;
  url: string;
  format: string;
  isDefault: boolean;
};

export type SubtitleEvent = {
  jobId: string;
  state: 'started' | 'ready' | 'progress' | 'done' | 'failed' | 'cancelled' | string;
  done: number;
  total: number;
  upTo: number;
  option: SubtitleOptionLike | null;
  error: Failure | null;
};

export type BookJobArgs = {
  chapterKey: string;
  html: string;
  source: string;
  target: string;
  progression: number;
  /** `translated` or `both`. */
  show: string;
};

export type BookEvent = {
  jobId: string;
  chapterKey: string;
  state: 'started' | 'ready' | 'progress' | 'done' | 'failed' | 'cancelled' | string;
  done: number;
  total: number;
  /** The first paragraph (1-based) not translated yet; 0 when all are. */
  nextParagraph: number;
  html: string | null;
  error: Failure | null;
};

export type MangaLine = {
  x: number;
  y: number;
  w: number;
  h: number;
  text: string;
  confidence: number;
  /** The closed balloon the line sits in (touching balloons are told apart); null: not looked at yet. */
  group?: number | null;
  /** The screentone caption box or closed balloon around the line (fractions of the page); null: neither. */
  region?: MangaRegion | null;
  /** The web view has looked for `group` and `region`. */
  looked?: boolean;
};

export type MangaRegion = {
  x: number;
  y: number;
  w: number;
  h: number;
  /** A screentone caption box (not a closed balloon). */
  caption: boolean;
};

export type MangaPageArgs = {
  pageKey: string;
  width: number;
  height: number;
  lines: MangaLine[] | null;
  /** `manga`, `comic` or `webtoon`. */
  mode: string;
  source: string;
  target: string;
  fresh: boolean;
  /** Only answer with the lines read, translate nothing. */
  layoutOnly?: boolean;
};

export type MangaBalloon = {
  id: number;
  x: number;
  y: number;
  w: number;
  h: number;
  /** What to cover: the original text's box, a little larger. */
  cover: { x: number; y: number; w: number; h: number };
  /** The original lines' boxes (fractions of the page). */
  sources?: { x: number; y: number; w: number; h: number }[];
  vertical: boolean;
  text: string;
  translated: string | null;
  /** In page pixels. */
  fontSize: number;
  lines: string[];
  overflow: boolean;
  rtl: boolean;
};

export type MangaPageOut = {
  needsOcr: boolean;
  lines?: MangaLine[];
  balloons: MangaBalloon[];
  error: Failure | null;
};

export type OcrSet = { id: string; name: string; bytes: number; installed: boolean; langs: string };
export type OcrProgress = { id: string; done: number; total: number };

export type CacheInfo = { bytes: number };

/** A subtitle of the playing session that can be translated. */
export type SubtitleCandidate = { id: string; label: string; lang: string | null; url: string; name: string };
