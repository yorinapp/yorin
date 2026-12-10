/**
 * Which real screenshot the "See it on your device" showcase shows for a section, device and screen.
 *
 * Captures are named `<platform>-<screen>-<section>` (src/lib/shots.json, built by `pnpm shots`):
 *   platform: ios | android | tv | desktop      (Mac, Windows and Linux are one `desktop` app)
 *   screen:   library | browse | title | read   (read = the reader or the player)
 *   section:  manga | anime | movies | novels
 * e.g. `ios-library-manga`, `desktop-read-novels`, `tv-browse-anime`. A capture that does not exist yet is replaced by
 * the closest one that does (see `resolveShot`), so adding a capture needs no code change: add it to
 * `scripts/gen-shots.mjs`, run `pnpm shots`, and it appears under its name.
 */

export type Section = 'manga' | 'anime' | 'movies' | 'novels';
export type ShowDevice = 'iphone' | 'android' | 'tv' | 'desktop';
export type Screen = 'library' | 'browse' | 'title' | 'read';
export type Platform = 'ios' | 'android' | 'tv' | 'desktop';

export const sections: { id: Section; label: string }[] = [
  { id: 'manga', label: 'Manga' },
  { id: 'anime', label: 'Anime' },
  { id: 'movies', label: 'Movies & TV' },
  { id: 'novels', label: 'Books' },
];
export const screens: Screen[] = ['library', 'browse', 'title', 'read'];

export const platformOf: Record<ShowDevice, Platform> = {
  iphone: 'ios',
  android: 'android',
  tv: 'tv',
  desktop: 'desktop',
};

/** Existing captures under their older names, so they answer to the convention too. */
export const aliases: Record<string, string> = {
  'android-title-manga': 'android-manga',
  'android-title-movies': 'android-movie',
  'android-read-manga': 'android-reader-paged',
  'android-read-movies': 'android-player',
  'desktop-library-anime': 'desktop-home',
  'desktop-title-manga': 'desktop-manga',
  // The TV home shows every mode; anime and movies have their own library captures.
  'tv-library-manga': 'tv-home',
};

/** The other section that looks most alike (comics and books read; shows and films play). */
const sibling: Record<Section, Section[]> = {
  manga: ['novels'],
  novels: ['manga'],
  anime: ['movies'],
  movies: ['anime'],
};
const family: Record<Platform, Platform[]> = {
  ios: ['android'],
  android: ['ios'],
  tv: ['desktop', 'android'],
  desktop: ['android'],
};

export type Resolved = {
  name: string;
  /** The capture is the exact one asked for. */
  exact: boolean;
  /** The platform's own app has no capture at all yet, so another app's is shown. */
  borrowed: Platform | null;
};

/** Finds the best capture in `have` (the keys of shots.json), or null when there is none at all. */
export function resolveShot(
  have: ReadonlySet<string>,
  device: ShowDevice,
  section: Section,
  screen: Screen,
): Resolved | null {
  const plat = platformOf[device];
  const find = (p: string, scr: Screen, sec: Section): string | null => {
    const n = `${p}-${scr}-${sec}`;
    const a = aliases[n];
    return have.has(n) ? n : a && have.has(a) ? a : null;
  };
  const own = [plat];
  const order: [Screen, Section][] = [
    [screen, section],
    ...sibling[section].map((s): [Screen, Section] => [screen, s]),
    ...screens.filter((s) => s !== screen).map((s): [Screen, Section] => [s, section]),
    ...(['manga', 'anime', 'movies', 'novels'] as Section[])
      .filter((s) => s !== section && !sibling[section].includes(s))
      .map((s): [Screen, Section] => [screen, s]),
    ...screens.flatMap((s) =>
      (['manga', 'anime', 'movies', 'novels'] as Section[]).map((x): [Screen, Section] => [s, x]),
    ),
  ];
  for (const p of [[...own], ...family[plat].map((f) => (f === 'desktop' ? ['desktop'] : [f]))]) {
    const borrowed = p[0] === own[0] ? null : (p[p.length - 1] as Platform);
    for (const [scr, sec] of order) {
      for (const pp of p) {
        const n = find(pp, scr, sec);
        if (n) return { name: n, exact: !borrowed && scr === screen && sec === section, borrowed };
      }
    }
  }
  return null;
}
