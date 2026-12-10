import { goto } from '$app/navigation';
import { api, errorText } from '$lib/api';
import { ui } from '$lib/stores/ui.svelte';
import type { Novel, NovelBook, NovelCopy } from './api';
import { novelsApi } from './index';
import { novelStore } from './store.svelte';

export const novelHref = (id: number) => `/novel/${id}`;
export const novelReaderHref = (chapterId: number) => `/novel-reader?chapter=${chapterId}`;

export function openNovel(id: number) {
  void goto(novelHref(id));
}

export function readChapter(chapterId: number) {
  void goto(novelReaderHref(chapterId));
}

/** Opens a PDF at a page (0-based), e.g. from its outline. */
export function readChapterAt(chapterId: number, page: number) {
  void goto(`${novelReaderHref(chapterId)}&page=${Math.max(0, Math.floor(page)) + 1}`);
}

/** Asks for an .epub or .pdf, imports it and opens it (or says it was already there). */
export async function importEpubs(): Promise<void> {
  let path: string | null;
  try {
    path = await api.pickFile('Import an EPUB or PDF', ['epub', 'pdf']);
  } catch (e) {
    ui.toast({ title: "The file dialog couldn't open", detail: errorText(e), tone: 'danger' });
    return;
  }
  if (!path) return;
  try {
    const r = await novelsApi.importBooks([path]);
    void novelStore.load();
    if (r.errors.length && !r.imported.length) {
      ui.toast({ title: "The book couldn't be imported", detail: r.errors[0], tone: 'danger' });
      return;
    }
    const first = r.imported[0];
    ui.toast({
      title: r.already ? 'Already in your library' : 'Book imported',
      detail: first?.title,
      tone: 'success',
      action: first ? { label: 'Open', run: () => openNovel(first.id) } : undefined,
    });
    if (first) openNovel(first.id);
  } catch (e) {
    ui.toast({ title: "The book couldn't be imported", detail: errorText(e), tone: 'danger' });
  }
}

/**
 * Adds the copy of a book that "Find a copy" found, from the place it was found (Gutenberg and OPDS download the file,
 * a plugin's novel is added to the library), then saves the book's ids (`openlibrary`, `isbn`, `anilist`) on it.
 */
export async function addCopy(copy: NovelCopy, book: NovelBook): Promise<Novel> {
  let novel: Novel;
  if (copy.kind === 'gutenberg') {
    novel = await novelsApi.gutenbergAdd(copy.id);
  } else if (copy.kind === 'opds') {
    novel = await novelsApi.opdsAdd(copy.sourceId, copy.feedUrl ?? '', copy.id);
  } else {
    if (copy.novelId == null)
      throw { kind: 'NotFound', message: 'That novel is not stored yet. Search again.' };
    await novelsApi.setFavorite(copy.novelId, true, []);
    novel = await novelsApi.get(copy.novelId);
  }
  // The ids are a nicety: the book is in the library either way.
  await novelsApi.attachBook(novel.id, book).catch(() => {});
  void novelStore.load();
  return novel;
}
