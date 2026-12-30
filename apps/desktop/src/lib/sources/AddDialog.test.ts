import { fireEvent, render, screen } from '@testing-library/svelte';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import type { YorinServerApi } from '$lib/yorinserver/types';

const nav = vi.hoisted(() => ({ goto: vi.fn(async () => {}) }));
vi.mock('$app/navigation', () => ({ goto: nav.goto, replaceState: vi.fn() }));
vi.mock('$lib/stores/ui.svelte', () => ({ ui: { toast: vi.fn() } }));

const holder = vi.hoisted(() => ({ api: null as unknown as YorinServerApi }));
vi.mock('$lib/yorinserver', () => ({
  yorinServerApi: new Proxy({}, { get: (_t, k) => (holder.api as never)[k] }),
}));

import { mediaApi } from '$lib/media';
import { createMockYorinServerApi } from '$lib/yorinserver/mock';
import { yorinServer } from '$lib/yorinserver/store.svelte';
import AddDialog from './AddDialog.svelte';

const REPO = 'https://cs.example.org/repo/repo.json';
const LIST = 'https://cs.example.org/repo/plugins.json';
const cloudstreamBodies: Record<string, string> = {
  [REPO]: '{"name":"Example Streams","manifestVersion":1,"pluginLists":["plugins.json"]}',
  [LIST]: '[{"internalName":"ExampleProvider","name":"Example","url":"https://cs.example.org/a.cs3"}]',
  'https://anime.example.org/aniyomi-extensions/index.min.json':
    '[{"name":"Aniyomi: One","pkg":"eu.kanade.tachiyomi.animeextension.en.one","apk":"one.apk","lang":"en"}]',
};

async function open(scenario: 'off' | 'running', link: string) {
  holder.api = createMockYorinServerApi(scenario);
  yorinServer.view = await holder.api.status();
  vi.spyOn(mediaApi, 'linkText').mockImplementation(async (u: string) => {
    const body = cloudstreamBodies[u];
    if (!body) throw new Error('no body');
    return body;
  });
  render(AddDialog, { open: true, link, onchanged: vi.fn(), onbig: vi.fn() });
}

Object.defineProperty(window, 'matchMedia', {
  value: () => ({ matches: true, addEventListener() {}, removeEventListener() {} }),
});

Element.prototype.animate = function () {
  const a = {
    cancel() {},
    finish() {},
    pause() {},
    play() {},
    currentTime: 0,
    onfinish: null as null | (() => void),
  };
  queueMicrotask(() => a.onfinish?.());
  return a as unknown as Animation;
};

describe('Add dialog: CloudStream and Aniyomi repositories', () => {
  beforeEach(() => {
    document.body.innerHTML = '';
    nav.goto.mockClear();
  });

  /** The repository's card stays in the dialog, with what it offers. */
  const listed = () => screen.findByRole('button', { name: 'Done' });

  it('a cloudstreamrepo:// link offers Add to Yorin server when the server is on', async () => {
    await open('running', 'cloudstreamrepo://cs.example.org/repo/repo.json');
    const add = await screen.findByRole('button', { name: 'Add to Yorin server' });
    expect(screen.queryByText(/can't run them/)).toBeNull();
    await fireEvent.click(add);
    await listed();
    expect(nav.goto).not.toHaveBeenCalled();
  });

  it('a repo.json whose plugin list is CloudStream is read and offered too', async () => {
    await open('running', REPO);
    expect(await screen.findByRole('button', { name: 'Add to Yorin server' })).toBeTruthy();
  });

  it('with the server off it offers to turn it on, and opens its settings', async () => {
    await open('off', 'cloudstreamrepo://cs.example.org/repo/repo.json');
    const on = await screen.findByRole('button', { name: 'Turn on Yorin server' });
    expect(screen.queryByRole('button', { name: 'Add to Yorin server' })).toBeNull();
    await fireEvent.click(on);
    expect(nav.goto).toHaveBeenCalledWith('/settings/server');
  });

  it('an Aniyomi repository link offers Add to Yorin server', async () => {
    await open('running', 'https://anime.example.org/aniyomi-extensions/index.min.json');
    expect(await screen.findByRole('button', { name: 'Add to Yorin server' })).toBeTruthy();
    expect(screen.getByText(/Aniyomi anime extension repository/)).toBeTruthy();
  });

  it('a Mihon index.pb link is added to the server (not Suwayomi) and lists its extensions', async () => {
    await open('running', 'https://manga.example.org/owner/extensions/raw/repo/index.pb');
    expect(await screen.findByText(/Mihon extension repository/)).toBeTruthy();
    await fireEvent.click(screen.getByRole('button', { name: 'Add to Yorin server' }));
    await listed();
    expect(nav.goto).not.toHaveBeenCalled();
  });

  it('a pasted mihon:// extension-store link adds the repository it names', async () => {
    const pb = 'https://manga.example.org/owner/extensions/raw/repo/index.pb';
    await open('running', `mihon://extension-store?url=${encodeURIComponent(pb)}`);
    await fireEvent.click(await screen.findByRole('button', { name: 'Add to Yorin server' }));
    await listed();
    expect(nav.goto).not.toHaveBeenCalled();
  });

  it('a raw folder holding only index.pb is read in the core and added as a Mihon repository', async () => {
    const pb = 'https://raw.githubusercontent.com/owner/extensions/repo/index.pb';
    const peek = vi
      .spyOn(mediaApi, 'mihonStorePeek')
      .mockImplementation(async (u: string) => (u === pb ? { name: 'Example Store', count: 3 } : null));
    await open('running', 'https://raw.githubusercontent.com/owner/extensions/repo');
    expect(
      await screen.findByText(/Example Store \(3 extensions\), a Mihon extension repository/),
    ).toBeTruthy();
    await fireEvent.click(screen.getByRole('button', { name: 'Add to Yorin server' }));
    await listed();
    expect(nav.goto).not.toHaveBeenCalled();
    peek.mockRestore();
  });

  it('a Mihon link with the server off offers to turn it on', async () => {
    await open('off', 'https://manga.example.org/owner/extensions/raw/repo/index.pb');
    expect(await screen.findByRole('button', { name: 'Turn on Yorin server' })).toBeTruthy();
  });
});
