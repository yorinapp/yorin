import { isTauri } from '$lib/platform';
import type { TranslationApi } from './api';
import { mockTranslationApi } from './mock';
import { tauriTranslationApi } from './tauri';

export const translationApi: TranslationApi = isTauri ? tauriTranslationApi : mockTranslationApi;

export type { TranslationApi } from './api';
export type * from './types';
