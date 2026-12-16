import { fireEvent, render, screen, waitFor } from '@testing-library/svelte';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import type { YorinServerApi } from './types';

const REPO = 'https://cs.example.org/repo.json';
const nav = vi.hoisted(() => ({ goto: vi.fn(async () => {}) }));
vi.mock('$app/navigation', () => ({ goto: nav.goto }));
vi.mock('$app/state', () => ({
  page: {
    url: new URL(
      'http://localhost/yorin-server/repo?family=cloudstream&url=https%3A%2F%2Fcs.example.org%2Frepo.json',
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

describe('Server repository page', () => {
  beforeEach(() => {
    document.body.innerHTML = '';
    nav.goto.mockClear();
  });

  it('lists updates, installed and available extensions', async () => {
    await open('running');
    expect(await screen.findByText('Example CloudStream repository')).toBeTruthy();
    expect(screen.getByText('Updates')).toBeTruthy();
    expect(screen.getByText('Available')).toBeTruthy();
    expect(screen.getByRole('button', { name: 'Update' })).toBeTruthy();
    expect(screen.getAllByRole('button', { name: 'Install' })).toHaveLength(2);
    expect(screen.getByText('Not working')).toBeTruthy();
  });

  it('Install goes through the server, then the list is read again', async () => {
    await open('running');
    const ext = vi.spyOn(holder.api, 'extension');
    const [install] = await screen.findAllByRole('button', { name: 'Install' });
    await fireEvent.click(install!);
    await waitFor(() => expect(ext).toHaveBeenCalledWith('install', 'cloudstream', REPO, 'OtherProvider'));
    await waitFor(() => expect(screen.getAllByRole('button', { name: 'Install' })).toHaveLength(1));
  });

  it('Remove asks the server and the extension goes back to Available', async () => {
    await open('running');
    const ext = vi.spyOn(holder.api, 'extension');
    await fireEvent.click(await screen.findByRole('button', { name: 'Remove from the server' }));
    await waitFor(() => expect(ext).toHaveBeenCalledWith('remove', 'cloudstream', REPO, 'ExampleProvider'));
    await waitFor(() => expect(screen.queryByText('Installed')).toBeNull());
  });

  it('with the server off it says Paused and offers to turn it on', async () => {
    await open('off');
    expect(await screen.findByText('Paused')).toBeTruthy();
    await fireEvent.click(screen.getByRole('button', { name: 'Turn on Yorin server' }));
    expect(nav.goto).toHaveBeenCalledWith('/settings/server');
  });

  it('a failing server shows the reason and Try again', async () => {
    holder.api = createMockYorinServerApi('running');
    holder.api.repo = async () => {
      throw new Error('The server is gone');
    };
    yorinServer.view = await holder.api.status();
    render(Page);
    expect(await screen.findByText('The server is gone')).toBeTruthy();
    expect(screen.getByRole('button', { name: 'Try again' })).toBeTruthy();
  });
});
