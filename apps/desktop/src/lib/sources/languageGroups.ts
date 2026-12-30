/**
 * One row per source, whatever its languages (`contracts/fixtures/sources/language-groups.json`, the same rules on
 * every app; iOS `SourceLanguageGroups`). Mihon and Aniyomi APKs group by package, everything else by repository and
 * the name without its language suffix. The Source languages setting filters every kind; a source opens in the
 * language you last used, else the first of yours it has. All pure.
 */

export interface LangSource {
  id: string;
  name: string;
  lang: string;
  /** The repository it came from; empty when unknown. */
  repo?: string | null;
  /** The extension package, for Mihon and Aniyomi APKs only. */
  pkg?: string | null;
}

export interface SourceGroup<T extends LangSource = LangSource> {
  /** Stable across launches: pinning and the remembered language use it. */
  key: string;
  name: string;
  /** Every language the source has, in input order. */
  all: T[];
}

/** A group as the settings show it. */
export interface ShownGroup<T extends LangSource = LangSource> extends SourceGroup<T> {
  /** The languages that show, in menu order; never empty. */
  visible: T[];
}

/** Trimmed, lowercased, `_` as `-`; empty and `multi` are `all`. */
export function langCode(lang: string): string {
  const c = (lang ?? '').trim().toLowerCase().replaceAll('_', '-');
  return c === '' || c === 'multi' ? 'all' : c;
}

/** The names a repository may write as a source's language suffix. */
export const LANGUAGE_NAMES: Record<string, string[]> = {
  ar: ['arabic', 'العربية'],
  de: ['german', 'deutsch'],
  en: ['english'],
  es: ['spanish', 'español'],
  'es-419': ['latin american spanish', 'español latinoamérica'],
  fr: ['french', 'français'],
  id: ['indonesian', 'bahasa indonesia'],
  it: ['italian', 'italiano'],
  ja: ['japanese', '日本語'],
  ko: ['korean', '한국어'],
  pl: ['polish', 'polski'],
  pt: ['portuguese', 'português'],
  'pt-br': ['portuguese (brazil)', 'português (brasil)'],
  ru: ['russian', 'русский'],
  th: ['thai', 'ไทย'],
  tr: ['turkish', 'türkçe'],
  vi: ['vietnamese', 'tiếng việt'],
  zh: ['chinese', '中文'],
  'zh-hans': ['chinese (simplified)', '简体中文'],
  'zh-hant': ['chinese (traditional)', '繁體中文'],
};

/** The name without one trailing `(x)` or `[x]` that says the source's own language. */
export function stripLanguage(name: string, lang: string): string {
  const trimmed = name.trim();
  const m = /^(.*)(?:\(([^()[\]]*)\)|\[([^()[\]]*)\])$/.exec(trimmed);
  const written = (m?.[2] ?? m?.[3] ?? '').trim().toLowerCase();
  if (!m || !written) return trimmed;
  const own = langCode(lang);
  const codes = [own, own.split('-')[0]!];
  const says =
    codes.includes(langCode(written)) ||
    codes.some((c) => LANGUAGE_NAMES[c]?.includes(written)) ||
    (own === 'all' && written === 'multi');
  const rest = m[1]!.trim();
  return says && rest ? rest : trimmed;
}

/** The same source in different languages, in input order. A group holds a language once. */
export function groupSources<T extends LangSource>(sources: T[]): SourceGroup<T>[] {
  const groups = new Map<string, SourceGroup<T>>();
  const seen = new Map<string, number>();
  for (const s of sources) {
    const name = stripLanguage(s.name, s.lang);
    const key = s.pkg ? `pkg:${s.pkg}` : `name:${s.repo ?? ''}:${name.toLowerCase()}`;
    // The k-th source of one language under a key goes to the key's k-th group.
    const language = `${key}\0${langCode(s.lang)}`;
    const turn = (seen.get(language) ?? 0) + 1;
    seen.set(language, turn);
    const id = turn === 1 ? key : `${key}#${turn}`;
    const group = groups.get(id);
    if (group) group.all.push(s);
    else groups.set(id, { key: id, name, all: [s] });
  }
  return [...groups.values()];
}

/** `all` always shows, and no chosen languages means no filter. */
export function isVisible(lang: string, languages: string[], showEvery = false): boolean {
  const c = langCode(lang);
  return showEvery || !languages.length || c === 'all' || languages.some((l) => langCode(l) === c);
}

/** The sources that show, in menu order: your languages in your order, then `all`, then the rest by code. */
export function visibleSources<T extends { lang: string }>(
  sources: T[],
  languages: string[],
  showEvery = false,
): T[] {
  const rank = [...new Set(languages.map(langCode))].filter((l) => l !== 'all').concat('all');
  const at = (s: T) => {
    const i = rank.indexOf(langCode(s.lang));
    return i < 0 ? rank.length : i;
  };
  return sources
    .filter((s) => isVisible(s.lang, languages, showEvery))
    .sort((a, b) => {
      const [x, y] = [langCode(a.lang), langCode(b.lang)];
      return at(a) - at(b) || (x < y ? -1 : x > y ? 1 : 0);
    });
}

/** The groups that show something. */
export function shownGroups<T extends LangSource>(
  sources: T[],
  languages: string[],
  showEvery = false,
): ShownGroup<T>[] {
  return groupSources(sources)
    .map((g) => ({ ...g, visible: visibleSources(g.all, languages, showEvery) }))
    .filter((g) => g.visible.length);
}

/** The source a row opens: the language used last for this group, else the first in menu order. */
export function opens<T extends { lang: string }>(visible: T[], lastUsed?: string | null): T | undefined {
  const last = lastUsed ? langCode(lastUsed) : null;
  return visible.find((s) => langCode(s.lang) === last) ?? visible[0];
}

/** A row's detail: the one visible language's name, else "N languages". */
export function rowDetail(visible: { lang: string }[], label: (code: string) => string): string {
  return visible.length === 1 ? label(visible[0]!.lang) : `${visible.length} languages`;
}

/** The pick list names up to two languages ("English, Japanese") and counts more ("12 languages"). */
export function pickDetail(langs: string[], label: (code: string) => string): string {
  const codes = [...new Set(langs.map(langCode))];
  return codes.length <= 2 ? codes.map(label).join(', ') : `${codes.length} languages`;
}
