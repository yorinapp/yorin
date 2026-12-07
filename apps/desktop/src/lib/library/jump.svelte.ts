/**
 * A sidebar category click, for the library to switch to (or, in the Sections layout, scroll to) that category.
 * The link's `?category=` alone isn't enough: clicking the same link again, or after picking another tab inside the
 * library, doesn't change the URL, so nothing happened.
 */
export const libraryJump = $state({ key: '', tick: 0 });

export function jumpToCategory(key: string) {
  libraryJump.key = key;
  libraryJump.tick++;
}
