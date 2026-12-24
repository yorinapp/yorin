import type { MenuItem } from '$lib/ds/components/contextmenu.svelte';

/** The Library menu entry: "Update errors (N)" (just "Update errors" when the last update had none). */
export const updateErrorLabel = (count: number): string =>
  count > 0 ? `Update errors (${count})` : 'Update errors';

export const updateErrorItem = (count: number, run: () => void): MenuItem => ({
  label: updateErrorLabel(count),
  icon: 'alert',
  run,
});
