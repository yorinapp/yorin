import { isTauri } from '$lib/platform';
import { mockUpdateErrorsApi } from './mock';
import { tauriUpdateErrorsApi } from './tauri';
import type { UpdateErrorsApi } from './types';

/** The last update's failures: the core over IPC inside Tauri, an in-memory mock in the browser. */
export const updateErrorsApi: UpdateErrorsApi = isTauri ? tauriUpdateErrorsApi : mockUpdateErrorsApi;

export type * from './types';
