/** The server's JSON API (`apps/desktop/crates/yorin-web/src/api.rs`). */

export type Source = { id: string; name: string; lang: string };
export type Broken = { id: string; name: string; reason: string };
export type Repo = { url: string; name: string };
export type CatalogSource = Source & {
  version: string;
  repository: string;
  installed: boolean;
  hasUpdate: boolean;
  nsfw: boolean;
};
export type Card = { url: string; title: string; cover: string | null; caption: string | null };
export type Episode = {
  url: string;
  number: number;
  title: string | null;
  thumbnail: string | null;
  filler: boolean;
};
export type Title = {
  title: string | null;
  description: string | null;
  cover: string | null;
  banner: string | null;
  status: string | null;
  year: string | null;
  genres: string[];
  sourceName: string;
  hasDub: boolean;
  episodes: Episode[];
};
export type Subtitle = { label: string; lang: string | null; url: string; default: boolean };
export type Stream = {
  id: number;
  label: string | null;
  quality: string | null;
  kind: string;
  container: 'hls' | 'mp4' | 'unknown';
  url: string;
  subtitles: Subtitle[];
  skips: { type: string; startMs: number; endMs: number }[];
};

export class ApiError extends Error {
  constructor(
    message: string,
    readonly status: number,
  ) {
    super(message);
  }
}

/** Called when the session has ended. */
export let onSignedOut = () => {};
export const whenSignedOut = (f: () => void) => (onSignedOut = f);

async function call<T>(path: string, init: { method?: string; body?: unknown } = {}): Promise<T> {
  const res = await fetch(path, {
    method: init.method ?? 'GET',
    headers: init.body ? { 'content-type': 'application/json' } : undefined,
    body: init.body ? JSON.stringify(init.body) : undefined,
  });
  if (!res.ok) {
    const body = (await res.json().catch(() => null)) as { error?: string } | null;
    if (res.status === 401 && path !== '/api/login') onSignedOut();
    throw new ApiError(body?.error ?? `The server answered ${res.status}`, res.status);
  }
  return (res.status === 204 ? undefined : await res.json()) as T;
}

const query = (params: Record<string, string | number | undefined>) =>
  new URLSearchParams(
    Object.entries(params).flatMap(([k, v]) => (v === undefined ? [] : [[k, String(v)]])),
  ).toString();

export const api = {
  me: () => call<{ passwordSet: boolean; signedIn: boolean }>('/api/me'),
  login: (password: string) => call<void>('/api/login', { method: 'POST', body: { password } }),
  logout: () => call<void>('/api/logout', { method: 'POST' }),
  repos: () => call<Repo[]>('/api/repos'),
  addRepo: (url: string) => call<Repo>('/api/repos', { method: 'POST', body: { url } }),
  removeRepo: (url: string) => call<void>(`/api/repos?${query({ url })}`, { method: 'DELETE' }),
  catalog: () =>
    call<{ sources: CatalogSource[]; failures: { url: string; message: string }[] }>('/api/catalog'),
  sources: () => call<{ sources: Source[]; broken: Broken[] }>('/api/sources'),
  install: (id: string) => call<void>(`/api/sources/${id}`, { method: 'POST' }),
  uninstall: (id: string) => call<void>(`/api/sources/${id}`, { method: 'DELETE' }),
  home: (id: string) => call<{ rows: { title: string; items: Card[] }[] }>(`/api/sources/${id}/home`),
  search: (id: string, q: string, page: number) =>
    call<{ items: Card[] }>(`/api/sources/${id}/search?${query({ q, page })}`),
  title: (id: string, url: string, category?: string) =>
    call<Title>(`/api/sources/${id}/title?${query({ url, category })}`),
  streams: (id: string, url: string, category?: string) =>
    call<{ streams: Stream[] }>(`/api/sources/${id}/streams?${query({ url, category })}`),
};
