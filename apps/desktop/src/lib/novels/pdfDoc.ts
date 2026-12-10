/** The few members of pdf.js (Apache-2.0, loaded only by the PDF view) that Yorin uses, typed by hand. */
import { outlineEntries, type OutlineEntry, type RawOutline } from './pdf';

export interface PdfViewportLike {
  width: number;
  height: number;
}
export interface PdfPageLike {
  getViewport(p: { scale: number; offsetX?: number; offsetY?: number }): PdfViewportLike;
  render(p: { canvas: HTMLCanvasElement; viewport: unknown }): { promise: Promise<void>; cancel(): void };
  streamTextContent(): ReadableStream;
  getTextContent(): Promise<{ items: Array<{ str?: string }> }>;
  cleanup(): void;
}
export interface PdfDocLike {
  numPages: number;
  getPage(n: number): Promise<PdfPageLike>;
  getOutline(): Promise<RawOutline[] | null>;
  getDestination(id: string): Promise<unknown[] | null>;
  getPageIndex(ref: unknown): Promise<number>;
}
export interface PdfLoadingTask {
  promise: Promise<unknown>;
  destroy(): Promise<void>;
}

/** Opens a PDF from the app's own protocol: the whole file, no ranges, no scripts. */
export async function openPdf(url: string): Promise<{ doc: PdfDocLike; task: PdfLoadingTask }> {
  const pdfjs = await import('pdfjs-dist');
  const worker = (await import('pdfjs-dist/build/pdf.worker.min.mjs?url')).default;
  pdfjs.GlobalWorkerOptions.workerSrc = worker;
  const task = pdfjs.getDocument({ url, disableRange: true, disableStream: true, enableXfa: false });
  const doc = (await task.promise) as unknown as PdfDocLike;
  return { doc, task: task as unknown as PdfLoadingTask };
}

/** The page index a pdf.js destination (a name, or an array starting with a page reference) points to. */
export async function destPage(doc: PdfDocLike, dest: string | unknown[]): Promise<number | null> {
  const d = typeof dest === 'string' ? await doc.getDestination(dest) : dest;
  const head = d?.[0];
  if (head == null) return null;
  if (typeof head === 'number') return head;
  return doc.getPageIndex(head);
}

/** The outline of the PDF at `url` (empty when it has none), without keeping the document open. */
export async function readPdfOutline(url: string): Promise<OutlineEntry[]> {
  const { doc, task } = await openPdf(url);
  try {
    return await outlineEntries(await doc.getOutline(), (d) => destPage(doc, d), doc.numPages);
  } finally {
    void task.destroy().catch(() => {});
  }
}
