import { fireEvent, render, screen, waitFor } from '@testing-library/svelte';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import type { YorinServerApi } from './types';

const REPO = 'https://manga.example.org/index.pb';
const nav = vi.hoisted(() => ({ goto: vi.fn(async () => {}) }));
vi.mock('$app/navigation', () => ({ goto: nav.goto }));
vi.mock('$app/state', () => ({
  page: {
    url: new URL(
      'http://localhost/yorin-server/repo?family=mihon&url=https%3A%2F%2Fmanga.example.org%2Findex.pb',
    ),
  },
}));
vi.mock('$lib/stores/ui.svelte', () => ({ ui: { toast: vi.fn() } }));

const holder = vi.hoisted(() => ({ api: null as unknown as YorinServerApi }));
vi.mock('$lib/yorinserver', () => ({
  yorinServerApi: new Proxy({}, { get: (_t, k) => (holder.api as never)[k] }),
}));

import { createMockYorinServerApi } from './mock';
import { yorinServer } from './store.svelte';
import Page from '../../routes/(app)/yorin-server/repo/+page.svelte';

Object.defineProperty(window, 'matchMedia', {
  value: () => ({ matches: true, addEventListener() {}, removeEventListener() {} }),
});

async function open(scenario: 'off' | 'running') {
  holder.api = createMockYorinServerApi(scenario);
  yorinServer.view = await holder.api.status();
  render(Page);
}

describe('Mihon repository page', () => {
  beforeEach(() => {
    document.body.innerHTML = '';
    nav.goto.mockClear();
  });

  it('lists Updates, Installed and Available, with Not supported on a library the server cannot run', async () => {
    await open('running');
    expect(await screen.findByText('Example manga repository')).toBeTruthy();
    expect(screen.getByText('Mihon · Yorin server')).toBeTruthy();
    expect(screen.getByText('Updates')).toBeTruthy();
    expect(screen.getByText('Available')).toBeTruthy();
    expect(screen.getByRole('button', { name: 'Update' })).toBeTruthy();
    expect(screen.getByText('Not supported')).toBeTruthy();
    // The unsupported one has no Install; only "Example Reader" does.
    expect(screen.getAllByRole('button', { name: 'Install' })).toHaveLength(1);
    expect(screen.getByText(/their sources show up in Browse › Manga/)).toBeTruthy();
  });

  it('Install goes through the server as a Mihon extension', async () => {
    await open('running');
    const ext = vi.spyOn(holder.api, 'extension');
    const install = await screen.findByRole('button', { name: 'Install' });
    await fireEvent.click(install);
    await waitFor(() =>
      expect(ext).toHaveBeenCalledWith('install', 'mihon', REPO, 'eu.example.extension.en.two'),
    );
  });

  it('is Paused while the server is off', async () => {
    await open('off');
    expect(await screen.findByText('Paused')).toBeTruthy();
  });
});
