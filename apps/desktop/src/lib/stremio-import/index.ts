import { isTauri } from '$lib/platform';
import type { StremioImportApi } from './api';
import { mockStremioImportApi } from './mock';
import { tauriStremioImportApi } from './tauri';

/** Import from Stremio: the core over IPC inside Tauri, an in-memory walk-through in the browser. */
export const stremioImportApi: StremioImportApi = isTauri ? tauriStremioImportApi : mockStremioImportApi;

export type * from './api';
