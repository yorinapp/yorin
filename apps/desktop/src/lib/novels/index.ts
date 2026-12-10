import { isTauri } from '$lib/platform';
import type { NovelsApi } from './api';
import { mockNovelsApi } from './mock';
import { tauriNovelsApi } from './tauri';

/** The Novels API for the screens: the core over IPC inside Tauri, the in-memory mock in the browser. */
export const novelsApi: NovelsApi = isTauri ? tauriNovelsApi : mockNovelsApi;

export type * from './api';
