// The keyboard side of "Pin to top" (Mod+P): which titles the shortcut acts on. Cards carry `data-entry-id`.

/** The card with keyboard focus, else the one under the pointer. */
export function entryUnderFocus(doc: Document = document): number | null {
  const focused = (doc.activeElement as HTMLElement | null)?.closest?.('[data-entry-id]');
  const el = focused ?? doc.querySelector('[data-entry-id]:hover');
  const raw = el?.getAttribute('data-entry-id');
  const id = raw === null || raw === undefined ? NaN : Number(raw);
  return Number.isFinite(id) ? id : null;
}

/** What Mod+P acts on: the selection, else the card in focus or under the pointer. */
export function pinTargets(selected: readonly number[], doc: Document = document): number[] {
  if (selected.length) return [...selected];
  const id = entryUnderFocus(doc);
  return id === null ? [] : [id];
}
