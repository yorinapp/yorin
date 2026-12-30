import { goto } from '$app/navigation';
import { api } from '$lib/api';
import type { MenuItem } from '$lib/ds/components/contextmenu.svelte';
import { openDiscover } from '$lib/tracking/open';
import { ui } from '$lib/stores/ui.svelte';
import { confidentMatch, lastAction, rememberAction } from './logic';
import type { RecommendedItem } from './types';

export interface RecContext {
  kind: 'manga' | 'anime';
  /** The series' own source, when it has one: the main action opens it there. */
  source: { id: string; name: string } | null;
}

/**
 * The small menu on a recommendation (approved: a menu, not a sheet): Open in <source>, Search all sources, then
 * View on each provider that recommends it. The last choice is remembered per mode and marked with Enter.
 */
export function recommendationMenu(item: RecommendedItem, ctx: RecContext): MenuItem[] {
  const last = lastAction(ctx.kind);
  const items: MenuItem[] = [];
  if (ctx.source) {
    const source = ctx.source;
    items.push({
      label: `Open in ${source.name}`,
      icon: 'external',
      shortcut: last === 'open' ? '↵' : undefined,
      run: () => {
        rememberAction(ctx.kind, 'open');
        void goto(`/sources/${source.id}?q=${encodeURIComponent(item.title)}`);
      },
    });
  }
  items.push({
    label: 'Search all sources',
    icon: 'search',
    shortcut: last === 'search' || !ctx.source ? '↵' : undefined,
    run: () => {
      rememberAction(ctx.kind, 'search');
      openDiscover({
        title: item.title,
        englishTitle: null,
        cover: item.cover,
        year: null,
        caption: null,
        summary: null,
        kind: ctx.kind,
        card: null,
        query: item.title,
        url: '',
        because: null,
      });
    },
  });
  items.push({
    label: 'Add to library',
    icon: 'plus',
    disabled: item.inLibrary,
    run: () => void addRecommendation(item, ctx),
  });
  if (item.links.length) items.push({ separator: true });
  for (const l of item.links) {
    items.push({ label: `View on ${l.name}`, icon: 'globe', run: () => void api.openExternal(l.url) });
  }
  return items;
}

/** Searches the series' source and adds the title when there is a single confident match, else opens the search. */
async function addRecommendation(item: RecommendedItem, ctx: RecContext) {
  try {
    if (ctx.source && ctx.kind === 'manga') {
      const page = await api.search(ctx.source.id, 1, item.title, null);
      const hit = confidentMatch(item.title, page.mangas);
      if (hit) {
        if (!hit.inLibrary) await api.setFavorite(hit.id, true, []);
        ui.toast({ title: 'Added to your library', detail: hit.title, tone: 'success' });
        return;
      }
    }
  } catch {
    // Falls through to the search.
  }
  openDiscover({
    title: item.title,
    englishTitle: null,
    cover: item.cover,
    year: null,
    caption: null,
    summary: null,
    kind: ctx.kind,
    card: null,
    query: item.title,
    url: '',
    because: null,
  });
}
