/**
 * Bookmarks (with a location in a chapter), highlights and notes. The store is a small interface so the database
 * (`novel_annotation`, `docs/NOVELS_PLAN.md` "Annotations") can replace the in-memory one without touching the
 * reader: list, add, update and remove, per novel. A highlight's `locator` carries its end point (`locator.end`).
 */
import { commands, type NovelAnnotation } from '$lib/ipc/bindings';
import { isTauri } from '$lib/platform';
import type { ReaderLocator } from './frame';

export type AnnotationKind = 'bookmark' | 'highlight';

export interface Annotation {
  id: number;
  novelId: number;
  chapterId: number;
  /** The chapter's url: what the database keys an annotation by. */
  chapterUrl: string;
  kind: AnnotationKind;
  /** The reader's locator; highlights also have `end`. */
  locator: ReaderLocator;
  /** 0..3: yellow, green, blue, pink. */
  color: number;
  /** The quoted text (at most 1000 characters) or a bookmark's first words. */
  text: string;
  note: string;
  createdAt: number;
  updatedAt: number;
}

export type NewAnnotation = Pick<
  Annotation,
  'novelId' | 'chapterId' | 'chapterUrl' | 'kind' | 'locator' | 'text'
> &
  Partial<Pick<Annotation, 'color' | 'note'>>;

export interface AnnotationStore {
  /** Every annotation of a novel, oldest first; `idOf` maps a chapter url to its id. */
  list(novelId: number, idOf?: (chapterUrl: string) => number): Promise<Annotation[]>;
  add(a: NewAnnotation): Promise<Annotation>;
  update(id: number, patch: Partial<Pick<Annotation, 'color' | 'note'>>): Promise<Annotation | null>;
  remove(id: number): Promise<void>;
}

export const MAX_ANNOTATION_TEXT = 1000;

/** Annotations kept in memory for this session (until the database table exists). */
export class MemoryAnnotationStore implements AnnotationStore {
  #items: Annotation[] = [];
  #next = 1;

  async list(novelId: number): Promise<Annotation[]> {
    return this.#items.filter((a) => a.novelId === novelId).map((a) => structuredClone(a));
  }

  async add(a: NewAnnotation): Promise<Annotation> {
    const now = Date.now();
    const item: Annotation = {
      id: this.#next++,
      novelId: a.novelId,
      chapterId: a.chapterId,
      chapterUrl: a.chapterUrl,
      kind: a.kind,
      locator: structuredClone(a.locator),
      color: Math.min(3, Math.max(0, Math.trunc(a.color ?? 0))),
      text: a.text.slice(0, MAX_ANNOTATION_TEXT),
      note: a.note ?? '',
      createdAt: now,
      updatedAt: now,
    };
    this.#items.push(item);
    return structuredClone(item);
  }

  async update(id: number, patch: Partial<Pick<Annotation, 'color' | 'note'>>): Promise<Annotation | null> {
    const item = this.#items.find((a) => a.id === id);
    if (!item) return null;
    if (patch.color !== undefined) item.color = Math.min(3, Math.max(0, Math.trunc(patch.color)));
    if (patch.note !== undefined) item.note = patch.note;
    item.updatedAt = Date.now();
    return structuredClone(item);
  }

  async remove(id: number): Promise<void> {
    this.#items = this.#items.filter((a) => a.id !== id);
  }
}

/** Annotations in the app's database (`novel_annotation`, through the `novel_annotation*` commands). */
export class TauriAnnotationStore implements AnnotationStore {
  #idOf: (url: string) => number = () => 0;
  #row(r: NovelAnnotation): Annotation {
    let locator: ReaderLocator;
    try {
      locator = JSON.parse(r.locator) as ReaderLocator;
    } catch {
      locator = { chapter: '', block: 0, offset: 0, progression: 0 };
    }
    return {
      id: r.id,
      novelId: r.novelId,
      chapterId: this.#idOf(r.chapterUrl),
      chapterUrl: r.chapterUrl,
      kind: r.kind,
      locator,
      color: r.color,
      text: r.text,
      note: r.note,
      createdAt: r.createdAt ?? 0,
      updatedAt: r.updatedAt ?? 0,
    };
  }

  async list(novelId: number, idOf?: (chapterUrl: string) => number): Promise<Annotation[]> {
    if (idOf) this.#idOf = idOf;
    this.#novel = novelId;
    return (await commands.novelAnnotations(novelId, null)).map((r) => this.#row(r));
  }

  async add(a: NewAnnotation): Promise<Annotation> {
    const saved = await commands.novelAnnotationSave({
      novelId: a.novelId,
      chapterUrl: a.chapterUrl,
      locator: JSON.stringify(a.locator),
      kind: a.kind,
      color: Math.min(3, Math.max(0, Math.trunc(a.color ?? 0))),
      text: a.text.slice(0, MAX_ANNOTATION_TEXT),
      note: a.note ?? '',
    });
    return this.#row(saved);
  }

  async update(id: number, patch: Partial<Pick<Annotation, 'color' | 'note'>>): Promise<Annotation | null> {
    const rows = await this.#all();
    const cur = rows.find((r) => r.id === id);
    if (!cur) return null;
    const saved = await commands.novelAnnotationSave({
      id,
      novelId: cur.novelId,
      chapterUrl: cur.chapterUrl,
      locator: cur.locator,
      kind: cur.kind,
      color: patch.color ?? cur.color,
      text: cur.text,
      note: patch.note ?? cur.note,
    });
    return this.#row(saved);
  }

  async remove(id: number): Promise<void> {
    await commands.novelAnnotationDelete(id);
  }

  /** The rows of the novel last listed (an update needs the row's unchanged fields). */
  #novel = 0;
  async #all(): Promise<NovelAnnotation[]> {
    return commands.novelAnnotations(this.#novel, null);
  }
}

/** The store the reader uses: the database in the app, memory in the browser build. */
export const annotationStore: AnnotationStore = isTauri
  ? new TauriAnnotationStore()
  : new MemoryAnnotationStore();

/** Reading order inside a novel: by chapter order, then position. */
export function byPosition(order: (chapterId: number) => number) {
  return (a: Annotation, b: Annotation) =>
    order(a.chapterId) - order(b.chapterId) ||
    a.locator.block - b.locator.block ||
    a.locator.offset - b.locator.offset;
}
