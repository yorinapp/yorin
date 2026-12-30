/** The shapes of `suggestions_source` and `suggestions_recommended` (`src-tauri/src/tracking/suggestions.rs`). */
export interface SourceSuggestion {
  id: number;
  title: string;
  cover: string | null;
  inLibrary: boolean;
}

export interface SourceRow {
  /** False for Local titles and sources that can't search: the row is not shown. */
  supported: boolean;
  sourceName: string;
  items: SourceSuggestion[];
}

export type ProviderKey = 'anilist' | 'mangaupdates' | 'myanimelist';

export interface ProviderLink {
  provider: ProviderKey;
  name: string;
  url: string;
}

export interface RecommendedItem {
  title: string;
  cover: string | null;
  providers: ProviderKey[];
  links: ProviderLink[];
  inLibrary: boolean;
}

export interface RecommendedRow {
  items: RecommendedItem[];
  /** Display names of the providers that did not answer. */
  failed: string[];
}
