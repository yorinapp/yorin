// Reference book-file format detector (docs/NOVELS_PLAN.md, "Book files" > "Formats"): what every app's native
// detector must decide for a finished download. The content wins over the plugin's `format` hint, which is never read
// here. Pinned by contracts/fixtures/novels/bookfiles/signature-cases.json (detect.test.mjs).
import { inflateRawSync } from "node:zlib";

export const BOOK_FORMATS = ["epub", "pdf", "mobi", "azw", "azw3", "fb2", "fb2.zip", "djvu", "cbz", "cbr", "txt", "rtf", "docx"];
const IMAGE_EXTENSIONS = [".jpg", ".jpeg", ".png", ".webp", ".gif", ".avif"];
const HTML_STARTS = ["<!doctype html", "<html", "<head", "<body"];
const WHITE = new Set([0x20, 0x09, 0x0a, 0x0d, 0x0c]);

const ascii = (bytes, start, end) => Buffer.from(bytes.subarray(start, end)).toString("latin1");
const startsWith = (bytes, sig, at = 0) => bytes.length >= at + sig.length && ascii(bytes, at, at + sig.length) === sig;

/** 1. An HTML page: after an optional UTF-8 BOM and white space, `<!doctype html`, `<html`, `<head` or `<body` (any case). */
export function isHtml(bytes) {
    let i = startsWith(bytes, "\xef\xbb\xbf") ? 3 : 0;
    while (i < bytes.length && WHITE.has(bytes[i])) ++i;
    const head = ascii(bytes, i, i + 16).toLowerCase();
    return HTML_STARTS.some((s) => head.startsWith(s));
}

/** The ZIP's entries from its central directory: [{name, method, compressedSize, localOffset}], or null. */
export function zipEntries(bytes) {
    const buf = Buffer.from(bytes.buffer, bytes.byteOffset, bytes.length);
    let eocd = -1;
    for (let i = buf.length - 22; i >= Math.max(0, buf.length - 22 - 0xffff); --i) {
        if (buf.readUInt32LE(i) === 0x06054b50) { eocd = i; break; }
    }
    if (eocd < 0) return null;
    const count = buf.readUInt16LE(eocd + 10);
    let p = buf.readUInt32LE(eocd + 16);
    const entries = [];
    for (let n = 0; n < count; ++n) {
        if (p + 46 > buf.length || buf.readUInt32LE(p) !== 0x02014b50) return null;
        const nameLen = buf.readUInt16LE(p + 28), extraLen = buf.readUInt16LE(p + 30), commentLen = buf.readUInt16LE(p + 32);
        entries.push({
            name: buf.toString("utf8", p + 46, p + 46 + nameLen),
            method: buf.readUInt16LE(p + 10),
            compressedSize: buf.readUInt32LE(p + 20),
            localOffset: buf.readUInt32LE(p + 42),
        });
        p += 46 + nameLen + extraLen + commentLen;
    }
    return entries;
}

/** An entry's content (stored or deflated), or null. */
export function zipRead(bytes, entry) {
    const buf = Buffer.from(bytes.buffer, bytes.byteOffset, bytes.length);
    const at = entry.localOffset;
    if (at + 30 > buf.length || buf.readUInt32LE(at) !== 0x04034b50) return null;
    const start = at + 30 + buf.readUInt16LE(at + 26) + buf.readUInt16LE(at + 28);
    const data = buf.subarray(start, start + entry.compressedSize);
    try {
        if (entry.method === 0) return data;
        if (entry.method === 8) return inflateRawSync(data);
    } catch { /* a broken entry reads as nothing */ }
    return null;
}

/** 7. A ZIP: epub, fb2.zip, docx, cbz, or reject:archive. */
function detectZip(bytes) {
    const entries = zipEntries(bytes);
    if (!entries) return "reject:archive";
    const mimetype = entries.find((e) => e.name === "mimetype");
    if (mimetype) {
        const content = zipRead(bytes, mimetype);
        if (content && content.toString("latin1").replace(/^[ \t\r\n\f]+|[ \t\r\n\f]+$/g, "") === "application/epub+zip") return "epub";
    }
    if (entries.some((e) => e.name.toLowerCase().endsWith(".fb2"))) return "fb2.zip";
    if (entries.some((e) => e.name === "word/document.xml")) return "docx";
    const files = entries.filter((e) => !e.name.endsWith("/"));
    const images = files.filter((e) => IMAGE_EXTENSIONS.some((x) => e.name.toLowerCase().endsWith(x)));
    if (files.length > 0 && images.length * 2 >= files.length) return "cbz";
    return "reject:archive";
}

/** 9. Text: no NUL and valid UTF-8 in the first 4096 bytes (a character cut at byte 4096 still counts). */
function isText(bytes) {
    const head = bytes.subarray(0, 4096);
    if (head.length === 0 || head.includes(0)) return false;
    try {
        new TextDecoder("utf-8", { fatal: true }).decode(head, { stream: true });
        return true;
    } catch { return false; }
}

/** The detected format, or `reject:html` / `reject:archive` / `reject:unknown`. */
export function detectBookFormat(input) {
    const bytes = input instanceof Uint8Array ? input : new Uint8Array(input);
    if (isHtml(bytes)) return "reject:html";
    if (ascii(bytes, 0, 1024).includes("%PDF-")) return "pdf";
    if (startsWith(bytes, "BOOKMOBI", 60)) return "mobi";
    if (startsWith(bytes, "TPZ0") || startsWith(bytes, "TPZ3")) return "azw";
    if (startsWith(bytes, "AT&TFORM")) return "djvu";
    if (startsWith(bytes, "{\\rtf")) return "rtf";
    if (startsWith(bytes, "Rar!\x1a\x07")) return "cbr";
    if (startsWith(bytes, "PK\x03\x04")) return detectZip(bytes);
    if (ascii(bytes, 0, 4096).includes("<FictionBook")) return "fb2";
    if (isText(bytes)) return "txt";
    return "reject:unknown";
}
