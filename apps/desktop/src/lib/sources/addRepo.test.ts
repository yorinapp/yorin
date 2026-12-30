import { fireEvent, render, screen, waitFor } from '@testing-library/svelte';
import { beforeEach, describe, expect, it, vi } from 'vitest';

vi.mock('$app/navigation', () => ({ goto: vi.fn(async () => {}), replaceState: vi.fn() }));
vi.mock('$lib/stores/ui.svelte', () => ({ ui: { toast: vi.fn() } }));

import { api } from '$lib/api';
import { mediaApi } from '$lib/media';
import AddDialog from './AddDialog.svelte';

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

const BIG = 'https://big-repo.example/index.json';

describe('Add dialog: a repository before it is added', () => {
  beforeEach(() => {
    document.body.innerHTML = '';
    vi.spyOn(mediaApi, 'linkText').mockRejectedValue(new Error('no body'));
  });

  it('lists what it offers, and adds it only when asked, installing what was picked', async () => {
    const add = vi.spyOn(api, 'addRepo');
    const install = vi.spyOn(api, 'installExtension');
    render(AddDialog, { open: true, link: BIG, onchanged: vi.fn(), onbig: vi.fn() });
    await screen.findByText('PICK WHAT TO INSTALL', undefined, { timeout: 5000 });
    expect(add).not.toHaveBeenCalled();
    await fireEvent.click(screen.getAllByRole('checkbox')[0]!);
    await fireEvent.click(screen.getByRole('button', { name: /Add repo and install 1/ }));
    await waitFor(() => expect(install).toHaveBeenCalledTimes(1), { timeout: 5000 });
    expect(add).toHaveBeenCalledWith(BIG);
  });
});
