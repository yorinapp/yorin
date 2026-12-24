import type { TranslationApi } from './api';
import type {
  AiModel,
  AiProgress,
  DevicePair,
  DeviceProgress,
  KeyStatus,
  LanguageInfo,
  ProviderInfo,
  BookEvent,
  OcrProgress,
  OcrSet,
  SubtitleEvent,
  TranslationSettings,
} from './types';

/** The browser's stand-in for the core: settings in memory, canned translations, a fake download. */
const L = (code: string, name: string, rtl = false): LanguageInfo => ({ code, name, rtl, deepl: true });
const languages: LanguageInfo[] = [
  L('ar', 'Arabic', true),
  L('zh-Hans', 'Chinese (Simplified)'),
  L('zh-Hant', 'Chinese (Traditional)'),
  L('nl', 'Dutch'),
  L('en', 'English'),
  L('fr', 'French'),
  L('de', 'German'),
  L('he', 'Hebrew', true),
  L('hi', 'Hindi'),
  L('id', 'Indonesian'),
  L('it', 'Italian'),
  L('ja', 'Japanese'),
  L('ko', 'Korean'),
  L('pl', 'Polish'),
  L('pt-BR', 'Portuguese (Brazil)'),
  L('ru', 'Russian'),
  L('es', 'Spanish'),
  L('tr', 'Turkish'),
  L('uk', 'Ukrainian'),
  L('vi', 'Vietnamese'),
];

const P = (id: string, name: string, o: Partial<ProviderInfo> = {}): ProviderInfo => ({
  id,
  name,
  mode: 'key',
  key: 'required',
  baseUrl: '',
  baseUrlEditable: false,
  defaultModel: '',
  hasModelList: true,
  freeTier: false,
  keyUrl: null,
  ...o,
});
const providers: ProviderInfo[] = [
  P('openai', 'OpenAI (ChatGPT)', {
    defaultModel: 'gpt-4.1-mini',
    keyUrl: 'https://platform.openai.com/api-keys',
  }),
  P('anthropic', 'Anthropic (Claude)', { defaultModel: 'claude-haiku-4-5' }),
  P('gemini', 'Google Gemini', { defaultModel: 'gemini-2.5-flash', freeTier: true }),
  P('deepl', 'DeepL', { hasModelList: false }),
  P('groq', 'Groq', { defaultModel: 'llama-3.3-70b-versatile', freeTier: true }),
  P('openrouter', 'OpenRouter', { defaultModel: 'google/gemini-2.5-flash' }),
  P('deepseek', 'DeepSeek', { defaultModel: 'deepseek-chat' }),
  P('ollama', 'Ollama', { key: 'none', baseUrl: 'http://localhost:11434/v1', baseUrlEditable: true }),
  P('lmstudio', 'LM Studio', { key: 'none', baseUrl: 'http://localhost:1234/v1', baseUrlEditable: true }),
  P('custom', 'Other (OpenAI-compatible)', { key: 'optional', baseUrlEditable: true }),
];

const defaults: TranslationSettings = {
  mode: 'online',
  source: 'auto',
  target: '',
  provider: 'openai',
  model: '',
  baseUrl: '',
  deviceModel: '',
  subtitlesSelectWhenReady: true,
  subtitlesSaveWithDownloads: true,
  booksShow: 'translated',
  booksAhead: 3,
  mangaOcr: 'accurate',
  mangaMinConfidence: 0.5,
  mangaFont: '',
  mangaTextCase: 'auto',
  mangaAhead: 2,
  mangaShowOriginal: false,
};

let current: TranslationSettings = { ...defaults };
const keys = new Map<string, string>();
const demoKeys = new URLSearchParams(typeof location === 'undefined' ? '' : location.search).get(
  'mockTranslation',
);
if (demoKeys === 'keys' || demoKeys === 'full') {
  keys.set('gemini', 'AIzaSyDemo-key-7c2Q');
  current = {
    ...current,
    mode: 'key',
    provider: 'gemini',
    model: 'gemini-2.5-flash',
    source: 'ja',
    target: 'en',
  };
}
let pairs: DevicePair[] = [
  {
    from: 'ja',
    to: 'en',
    fromName: 'Japanese',
    toName: 'English',
    bytes: 55_000_000,
    installed: demoKeys === 'full',
    version: '2.1',
  },
  {
    from: 'en',
    to: 'ja',
    fromName: 'English',
    toName: 'Japanese',
    bytes: 51_000_000,
    installed: false,
    version: '2.3',
  },
  {
    from: 'es',
    to: 'en',
    fromName: 'Spanish',
    toName: 'English',
    bytes: 41_000_000,
    installed: false,
    version: '2.0',
  },
  {
    from: 'en',
    to: 'es',
    fromName: 'English',
    toName: 'Spanish',
    bytes: 42_000_000,
    installed: false,
    version: '2.0',
  },
  {
    from: 'ko',
    to: 'en',
    fromName: 'Korean',
    toName: 'English',
    bytes: 52_000_000,
    installed: false,
    version: '2.0',
  },
  {
    from: 'fr',
    to: 'en',
    fromName: 'French',
    toName: 'English',
    bytes: 40_000_000,
    installed: false,
    version: '2.0',
  },
];
let cacheBytes = demoKeys === 'full' ? 212 * 1024 * 1024 : 0;
const settingsListeners = new Set<() => void>();
/** The catalogue (contracts/fixtures/translation/device-models.json; `mock.test.ts` checks it), with demo states. */
export const AI_MODEL_ROWS = [
  {
    id: 'gemma-3-1b',
    name: 'Gemma 3 · 1B',
    blurb: 'Fast but rough; short lines',
    bytes: 806058240,
    licence: 'Gemma Terms of Use',
    minMemoryGb: 4,
  },
  {
    id: 'qwen3-1.7b',
    name: 'Qwen 3 · 1.7B',
    blurb: 'Fast but rough; better for Japanese, Chinese and Korean',
    bytes: 1107409472,
    licence: 'Apache-2.0',
    minMemoryGb: 6,
  },
  {
    id: 'gemma-3-4b',
    name: 'Gemma 3 · 4B',
    blurb: 'Best offline quality, most languages',
    bytes: 2489757856,
    licence: 'Gemma Terms of Use',
    minMemoryGb: 6,
  },
  {
    id: 'qwen3-4b',
    name: 'Qwen 3 · 4B',
    blurb: 'Very good offline quality; strong for Japanese, Chinese and Korean',
    bytes: 2497281120,
    licence: 'Apache-2.0',
    minMemoryGb: 6,
  },
];
const aiModels: AiModel[] = AI_MODEL_ROWS.map((r, i) => ({
  ...r,
  state: i === 0 ? 'downloaded' : i === 3 ? 'unsupported' : 'notDownloaded',
  done: i === 0 ? r.bytes : 0,
  total: r.bytes,
}));
const aiListeners = new Set<(p: AiProgress) => void>();
const aiCancelled = new Set<string>();
const progressListeners = new Set<(p: DeviceProgress) => void>();
const ocrListeners = new Set<(p: OcrProgress) => void>();
const ocrSets: OcrSet[] = [
  {
    id: 'ja',
    name: 'Japanese (vertical and horizontal) and English',
    bytes: 9_621_828,
    installed: demoKeys === 'full',
    langs: 'jpn_vert+jpn+eng',
  },
  {
    id: 'zh-Hans',
    name: 'Chinese, Simplified, and English',
    bytes: 6_582_244,
    installed: false,
    langs: 'chi_sim+eng',
  },
  {
    id: 'zh-Hant',
    name: 'Chinese, Traditional, and English',
    bytes: 6_479_730,
    installed: false,
    langs: 'chi_tra+eng',
  },
  { id: 'ko', name: 'Korean and English', bytes: 5_790_503, installed: false, langs: 'kor+eng' },
];
const bookListeners = new Set<(e: BookEvent) => void>();
const subtitleListeners = new Set<(e: SubtitleEvent) => void>();

const status = (p: string): KeyStatus => {
  const k = keys.get(p) ?? '';
  return { hasKey: k.length > 0, last4: k.slice(-4) };
};

const demo: Record<string, string> = {
  'おはようございます。': 'Good morning.',
  '昨日の夜、星が湖に落ちた。': 'The star fell into the lake last night.',
};
const wait = (ms: number) => new Promise((r) => setTimeout(r, ms));

export const mockTranslationApi: TranslationApi = {
  settings: async () => ({ ...current }),
  saveSettings: async (s) => {
    current = { ...s };
    return { ...current };
  },
  languages: async () => languages,
  appTarget: async (l) => languages.find((x) => x.code === l.split('-')[0])?.code ?? 'en',
  providers: async () => providers,
  keyStatus: async (p) => status(p),
  setKey: async (p, k) => {
    if (k.trim()) keys.set(p, k.trim());
    else keys.delete(p);
    return status(p);
  },
  models: async (p) =>
    p === 'gemini'
      ? ['gemini-2.5-flash', 'gemini-2.5-flash-lite', 'gemini-2.5-pro']
      : p === 'ollama'
        ? ['qwen3:8b', 'llama3.2:3b']
        : ['gpt-4.1-mini', 'gpt-4.1', 'gpt-5-mini'],
  detectLocal: async () =>
    demoKeys === 'full'
      ? [{ provider: 'ollama', baseUrl: 'http://localhost:11434/v1', models: ['qwen3:8b'] }]
      : [],
  translate: async (a) => {
    await wait(400);
    const results = a.texts.map((t) => demo[t] ?? `${t} (${a.target ?? 'en'})`);
    return { results, done: results.length, error: null, fromCache: 0, detected: 'ja' };
  },
  test: async () => ({
    results: ['Buenos días. ¿Adónde vas?'],
    done: 1,
    error: null,
    fromCache: 0,
    detected: 'en',
  }),
  cacheInfo: async () => ({ bytes: cacheBytes }),
  clearCache: async () => {
    cacheBytes = 0;
    return { bytes: 0 };
  },

  aiModels: async () => aiModels.map((x) => ({ ...x })),
  aiDownload: async (id) => {
    const x = aiModels.find((m) => m.id === id);
    if (!x || x.state !== 'notDownloaded') return;
    x.state = 'downloading';
    aiCancelled.delete(id);
    for (let i = 1; i <= 20; i++) {
      await wait(250);
      if (aiCancelled.has(id)) {
        x.state = 'notDownloaded';
        x.done = 0;
        return;
      }
      x.done = (x.bytes * i) / 20;
      for (const fn of aiListeners) fn({ id, done: x.done, total: x.bytes });
    }
    x.state = 'downloaded';
  },
  aiCancel: async (id) => void aiCancelled.add(id),
  aiDelete: async (id) => {
    const x = aiModels.find((m) => m.id === id);
    if (x) Object.assign(x, { state: 'notDownloaded', done: 0 });
    if (current.deviceModel === id) current = { ...current, deviceModel: '' };
  },
  onAiProgress: async (fn) => {
    aiListeners.add(fn);
    return () => aiListeners.delete(fn);
  },

  devicePairs: async () => pairs.map((p) => ({ ...p })),
  deviceDownload: async (from, to) => {
    const p = pairs.find((x) => x.from === from && x.to === to);
    if (!p) return;
    for (let i = 1; i <= 10; i++) {
      await wait(120);
      for (const fn of progressListeners) fn({ from, to, done: (p.bytes * i) / 10, total: p.bytes });
    }
    p.installed = true;
  },
  deviceDelete: async (from, to) => {
    const p = pairs.find((x) => x.from === from && x.to === to);
    if (p) p.installed = false;
    pairs = [...pairs];
  },
  deviceFile: async () => new ArrayBuffer(0),
  deviceReply: async () => {},
  onDeviceJob: async () => () => {},
  onDeviceProgress: async (fn) => {
    progressListeners.add(fn);
    return () => progressListeners.delete(fn);
  },

  subtitleStart: async (a) => {
    const jobId = `mock-${Date.now()}`;
    const emit = (e: Partial<SubtitleEvent>) =>
      subtitleListeners.forEach((fn) =>
        fn({ jobId, state: 'progress', done: 0, total: 300, upTo: 0, option: null, error: null, ...e }),
      );
    const option = {
      id: 't-mock',
      label: `${languages.find((l) => l.code === a.target)?.name ?? a.target} (translated)`,
      lang: a.target,
      url: '',
      format: 'vtt',
      isDefault: false,
    };
    void (async () => {
      emit({ state: 'started' });
      await wait(600);
      emit({ state: 'ready', done: 60, upTo: a.startSeconds + 240, option });
      await wait(900);
      emit({ state: 'progress', done: 180, upTo: 1800 });
      await wait(900);
      emit({ state: 'done', done: 300, upTo: 2700, option: { ...option, id: 't-mock-full' } });
    })();
    return jobId;
  },
  subtitleCancel: async () => {},
  onSubtitle: async (fn) => {
    subtitleListeners.add(fn);
    return () => subtitleListeners.delete(fn);
  },

  mangaPage: async (a) => {
    await wait(700);
    if (!a.lines) return { needsOcr: true, lines: [], balloons: [], error: null };
    if (a.layoutOnly) return { needsOcr: false, lines: a.lines, balloons: [], error: null };
    const balloons = a.lines.map((l, i) => {
      const w = Math.min(1, l.w + 0.06);
      return {
        id: i + 1,
        x: Math.max(0, l.x - 0.03),
        y: Math.max(0, l.y - 0.01),
        w,
        h: l.h + 0.02,
        cover: { x: l.x, y: l.y, w: l.w, h: l.h },
        sources: [{ x: l.x, y: l.y, w: l.w, h: l.h }],
        vertical: false,
        text: l.text,
        translated: 'LIVE TEXT FINDS WORDS ON THE PAGE.',
        fontSize: 16,
        lines: ['LIVE TEXT FINDS WORDS', 'ON THE PAGE.'],
        overflow: false,
        rtl: false,
      };
    });
    return { needsOcr: false, balloons, error: null };
  },
  ocrSets: async () => ocrSets.map((s) => ({ ...s })),
  ocrDownload: async (id) => {
    for (let i = 1; i <= 4; i++) {
      await wait(250);
      ocrListeners.forEach((fn) => fn({ id, done: i * 2_500_000, total: 10_000_000 }));
    }
    const s = ocrSets.find((x) => x.id === id);
    if (s) s.installed = true;
  },
  ocrDelete: async (id) => {
    const s = ocrSets.find((x) => x.id === id);
    if (s) s.installed = false;
  },
  onOcrProgress: async (fn) => {
    ocrListeners.add(fn);
    return () => ocrListeners.delete(fn);
  },

  bookStart: async (a) => {
    const jobId = `mock-bk-${Date.now()}`;
    const emit = (e: Partial<BookEvent>) =>
      bookListeners.forEach((fn) =>
        fn({
          jobId,
          chapterKey: a.chapterKey,
          state: 'progress',
          done: 0,
          total: 12,
          nextParagraph: 1,
          html: null,
          error: null,
          ...e,
        }),
      );
    void (async () => {
      emit({ state: 'started' });
      await wait(500);
      emit({ state: 'ready', done: 4, nextParagraph: 5, html: a.html });
      await wait(900);
      emit({ state: 'done', done: 12, nextParagraph: 0, html: a.html });
    })();
    return jobId;
  },
  bookCancel: async () => {},
  onBook: async (fn) => {
    bookListeners.add(fn);
    return () => bookListeners.delete(fn);
  },

  onSettingsChanged: async (fn) => {
    settingsListeners.add(fn);
    return () => settingsListeners.delete(fn);
  },
};
