import { fireEvent, render, screen, waitFor } from '@testing-library/svelte';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import type { YorinServerApi } from './types';

// The screen talks to whatever API `./index` exports: here a mock per scenario.
const holder = vi.hoisted(() => ({ api: null as unknown as YorinServerApi }));
vi.mock('./index', () => ({
  yorinServerApi: new Proxy({}, { get: (_t, k) => (holder.api as never)[k] }),
}));
vi.mock('$lib/stores/ui.svelte', () => ({ ui: { toast: vi.fn() } }));

import { createMockYorinServerApi } from './mock';
import YorinServerSettings from './YorinServerSettings.svelte';
import { yorinServer } from './store.svelte';

async function open(scenario: string) {
  holder.api = createMockYorinServerApi(scenario);
  yorinServer.view = null;
  yorinServer.error = null;
  render(YorinServerSettings);
  await waitFor(() => expect(yorinServer.view).not.toBeNull());
}

describe('Settings › Yorin server', () => {
  beforeEach(() => {
    document.body.innerHTML = '';
  });

  it('off: says what it is and offers one download', async () => {
    await open('off');
    expect(await screen.findByText('Use extensions Yorin can’t run by itself')).toBeTruthy();
    expect(screen.getByRole('switch', { name: 'Yorin server' }).getAttribute('aria-checked')).toBe('false');
    // Mihon and Aniyomi run on the server's own host; Suwayomi is the optional extra download.
    const go = screen.getByRole('button', { name: /Turn on and download \(about 30 MB\)/ });
    expect(go).toBeTruthy();
    const boxes = screen.getAllByRole('checkbox') as HTMLInputElement[];
    expect(boxes.map((b) => b.checked)).toEqual([true, false]);
    await fireEvent.click(boxes[1]!);
    expect(screen.getByRole('button', { name: /Turn on and download \(about 210 MB\)/ })).toBeTruthy();
    await fireEvent.click(boxes[0]!);
    expect(screen.getByRole('button', { name: /Turn on and download \(about 210 MB\)/ })).toBeTruthy();
  });

  it('turning it on downloads, starts and shows the engines', async () => {
    await open('off');
    await fireEvent.click(screen.getByRole('button', { name: /Turn on and download/ }));
    expect(await screen.findByText(/Downloading the Yorin server/)).toBeTruthy();
    expect(await screen.findByText('Running · port 4610', {}, { timeout: 6000 })).toBeTruthy();
    expect(screen.getByText('Suwayomi')).toBeTruthy();
    expect(screen.getByText('CloudStream extensions')).toBeTruthy();
    expect(screen.getByRole('radio', { name: /This computer only/ }).getAttribute('aria-checked')).toBe(
      'true',
    );
    // Nothing is shown to other devices while it is for this computer only.
    expect(screen.queryByRole('img', { name: /QR code/ })).toBeNull();
  }, 10000);

  it('running and shared: address, copy, access key and the QR code', async () => {
    await open('shared');
    expect(await screen.findByText('Running · port 4610')).toBeTruthy();
    expect(screen.getByText('http://192.168.1.20:4610')).toBeTruthy();
    expect(screen.getByRole('button', { name: 'Copy' })).toBeTruthy();
    expect(screen.getByRole('img', { name: /QR code/ })).toBeTruthy();
    expect(screen.getByText('7Q4M-K2XP')).toBeTruthy();
    expect(screen.getByText(/only show it to your own devices/)).toBeTruthy();
    expect(screen.getByRole('button', { name: 'Reset access key' })).toBeTruthy();
    expect(screen.getByRole('button', { name: 'Change port' })).toBeTruthy();
  });

  it('the radio group moves with the arrow keys and shares on the network', async () => {
    await open('running');
    const group = await screen.findByRole('radiogroup', { name: 'Who can connect' });
    await fireEvent.keyDown(group, { key: 'ArrowDown' });
    await waitFor(() =>
      expect(screen.getByRole('radio', { name: /Share on my network/ }).getAttribute('aria-checked')).toBe(
        'true',
      ),
    );
    expect(await screen.findByRole('img', { name: /QR code/ }, { timeout: 4000 })).toBeTruthy();
  }, 10000);

  it('resetting the access key asks first', async () => {
    await open('shared');
    await fireEvent.click(await screen.findByRole('button', { name: 'Reset access key' }));
    expect(screen.getByText(/Devices paired before stop working/)).toBeTruthy();
    await fireEvent.click(screen.getByRole('button', { name: 'Make a new key' }));
    await waitFor(() => expect(screen.queryByRole('alertdialog')).toBeNull());
  });

  it('failed: the reason, Retry, Change port and the last lines of the log', async () => {
    await open('failed');
    expect(await screen.findByText('The Yorin server couldn’t start')).toBeTruthy();
    expect(
      screen.getByText('Port 4610 is used by another app. Pick another port or close that app.'),
    ).toBeTruthy();
    expect(screen.getByRole('button', { name: 'Retry' })).toBeTruthy();
    expect(screen.getByRole('button', { name: 'Show full log' })).toBeTruthy();
    expect(screen.getByText(/Error: address already in use \(port 4610\)/)).toBeTruthy();
    expect(screen.getAllByText('Stopped').length).toBeGreaterThanOrEqual(1);
    expect(screen.getByText(/show as Paused/)).toBeTruthy();

    // Another port fixes it.
    await fireEvent.click(screen.getByRole('button', { name: 'Change port' }));
    const field = screen.getByLabelText('Port') as HTMLInputElement;
    await fireEvent.input(field, { target: { value: '4611' } });
    await fireEvent.click(screen.getByRole('button', { name: 'Save' }));
    expect(await screen.findByText(/Starting…|Running · port 4611/, {}, { timeout: 4000 })).toBeTruthy();
  }, 10000);

  it('a port outside 1024 to 65535 can not be saved', async () => {
    await open('failed');
    await fireEvent.click(await screen.findByRole('button', { name: 'Change port' }));
    await fireEvent.input(screen.getByLabelText('Port'), { target: { value: '80' } });
    expect((screen.getByRole('button', { name: 'Save' }) as HTMLButtonElement).disabled).toBe(true);
  });
});
