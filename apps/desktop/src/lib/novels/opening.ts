import type { NovelKind } from './api';

/**
 * The chapter opening the reader draws: a small kicker ("Chapter 5") over the title. Only chapters with a number
 * (web and light novels) get one; "Chapter 5: The Stair" and "5. The Stair" become kicker "Chapter 5" and title
 * "The Stair". A book's chapters keep the title as the book wrote it (it opens with its own heading).
 */
export function chapterOpening(
  name: string,
  number: number | null,
  kind: NovelKind,
): { kicker: string; title: string } {
  if (kind === 'book' || number == null || !Number.isFinite(number)) return { kicker: '', title: name };
  const n = String(number);
  const stripped = name
    .replace(
      new RegExp(
        `^\\s*(?:chapter|ch\\.?|episode|ep\\.?)\\s*${n.replace('.', '\\.')}\\b\\s*[:.\\-–—]?\\s*`,
        'i',
      ),
      '',
    )
    .replace(new RegExp(`^\\s*${n.replace('.', '\\.')}\\s*[:.\\-–—]\\s+`), '')
    .trim();
  return { kicker: `Chapter ${n}`, title: stripped || name };
}
