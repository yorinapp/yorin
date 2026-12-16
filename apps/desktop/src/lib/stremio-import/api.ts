import type {
  AccountInfo_Serialize as AccountInfo,
  ImportChoices,
  ImportSnapshot_Serialize as ImportSnapshot,
} from '$lib/ipc/bindings';

export type { AccountInfo, ImportChoices, ImportSnapshot };

/** `phase` of a snapshot: what the dialog shows. */
export type ImportPhase = 'idle' | 'linking' | 'loading' | 'preview' | 'importing' | 'finished' | 'failed';

/**
 * "Import from Stremio" (`docs/stremio-import.md`): a state machine in the core (link code, preview, import) that
 * the webview only shows. Tauri commands in the app, a mock in the browser. The session key never reaches the page.
 */
export interface StremioImportApi {
  snapshot(): Promise<ImportSnapshot>;
  /** The settings row: sign in when there is no session, else read the library again. */
  begin(): Promise<void>;
  /** "Try again", or "Sign in again" after the session ended. */
  retry(): Promise<void>;
  /** Closes the dialog; a running import goes on in the background. */
  close(): Promise<void>;
  /** Stops an import (what was done stays), or leaves the link and preview steps. */
  cancel(): Promise<void>;
  /** Ends the session on Stremio and deletes the key. */
  disconnect(): Promise<void>;
  start(choices: ImportChoices): Promise<void>;
  onChanged(listener: (s: ImportSnapshot) => void): Promise<() => void>;
}
