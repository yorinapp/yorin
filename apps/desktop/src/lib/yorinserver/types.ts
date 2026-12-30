/**
 * Settings › Yorin server (`docs/yorin-server.md`): the TypeScript side of `src-tauri/src/yorin_server.rs`. The server
 * is a separate program the app downloads, runs as a child process and stops when it quits. The access key never
 * reaches the webview except inside the pairing QR code.
 */
export type Access = 'local' | 'network';
export type ServerPhase = 'off' | 'downloading' | 'starting' | 'running' | 'failed';
export type FailKind = 'portInUse' | 'download' | 'spawn' | 'crashed' | 'timeout';
export type EngineId = 'mihon' | 'cloudstream';

export interface HostPrefs {
  enabled: boolean;
  port: number;
  access: Access;
  /** Suwayomi inside the server (optional; Mihon extensions run on the server's own extension host either way). */
  mihon: boolean;
  cloudstream: boolean;
}

export interface EngineView {
  id: EngineId;
  name: string;
  detail: string;
  status: 'off' | 'starting' | 'running' | 'stopped' | 'failed';
  enabled: boolean;
}

export interface PairingView {
  address: string;
  /** A short fingerprint of the access key (never the key). */
  accessKey: string;
  qrSvg: string;
}

export interface ServerView {
  prefs: HostPrefs;
  phase: ServerPhase;
  reason: string | null;
  fail: FailKind | null;
  downloaded: number;
  total: number | null;
  restarts: number;
  version: string | null;
  installed: boolean;
  engines: EngineView[];
  localAddress: string;
  pairing: PairingView | null;
  /** What switching on downloads: the server (0 when unknown). */
  downloadBytes: number;
  /** Suwayomi-Server's download, when the Mihon engine is on. */
  suwayomiBytes: number;
  log: string[];
}

export interface HostPatch {
  port?: number;
  access?: Access;
  mihon?: boolean;
  cloudstream?: boolean;
}

export type ServerFamily = 'cloudstream' | 'aniyomi' | 'mihon' | 'kotatsu' | 'shosetsu' | 'ireader';

/** The JVM host's source formats (Mihon's, Kotatsu's, Shosetsu's and IReader's): their sources show up in Browse. */
export const sourceFamilies: readonly ServerFamily[] = ['mihon', 'kotatsu', 'shosetsu', 'ireader'];
export const isSourceFamily = (f: ServerFamily): boolean => sourceFamilies.includes(f);
export type ExtensionAction = 'install' | 'update' | 'remove';

/** One extension of a server-backed repository (CloudStream through the Bridge, Aniyomi through the host). */
export interface ServerExtension {
  id: string;
  name: string;
  version: string;
  installed: boolean;
  hasUpdate: boolean;
  language: string | null;
  iconUrl: string | null;
  description: string | null;
  kinds: string[];
  /** Its site is down. */
  down: boolean;
  /** Why an installed extension didn't load. */
  error: string | null;
  hasSettings: boolean;
  /**
   * CloudStream: it also looks for streams of films and series from search and other sources. Absent or null when the
   * server doesn't say (an older engine), which hides the switches.
   */
  useForOtherTitles?: boolean | null;
}

export interface ServerRepo {
  family: ServerFamily;
  url: string;
  name: string;
  description: string | null;
  extensions: ServerExtension[];
}

export interface RepoSummary {
  repositories: number;
  extensions: number;
}

export interface YorinServerApi {
  status(): Promise<ServerView>;
  setEnabled(on: boolean): Promise<ServerView>;
  configure(patch: HostPatch): Promise<ServerView>;
  retry(): Promise<ServerView>;
  /** A new access key; devices paired before stop working. */
  resetToken(): Promise<ServerView>;
  log(lines: number): Promise<string[]>;
  /** The server's Mihon, CloudStream and Aniyomi repositories. */
  repos(refresh?: boolean): Promise<ServerRepo[]>;
  repo(family: ServerFamily, url: string, refresh?: boolean): Promise<ServerRepo>;
  addRepo(family: ServerFamily, url: string): Promise<ServerRepo>;
  removeRepo(family: ServerFamily, url: string): Promise<void>;
  /** Install, update or remove; the add-ons are synced before it answers. */
  extension(action: ExtensionAction, family: ServerFamily, repoUrl: string, id: string): Promise<void>;
  /** "Use for other titles" on or off for installed CloudStream extensions (one, or all for the main switch). */
  setOtherTitles(names: string[], on: boolean): Promise<void>;
  repoSummary(): Promise<RepoSummary>;
  onChange(fn: (v: ServerView) => void): Promise<() => void>;
}
