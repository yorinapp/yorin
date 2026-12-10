/**
 * What a novel's title page offers, from the entry's own fields only: never the source's name, never the user's
 * kind tag (web/light/book). Pinned by `contracts/fixtures/novels/page/page-states.json`.
 *
 * A book entry is a url `sha256:<hex>` with a non-null `fileFormat`; anything else is a plugin/web novel.
 * `hasBookFiles` only adds the "Book files" action to a web novel.
 */
export interface PageInput {
  url: string;
  fileFormat: string | null;
  hasBookFiles: boolean;
  chapterCount: number;
  fileMissing: boolean;
}

export interface PageState {
  entry: 'web' | 'book';
  primary: 'readChapters' | 'openEpub' | 'openPdf' | 'openExternal' | 'bookFiles' | 'importAgain' | 'none';
  reader: 'chapters' | 'epub' | 'pdf' | 'external' | 'none';
  /** The chapter list or contents (with its search) is shown. */
  chapterList: boolean;
  /** What Contents lists: an EPUB's `toc`, a web novel's `chapters`, a PDF's `outline`, or `none`. */
  contents: 'toc' | 'chapters' | 'outline' | 'none';
  updates: boolean;
  bookFilesAction: boolean;
  badge: string | null;
}

/** Whether the entry is a downloaded or imported whole book (not a plugin's web novel). */
export function isBookEntry(e: Pick<PageInput, 'url' | 'fileFormat'>): boolean {
  return e.url.startsWith('sha256:') && !!e.fileFormat;
}

export function novelPageState(input: PageInput): PageState {
  if (isBookEntry(input)) {
    const format = input.fileFormat!.toLowerCase();
    const badge = format.toUpperCase();
    const base = {
      entry: 'book',
      chapterList: false,
      contents: 'none',
      updates: false,
      bookFilesAction: false,
      badge,
    } as const;
    if (input.fileMissing) return { ...base, primary: 'importAgain', reader: 'none' };
    if (format === 'epub') {
      const sections = input.chapterCount > 0;
      return {
        ...base,
        primary: 'openEpub',
        reader: 'epub',
        chapterList: sections,
        contents: sections ? 'toc' : 'none',
      };
    }
    if (format === 'pdf') return { ...base, primary: 'openPdf', reader: 'pdf', contents: 'outline' };
    return { ...base, primary: 'openExternal', reader: 'external' };
  }
  const web = { entry: 'web', updates: true, bookFilesAction: input.hasBookFiles, badge: null } as const;
  if (input.chapterCount > 0)
    return { ...web, primary: 'readChapters', reader: 'chapters', chapterList: true, contents: 'chapters' };
  if (input.hasBookFiles)
    return { ...web, primary: 'bookFiles', reader: 'none', chapterList: false, contents: 'none' };
  return { ...web, primary: 'none', reader: 'chapters', chapterList: true, contents: 'chapters' };
}

/** The state of a library or history row, which carry the url and format but no chapter list. */
export function rowEntry(e: { url: string; fileFormat: string | null }): 'web' | 'book' {
  return isBookEntry(e) ? 'book' : 'web';
}
