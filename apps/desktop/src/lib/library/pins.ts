// Pinned library titles and media category sections (`contracts/fixtures/library/README.md`). The pure rules,
// tested against `contracts/fixtures/library/cases.json` like iOS `LibraryPins` and Android `LibraryPins`; the data
// comes from the library entries' `pinnedAt` and the media categories' `section` (yorin-db `library_pins`).

/** A stored or received pin time: negatives count as not pinned (0). */
export function pinnedAt(raw: number | null | undefined): number {
  return raw && raw > 0 ? raw : 0;
}

/**
 * `items` in the order the library's active sort and filters produced, with pinned titles first: most recently
 * pinned first, equal pin times in their active order. Unpinned titles keep their order.
 */
export function pinnedFirst<T>(items: readonly T[], pin: (item: T) => number | null | undefined): T[] {
  const pinned: { index: number; at: number; item: T }[] = [];
  const rest: T[] = [];
  items.forEach((item, index) => {
    const at = pinnedAt(pin(item));
    if (at > 0) pinned.push({ index, at, item });
    else rest.push(item);
  });
  if (pinned.length === 0) return [...items];
  pinned.sort((a, b) => (a.at !== b.at ? b.at - a.at : a.index - b.index));
  return [...pinned.map((p) => p.item), ...rest];
}

export type MediaSection = 'anime' | 'movies';

/** A media category's section: exactly `anime` or `movies`; anything else is shared (`null`). */
export function section(raw: string | null | undefined): MediaSection | null {
  return raw === 'anime' || raw === 'movies' ? raw : null;
}

/** The categories one library shows, in their order: its own and the shared ones. */
export function categoriesIn<T extends { section?: string | null }>(
  categories: readonly T[],
  library: MediaSection,
): T[] {
  return categories.filter((c) => {
    const own = section(c.section);
    return own === null || own === library;
  });
}

/**
 * What the pin action does for a selection: unpin when every one of them is pinned, else pin (the menu says
 * "Unpin" or "Pin to top" to match).
 */
export function pinsSelection<T>(items: readonly T[], pin: (item: T) => number | null | undefined): boolean {
  return items.length === 0 || !items.every((i) => pinnedAt(pin(i)) > 0);
}

export const pinLabel = (pin: boolean) => (pin ? 'Pin to top' : 'Unpin');
