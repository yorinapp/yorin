import { isTauri } from '$lib/platform';
import { settings } from '$lib/settings/settings.svelte';
import { isVisible, langCode, opens, shownGroups, type LangSource, type ShownGroup } from './languageGroups';

/** The language each group was last opened in, by group key; this computer only. */
const LAST = 'yorin.sources.groupLanguage';
/** Where the chosen languages were kept before they became a setting. */
const OLD = 'yorin.sources.languages';

function stored(key: string): unknown {
  try {
    return JSON.parse(localStorage.getItem(key) ?? 'null');
  } catch {
    return null; // storage off
  }
}

/**
 * The Source languages: the `sourceLanguages` setting (synced with the phones as `source_languages`, and in the
 * account's `langs` setup row, `docs/setup-sync.md`), English until you choose.
 */
class SourceLanguages {
  #last = $state<Record<string, string>>((stored(LAST) as Record<string, string> | null) ?? {});

  /** As synced, in order; a phone's list may hold `all`. */
  get #list(): string[] {
    const v = settings.value.sourceLanguages;
    return v?.length ? v : ['en'];
  }

  /** Your languages, in your order (`all` always shows and isn't one). */
  get value(): string[] {
    return this.#list.filter((l) => langCode(l) !== 'all');
  }

  get showEvery() {
    return settings.value.showEveryLanguage;
  }

  setShowEvery(on: boolean) {
    settings.set('showEveryLanguage', on);
  }

  shows(lang: string) {
    return isVisible(lang, this.value, this.showEvery);
  }

  /** One group per source, hidden languages left out (`languageGroups.ts`). */
  group<T extends LangSource>(sources: T[]): ShownGroup<T>[] {
    return shownGroups(sources, this.value, this.showEvery);
  }

  /** The language a group opens in. */
  open<T extends LangSource>(group: ShownGroup<T>): T {
    return opens(group.visible, this.#last[group.key])!;
  }

  last = (key: string) => this.#last[key];

  remember(key: string, lang: string) {
    if (this.#last[key] === lang) return;
    this.#last = { ...this.#last, [key]: lang };
    try {
      localStorage.setItem(LAST, JSON.stringify(this.#last));
    } catch {
      /* lasts this visit */
    }
  }

  has(code: string) {
    return this.value.some((l) => langCode(l) === langCode(code));
  }

  toggle(code: string) {
    const next = this.has(code)
      ? this.#list.filter((l) => langCode(l) !== langCode(code))
      : [...this.#list, code];
    // Never none: the list would be empty.
    if (next.some((l) => langCode(l) !== 'all')) settings.set('sourceLanguages', next);
  }
}

export const sourceLanguages = new SourceLanguages();

// A choice made before the setting held it (this window's storage, or the account's copy in the core) moves over once.
if (typeof window !== 'undefined') {
  $effect.root(() => {
    let done = false;
    $effect(() => {
      if (done || !settings.loaded) return;
      done = true;
      if (settings.value.sourceLanguages.length) return;
      void (async () => {
        let codes = stored(OLD) as string[] | null;
        if (isTauri) {
          const { commands } = await import('$lib/ipc/bindings');
          const theirs = await commands.setupLanguages().catch(() => []);
          if (theirs.length) codes = theirs;
        }
        if (Array.isArray(codes) && codes.length && !settings.value.sourceLanguages.length)
          settings.set('sourceLanguages', codes);
      })();
    });
  });
}
