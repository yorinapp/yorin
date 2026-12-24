import { listen } from '@tauri-apps/api/event';
import { commands } from '$lib/ipc/bindings';
import type { RepoSummary, ServerRepo, ServerView, YorinServerApi } from './types';

const cast = <T>(p: Promise<unknown>) => p as Promise<T>;

/** The server host over the tauri-specta commands (`src-tauri/src/yorin_server.rs`). */
export const tauriYorinServerApi: YorinServerApi = {
  status: () => cast<ServerView>(commands.yorinServerStatus()),
  setEnabled: (on) => cast<ServerView>(commands.yorinServerSetEnabled(on)),
  configure: (patch) =>
    cast<ServerView>(
      commands.yorinServerConfigure({
        port: patch.port ?? null,
        access: patch.access ?? null,
        mihon: patch.mihon ?? null,
        cloudstream: patch.cloudstream ?? null,
      }),
    ),
  retry: () => cast<ServerView>(commands.yorinServerRetry()),
  resetToken: () => cast<ServerView>(commands.yorinServerResetToken()),
  log: (lines) => cast<string[]>(commands.yorinServerLog(lines)),
  repos: (refresh = false) => cast<ServerRepo[]>(commands.yorinServerRepos(refresh)),
  repo: (family, url, refresh = false) => cast<ServerRepo>(commands.yorinServerRepo(family, url, refresh)),
  addRepo: (family, url) => cast<ServerRepo>(commands.yorinServerAddRepo(family, url)),
  removeRepo: (family, url) => cast<void>(commands.yorinServerRemoveRepo(family, url)),
  extension: (action, family, repoUrl, id) =>
    cast<void>(commands.yorinServerExtension(action, family, repoUrl, id)),
  setOtherTitles: async (names, on) => void (await commands.yorinServerSetOtherTitles(names, on)),
  repoSummary: () => cast<RepoSummary>(commands.yorinServerRepoSummary()),
  onChange: (fn) => listen<ServerView>('yorin-server-changed', (e) => fn(e.payload)),
};
