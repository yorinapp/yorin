import { listen } from '@tauri-apps/api/event';
import { commands } from '$lib/ipc/bindings';
import type { ImportSnapshot, StremioImportApi } from './api';

const done = async (p: Promise<unknown>) => void (await p);

/** The import over the tauri-specta commands (`src-tauri/src/media/stremio_import.rs`). */
export const tauriStremioImportApi: StremioImportApi = {
  snapshot: () => commands.stremioImportSnapshot(),
  begin: () => done(commands.stremioImportBegin()),
  retry: () => done(commands.stremioImportRetry()),
  close: () => done(commands.stremioImportClose()),
  cancel: () => done(commands.stremioImportCancel()),
  disconnect: () => done(commands.stremioImportDisconnect()),
  start: (choices) => done(commands.stremioImportStart(choices)),
  onChanged: (fn) => listen<ImportSnapshot>('stremio-import-changed', (e) => fn(e.payload)),
};
