import type { ModeId } from '$lib/ds/tokens/tokens.ts';
import { loadView, saveView } from '$lib/novels/library';
import { setLibraryPrefs } from '$lib/manga/stores.svelte';
import { setVideoPrefs } from '$lib/media/library-prefs.svelte';

/** "See all" on Recently added: the mode's library, newest additions first (its sort is set, the page opens next). */
export function showAllRecent(mode: ModeId) {
  if (mode === 'manga') setLibraryPrefs({ sort: 'dateAdded', ascending: false });
  else if (mode === 'novels')
    saveView({ ...loadView(), sort: 'dateAdded', ascending: false, category: 'all' });
  else setVideoPrefs(mode, { sort: 'added', reverse: false, status: 'all', category: 'all' });
}
