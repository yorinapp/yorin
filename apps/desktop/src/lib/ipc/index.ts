import { isTauri } from '$lib/platform';
import type { AppInfo } from './bindings';

export type { AppInfo };

/**
 * The typed bridge to the Rust core. In Tauri it calls the tauri-specta commands (`bindings.ts`); in the
 * browser it falls back to local mocks so the whole UI runs under Vite.
 */
const bindings = () => import('./bindings').then((m) => m.commands);

export async function appInfo(): Promise<AppInfo> {
  if (isTauri) {
    return (await bindings()).appInfo();
  }
  return { name: 'Yorin', version: '0.0.1', os: 'browser', arch: 'web', tauri: '—', debug: true };
}

const LOCAL_KEY = 'yorin.settings';

/** Settings live in `<app data>/settings.json` (Rust) so they survive webview resets; localStorage in the browser. */
export async function loadSettings(): Promise<unknown> {
  if (isTauri) {
    const json = await (await bindings()).settingsLoad();
    return json ? JSON.parse(json) : null;
  }
  try {
    const raw = localStorage.getItem(LOCAL_KEY);
    return raw ? JSON.parse(raw) : null;
  } catch {
    return null;
  }
}

export async function saveSettings(value: unknown): Promise<void> {
  const json = JSON.stringify(value);
  try {
    // Also cached locally so the first paint already has the right theme.
    localStorage.setItem(LOCAL_KEY, json);
  } catch {
    /* private mode */
  }
  if (isTauri) await (await bindings()).settingsSave(json);
}

/**
 * Calls `run` when the core changed the settings file: a restored backup or another desktop's newer settings from
 * folder sync. Returns the unsubscribe. Nothing in the browser.
 */
export async function onSettingsChanged(run: () => void): Promise<() => void> {
  if (!isTauri) return () => {};
  const { listen } = await import('@tauri-apps/api/event');
  return listen('settings-changed', () => run());
}

/** Refreshes the first-paint copy without writing the file (that would count as a change made here). */
export function cacheSettings(value: unknown) {
  try {
    localStorage.setItem(LOCAL_KEY, JSON.stringify(value));
  } catch {
    /* private mode */
  }
}

export function cachedSettings(): unknown {
  try {
    const raw = localStorage.getItem(LOCAL_KEY);
    return raw ? JSON.parse(raw) : null;
  } catch {
    return null;
  }
}

/** Whether the main window got its Mica / vibrancy backdrop (Windows 11, macOS); false in the browser and elsewhere. */
export async function windowGlass(): Promise<boolean> {
  if (!isTauri) return false;
  try {
    return await (await bindings()).windowGlass();
  } catch {
    return false;
  }
}
