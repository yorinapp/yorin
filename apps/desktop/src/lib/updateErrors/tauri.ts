import { listen } from '@tauri-apps/api/event';
import { commands } from '$lib/ipc/bindings';
import type { UpdateErrors, UpdateErrorsApi, UpdateScope } from './types';

const cast = <T>(p: Promise<unknown>) => p as Promise<T>;

/** The update errors over the tauri-specta commands (`src-tauri/src/update_errors.rs`). */
export const tauriUpdateErrorsApi: UpdateErrorsApi = {
  list: (scope) => cast<UpdateErrors>(commands.updateErrorsList(scope)),
  begin: async (scope) => void (await commands.updateErrorsBegin(scope)),
  finish: async (scope) => void (await commands.updateErrorsFinish(scope)),
  updateMedia: (scope, id) => cast<number>(commands.mediaUpdateTitle(scope, id)),
  retry: (scope, targets) => cast<UpdateErrors>(commands.updateErrorsRetry(scope, targets)),
  onChanged: (fn) => listen<UpdateScope>('update-errors-changed', (e) => fn(e.payload)),
};
