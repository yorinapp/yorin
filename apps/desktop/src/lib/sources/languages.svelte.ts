import { isTauri } from '$lib/platform';

/**
 * The languages Get more and the big-repo view open first. Kept here, and (in the app) mirrored to the core, which
 * carries them in setup sync (`langs`, docs/setup-sync.md): a change made here goes there, and a list that arrives
 * from the account (the `setup-languages` event) replaces this one.
 */
const KEY = 'yorin.sources.languages';

function load(): string[] {
  try {
    const v = JSON.parse(localStorage.getItem(KEY) ?? 'null');
    if (Array.isArray(v) && v.every((x) => typeof x === 'string') && v.length) return v;
  } catch {
    /* storage off */
  }
  return ['en'];
}

class SourceLanguages {
  value = $state<string[]>(load());

  has(code: string) {
    return this.value.some((l) => l.toLowerCase() === code.toLowerCase());
  }

  /** Takes a list from the core (the account's), without sending it back. */
  adopt(codes: string[]) {
    if (!codes.length || codes.join() === this.value.join()) return;
    this.value = codes;
    this.#store();
  }

  #store() {
    try {
      localStorage.setItem(KEY, JSON.stringify(this.value));
    } catch {
      /* lasts this visit */
    }
  }

  toggle(code: string) {
    const on = this.has(code);
    const next = on
      ? this.value.filter((l) => l.toLowerCase() !== code.toLowerCase())
      : [...this.value, code];
    this.value = next.length ? next : this.value; // never none: the list would be empty
    this.#store();
    if (isTauri) void import('$lib/ipc/bindings').then((m) => m.commands.setupLanguages([...this.value]));
  }
}

export const sourceLanguages = new SourceLanguages();

if (isTauri) {
  // The core's list (the account's, once applied) wins over this window's default.
  void Promise.all([import('$lib/ipc/bindings'), import('@tauri-apps/api/event')])
    .then(async ([{ commands }, { listen }]) => {
      const theirs = await commands.setupLanguages(null);
      // Chosen here before the core kept them: hand them over once.
      if (!theirs.length && localStorage.getItem(KEY))
        await commands.setupLanguages([...sourceLanguages.value]);
      sourceLanguages.adopt(theirs);
      await listen<string[]>('setup-languages', (e) => sourceLanguages.adopt(e.payload));
    })
    .catch(() => {});
}
