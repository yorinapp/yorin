/** What a source's browse, search or latest list shows when the load did not throw (resilience contract `listState`). */
export type ListAction = 'retry' | 'openInWebView';
export type ListState = {
  state: 'results' | 'emptyFirstPage' | 'empty' | 'endOfList';
  actions: ListAction[];
  hint?: 'source.empty.checkInWebView';
};

export const EMPTY_HINT = 'No results. Check the site in WebView; if it works there, report the source.';

export function listState(page: number, itemCount: number, hasSite: boolean): ListState {
  if (itemCount > 0) return { state: 'results', actions: [] };
  if (page > 1) return { state: 'endOfList', actions: [] };
  if (hasSite)
    return {
      state: 'emptyFirstPage',
      actions: ['retry', 'openInWebView'],
      hint: 'source.empty.checkInWebView',
    };
  return { state: 'empty', actions: ['retry'] };
}
