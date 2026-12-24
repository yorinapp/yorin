/** What one library update covers: manga, novels, anime, or movies & TV (each keeps its own last run). */
export type UpdateScope = 'manga' | 'anime' | 'movies' | 'novels';

export type UpdateReason = 'noResponse' | 'network' | 'notFound' | 'sourceMissing' | 'other';
export type UpdateLibrary = 'manga' | 'media' | 'novel';

/** One title the last update could not update (`yorin_db::update_errors`). */
export interface UpdateError {
  library: UpdateLibrary;
  id: number;
  title: string;
  coverUrl: string | null;
  sourceName: string;
  reason: UpdateReason;
  /** The error's own text. */
  message: string;
  /** When it failed (ms). */
  at: number;
}

export interface UpdateErrors {
  /** When the last update finished (ms); null when it never ran. */
  finishedAt: number | null;
  items: UpdateError[];
}

export interface UpdateTarget {
  library: UpdateLibrary;
  id: number;
}

export interface UpdateErrorsApi {
  list(scope: UpdateScope): Promise<UpdateErrors>;
  /** An anime or movies & TV update starts (the manga one starts with the library update itself). */
  begin(scope: UpdateScope): Promise<void>;
  finish(scope: UpdateScope): Promise<void>;
  /** Updates one media title as part of the scope's update; a failure is noted for the screen. */
  updateMedia(scope: UpdateScope, id: number): Promise<number>;
  retry(scope: UpdateScope, targets: UpdateTarget[]): Promise<UpdateErrors>;
  /** Called when a scope's list changed (an update finished, a retry ended). */
  onChanged(listener: (scope: UpdateScope) => void): Promise<() => void>;
}
