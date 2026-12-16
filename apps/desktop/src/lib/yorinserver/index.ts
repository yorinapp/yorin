import { isTauri } from '$lib/platform';
import { mockYorinServerApi } from './mock';
import { tauriYorinServerApi } from './tauri';
import type { YorinServerApi } from './types';

/** Yorin server hosting: the core over IPC inside Tauri, an in-memory mock in the browser. */
export const yorinServerApi: YorinServerApi = isTauri ? tauriYorinServerApi : mockYorinServerApi;

export type * from './types';
