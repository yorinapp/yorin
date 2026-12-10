import type { Series } from './queue';

/** The series picked in a source's migration list, handed to the batch screen. */
class BatchSelection {
  series = $state<Series[]>([]);

  set(series: Series[]) {
    this.series = series;
  }

  clear() {
    this.series = [];
  }
}

export const batchSelection = new BatchSelection();

export const migrateHref = (mangaId: number, quick = false) =>
  `/migrate/manga/${mangaId}${quick ? '?quick=1' : ''}`;
