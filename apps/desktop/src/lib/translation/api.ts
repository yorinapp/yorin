import type {
  AiModel,
  AiProgress,
  CacheInfo,
  DeviceJob,
  DevicePair,
  DeviceProgress,
  KeyStatus,
  LanguageInfo,
  LocalServer,
  Outcome,
  ProviderInfo,
  BookEvent,
  BookJobArgs,
  MangaPageArgs,
  MangaPageOut,
  OcrProgress,
  OcrSet,
  SubtitleEvent,
  SubtitleJobArgs,
  TranslateArgs,
  TranslationSettings,
} from './types';

type Unlisten = Promise<() => void>;

/** The translation engine as the web view sees it: the core over IPC in Tauri, a mock in the browser. */
export interface TranslationApi {
  settings(): Promise<TranslationSettings>;
  saveSettings(s: TranslationSettings): Promise<TranslationSettings>;
  languages(): Promise<LanguageInfo[]>;
  appTarget(locale: string): Promise<string>;
  providers(): Promise<ProviderInfo[]>;
  keyStatus(provider: string): Promise<KeyStatus>;
  setKey(provider: string, key: string): Promise<KeyStatus>;
  models(provider: string, baseUrl: string): Promise<string[]>;
  detectLocal(): Promise<LocalServer[]>;
  translate(args: TranslateArgs): Promise<Outcome>;
  test(locale: string): Promise<Outcome>;
  cacheInfo(): Promise<CacheInfo>;
  clearCache(): Promise<CacheInfo>;

  devicePairs(refresh?: boolean): Promise<DevicePair[]>;
  deviceDownload(from: string, to: string): Promise<void>;
  deviceDelete(from: string, to: string): Promise<void>;
  /** One model file's bytes (`model`, `lex`, `srcvocab`, `trgvocab`). */
  deviceFile(from: string, to: string, kind: string): Promise<ArrayBuffer>;
  deviceReply(id: number, texts: string[] | null, error: string | null): Promise<void>;
  onDeviceJob(fn: (job: DeviceJob) => void): Unlisten;
  onDeviceProgress(fn: (p: DeviceProgress) => void): Unlisten;

  /** The on-device AI models with their state on this computer. */
  aiModels(): Promise<AiModel[]>;
  /** Resolves when the download ends (also when it was cancelled); rejects with the reason on failure. */
  aiDownload(id: string): Promise<void>;
  aiCancel(id: string): Promise<void>;
  aiDelete(id: string): Promise<void>;
  onAiProgress(fn: (p: AiProgress) => void): Unlisten;

  subtitleStart(args: SubtitleJobArgs): Promise<string>;
  subtitleCancel(jobId: string): Promise<void>;
  onSubtitle(fn: (e: SubtitleEvent) => void): Unlisten;

  mangaPage(args: MangaPageArgs): Promise<MangaPageOut>;
  ocrSets(): Promise<OcrSet[]>;
  ocrDownload(id: string): Promise<void>;
  ocrDelete(id: string): Promise<void>;
  onOcrProgress(fn: (p: OcrProgress) => void): Unlisten;

  bookStart(args: BookJobArgs): Promise<string>;
  bookCancel(jobId: string): Promise<void>;
  onBook(fn: (e: BookEvent) => void): Unlisten;

  onSettingsChanged(fn: () => void): Unlisten;
}
