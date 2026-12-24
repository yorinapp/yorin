import { listen } from '@tauri-apps/api/event';
import { invoke } from '@tauri-apps/api/core';
import { commands } from '$lib/ipc/bindings';
import type { TranslationApi } from './api';

const cast = <T>(p: Promise<unknown>) => p as Promise<T>;
const done = async (p: Promise<unknown>) => void (await p);

/** The translation API over the tauri-specta commands (`src-tauri/src/translation`). */
export const tauriTranslationApi: TranslationApi = {
  settings: () => cast(commands.translationSettingsGet()),
  saveSettings: (s) => cast(commands.translationSettingsSet(s as never)),
  languages: () => cast(commands.translationLanguages()),
  appTarget: (l) => cast(commands.translationAppTarget(l)),
  providers: () => cast(commands.translationProviders()),
  keyStatus: (p) => cast(commands.translationKeyStatus(p)),
  setKey: (p, k) => cast(commands.translationKeySet(p, k)),
  models: (p, b) => cast(commands.translationModels(p, b)),
  detectLocal: () => cast(commands.translationDetectLocal()),
  translate: (a) => cast(commands.translationTranslate(a as never)),
  test: (l) => cast(commands.translationTest(l)),
  cacheInfo: () => cast(commands.translationCacheInfo()),
  clearCache: () => cast(commands.translationCacheClear()),

  devicePairs: (refresh = false) => cast(commands.translationDevicePairs(refresh)),
  deviceDownload: (f, t) => done(commands.translationDeviceDownload(f, t)),
  deviceDelete: (f, t) => done(commands.translationDeviceDelete(f, t)),
  // A raw binary response: not a typed command result.
  deviceFile: (from, to, kind) => invoke<ArrayBuffer>('translation_device_file', { from, to, kind }),
  deviceReply: (id, texts, error) => done(commands.translationDeviceReply(id, texts, error)),
  onDeviceJob: (fn) => listen('translation://device', (e) => fn(e.payload as never)),
  onDeviceProgress: (fn) => listen('translation://device-progress', (e) => fn(e.payload as never)),

  aiModels: () => cast(commands.translationAiModels()),
  aiDownload: (id) => done(commands.translationAiDownload(id)),
  aiCancel: (id) => done(commands.translationAiCancel(id)),
  aiDelete: (id) => done(commands.translationAiDelete(id)),
  onAiProgress: (fn) => listen('translation://ai-progress', (e) => fn(e.payload as never)),

  subtitleStart: (a) => cast(commands.translationSubtitleStart(a as never)),
  subtitleCancel: (id) => done(commands.translationSubtitleCancel(id)),
  onSubtitle: (fn) => listen('translation://subtitle', (e) => fn(e.payload as never)),

  mangaPage: (a) => cast(commands.translationMangaPage(a as never)),
  ocrSets: () => cast(commands.translationOcrSets()),
  ocrDownload: (id) => done(commands.translationOcrDownload(id)),
  ocrDelete: (id) => done(commands.translationOcrDelete(id)),
  onOcrProgress: (fn) => listen('translation://ocr-progress', (e) => fn(e.payload as never)),

  bookStart: (a) => cast(commands.translationBookStart(a as never)),
  bookCancel: (id) => done(commands.translationBookCancel(id)),
  onBook: (fn) => listen('translation://book', (e) => fn(e.payload as never)),

  onSettingsChanged: (fn) => listen('translation-settings-changed', () => fn()),
};
