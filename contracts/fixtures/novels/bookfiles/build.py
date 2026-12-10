#!/usr/bin/env python3
"""Builds the book-file signature samples next to this script, reproducibly.

Run from anywhere: python3 -I contracts/fixtures/novels/bookfiles/build.py

- valid.epub: a real EPUB 3 from src/valid/, built like ../epub/build.py (`mimetype` first and stored, then the
  rest in sorted order with a fixed time), every entry stored so the bytes are the same on every machine.
- mimetype-late.epub: the same book with `mimetype` as the last entry, deflated (still an EPUB: accepted).
- wrong-mimetype.epub: `mimetype` says application/zip (rejected).
- plain.zip: a ZIP with no `mimetype` entry (rejected as an EPUB).
- valid.pdf: a real one-page PDF with a correct xref table.
- late-header.pdf: "%PDF-" after a short preamble, inside the first 1024 bytes (accepted).
- too-late.pdf: "%PDF-" after byte 1024 (rejected).
- fake.epub, fake.pdf: an HTML error page saved under a book name (rejected).
- empty.pdf: zero bytes (rejected: unknown).

Any-format detection (docs/NOVELS_PLAN.md, "Formats"), one tiny sample per detected format:

- sample.mobi: a minimal Palm database, type/creator BOOKMOBI at offset 60, a PalmDOC + MOBI header record and one
  uncompressed text record.
- sample.azw: "TPZ3" at offset 0 (a Topaz header and a few binary bytes).
- sample.djvu: a single-page DjVu, "AT&TFORM" + DJVU + an INFO chunk (1x1, 300 dpi).
- sample.rtf: a short RTF document.
- sample.cbr: an empty RAR 5 archive (signature, main header, end header, with correct CRC32s).
- sample.fb2.zip: a ZIP holding one deflated .fb2 (the same text as sample.fb2).
- sample.docx: a minimal Word document ([Content_Types].xml, _rels/.rels, word/document.xml).
- sample.cbz: a ZIP of a folder entry, two 1x1 PNGs and one .txt (2 of 3 files are images).
- half-images.zip: one PNG and one .txt (exactly half are images: still a cbz).
- notes.zip: one PNG and two .txt (fewer than half are images: an archive that is not a book).
- sample.fb2: a FictionBook 2 XML file.
- sample.txt: UTF-8 text with non-ASCII letters.
- long.txt: UTF-8 text whose byte 4096 falls inside a multi-byte character (still text).
- latin1.txt: ISO-8859-1 text, not valid UTF-8 (rejected: unknown).
- html-page.html: a UTF-8 BOM, white space, then <!DOCTYPE html> (rejected: html).
- unknown.bin: binary bytes with NULs and no known signature (rejected: unknown).

Prints the sha256 of each file. signature-cases.json lists what a host must decide for each; the harness reference
detector (shared/novel-runtime/harness/detect.mjs) checks every row.
"""

import hashlib
import os
import struct
import zipfile
import zlib

HERE = os.path.dirname(os.path.abspath(__file__))
FIXED_TIME = (1980, 1, 1, 0, 0, 0)
HTML = (b"<!DOCTYPE html>\n<html><head><title>Not found</title></head>\n"
        b"<body><h1>404</h1><p>This book is not here any more.</p></body></html>\n")


def entry(name, compress):
    info = zipfile.ZipInfo(name, date_time=FIXED_TIME)
    info.compress_type = compress
    info.create_system = 3
    info.external_attr = 0o100644 << 16
    return info


def source_files():
    src = os.path.join(HERE, "src", "valid")
    files = []
    for root, _, names in os.walk(src):
        for n in names:
            if not n.startswith("."):
                files.append(os.path.relpath(os.path.join(root, n), src).replace(os.sep, "/"))
    out = {}
    for rel in sorted(files):
        with open(os.path.join(src, rel), "rb") as f:
            out[rel] = f.read()
    return out


def write_zip(name, entries):
    """entries: [(path, bytes, compress)] in order."""
    with zipfile.ZipFile(os.path.join(HERE, name), "w") as z:
        for path, data, compress in entries:
            z.writestr(entry(path, compress), data, compresslevel=9 if compress else None)


def pdf():
    objects = [
        b"<< /Type /Catalog /Pages 2 0 R >>",
        b"<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
        b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 200 100] /Contents 4 0 R /Resources << /Font << /F1 5 0 R >> >> >>",
        None,  # content stream, below
        b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
    ]
    stream = b"BT /F1 12 Tf 20 50 Td (A Short Tale) Tj ET"
    objects[3] = b"<< /Length " + str(len(stream)).encode() + b" >>\nstream\n" + stream + b"\nendstream"
    out = b"%PDF-1.4\n%\xe2\xe3\xcf\xd3\n"
    offsets = []
    for i, body in enumerate(objects, start=1):
        offsets.append(len(out))
        out += str(i).encode() + b" 0 obj\n" + body + b"\nendobj\n"
    xref = len(out)
    out += b"xref\n0 " + str(len(objects) + 1).encode() + b"\n0000000000 65535 f \n"
    for off in offsets:
        out += b"%010d 00000 n \n" % off
    out += b"trailer\n<< /Size " + str(len(objects) + 1).encode() + b" /Root 1 0 R >>\nstartxref\n"
    out += str(xref).encode() + b"\n%%EOF\n"
    return out


def png_1x1(rgb):
    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF)
    ihdr = struct.pack(">IIBBBBB", 1, 1, 8, 2, 0, 0, 0)
    idat = zlib.compress(b"\x00" + bytes(rgb), 9)
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", idat) + chunk(b"IEND", b"")


FB2 = ("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
       "<FictionBook xmlns=\"http://www.gribuser.ru/xml/fictionbook/2.0\">\n"
       "<description><title-info><book-title>A Short Tale</book-title><lang>en</lang></title-info></description>\n"
       "<body><section><title><p>Chapter 1</p></title><p>The file arrived whole, and the reader opened it.</p>"
       "</section></body>\n</FictionBook>\n").encode()


def mobi():
    text = b"<html><body><p>A Short Tale. The file arrived whole, and the reader opened it.</p></body></html>"
    # MOBI header: identifier, length 232, type 2 (book), encoding 65001 (UTF-8), unique id, file version 6;
    # the other fields are zero (no indexes, no EXTH).
    mobi_header = (b"MOBI" + struct.pack(">IIIII", 232, 2, 65001, 0x59524E31, 6)).ljust(232, b"\x00")
    record0 = struct.pack(">HHIHHHH", 1, 0, len(text), 1, 4096, 0, 0) + mobi_header
    header_len = 78 + 2 * 8 + 2
    offsets = [header_len, header_len + len(record0)]
    name = b"A_Short_Tale".ljust(32, b"\x00")
    t = 0x7C25B080  # a fixed Palm timestamp
    head = name + struct.pack(">HHIIIIII", 0, 0, t, t, 0, 0, 0, 0) + b"BOOKMOBI" + struct.pack(">IIH", 0, 0, 2)
    assert head[60:68] == b"BOOKMOBI" and len(head) == 78
    for i, off in enumerate(offsets):
        head += struct.pack(">IB", off, 0) + (2 * i).to_bytes(3, "big")
    return head + b"\x00\x00" + record0 + text


def djvu():
    info = struct.pack(">HHBB", 1, 1, 24, 0) + struct.pack("<H", 300) + bytes([22, 1])
    body = b"DJVU" + b"INFO" + struct.pack(">I", len(info)) + info
    return b"AT&TFORM" + struct.pack(">I", len(body)) + body


def rar5_empty():
    def block(fields):
        size = bytes([len(fields)])  # a one-byte vint (< 128)
        return struct.pack("<I", zlib.crc32(size + fields) & 0xFFFFFFFF) + size + fields
    # main archive header: type 1, header flags 0, archive flags 0; end of archive: type 5, flags 0, end flags 0
    return b"Rar!\x1a\x07\x01\x00" + block(bytes([1, 0, 0])) + block(bytes([5, 0, 0]))


DOCX_TYPES = (b'<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
              b'<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
              b'<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
              b'<Default Extension="xml" ContentType="application/xml"/>'
              b'<Override PartName="/word/document.xml" '
              b'ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>'
              b'</Types>\n')
DOCX_RELS = (b'<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
             b'<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
             b'<Relationship Id="rId1" '
             b'Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" '
             b'Target="word/document.xml"/></Relationships>\n')
DOCX_DOC = (b'<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
            b'<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body>'
            b'<w:p><w:r><w:t>A Short Tale</w:t></w:r></w:p>'
            b'<w:p><w:r><w:t>The file arrived whole, and the reader opened it.</w:t></w:r></w:p>'
            b'</w:body></w:document>\n')


def long_text():
    # 4095 ASCII bytes, then a 2-byte "é": the first 4096 bytes end inside it.
    line = b"A short tale, told slowly. "
    out = (line * (4095 // len(line) + 1))[:4095]
    return out + "é and the rest of the tale.\n".encode()


def write(name, data):
    with open(os.path.join(HERE, name), "wb") as f:
        f.write(data)


def main():
    files = source_files()
    mimetype = files.pop("mimetype")
    rest = list(files.items())
    write_zip("valid.epub", [("mimetype", mimetype, zipfile.ZIP_STORED)] +
              [(p, d, zipfile.ZIP_STORED) for p, d in rest])
    write_zip("mimetype-late.epub", [(p, d, zipfile.ZIP_DEFLATED) for p, d in rest] +
              [("mimetype", mimetype, zipfile.ZIP_DEFLATED)])
    write_zip("wrong-mimetype.epub", [("mimetype", b"application/zip", zipfile.ZIP_STORED)] +
              [(p, d, zipfile.ZIP_STORED) for p, d in rest])
    write_zip("plain.zip", [(p, d, zipfile.ZIP_STORED) for p, d in rest])
    book = pdf()
    write("valid.pdf", book)
    write("late-header.pdf", b"\xef\xbb\xbf\r\n" + b" " * 100 + b"\n" + book)
    write("too-late.pdf", b" " * 1024 + book)
    write("fake.epub", HTML)
    write("fake.pdf", HTML)
    write("empty.pdf", b"")

    write("sample.mobi", mobi())
    write("sample.azw", b"TPZ3" + bytes([0x0A, 0x00, 0x01, 0x02, 0x00, 0xFF, 0x10, 0x00]) + b"payload\x00\x00")
    write("sample.djvu", djvu())
    write("sample.rtf", b"{\\rtf1\\ansi\\deff0{\\fonttbl{\\f0 Times New Roman;}}\n"
                        b"\\f0\\fs24 A Short Tale\\par\nThe file arrived whole, and the reader opened it.\\par\n}\n")
    write("sample.cbr", rar5_empty())
    write_zip("sample.fb2.zip", [("short-tale.fb2", FB2, zipfile.ZIP_DEFLATED)])
    write_zip("sample.docx", [("[Content_Types].xml", DOCX_TYPES, zipfile.ZIP_DEFLATED),
                              ("_rels/.rels", DOCX_RELS, zipfile.ZIP_DEFLATED),
                              ("word/document.xml", DOCX_DOC, zipfile.ZIP_DEFLATED)])
    write_zip("sample.cbz", [("Chapter 1/", b"", zipfile.ZIP_STORED),
                             ("Chapter 1/001.png", png_1x1((255, 194, 122)), zipfile.ZIP_STORED),
                             ("Chapter 1/002.PNG", png_1x1((40, 40, 60)), zipfile.ZIP_STORED),
                             ("Chapter 1/credits.txt", b"Drawn for the Yorin fixtures.\n", zipfile.ZIP_STORED)])
    write_zip("half-images.zip", [("page.webp.png", png_1x1((0, 0, 0)), zipfile.ZIP_STORED),
                                  ("readme.txt", b"One page.\n", zipfile.ZIP_STORED)])
    write_zip("notes.zip", [("a.txt", b"First note.\n", zipfile.ZIP_STORED),
                            ("b.txt", b"Second note.\n", zipfile.ZIP_STORED),
                            ("photo.jpg.png", png_1x1((255, 255, 255)), zipfile.ZIP_STORED)])
    write("sample.fb2", FB2)
    write("sample.txt", "A Short Tale\n\nÜber den Fluss, à la maison, 夜輪 — the file arrived whole.\n".encode())
    write("long.txt", long_text())
    write("latin1.txt", "Un café à la maison, très calme.\n".encode("latin-1"))
    write("html-page.html", b"\xef\xbb\xbf \r\n\t\n" + HTML)
    write("unknown.bin", bytes([0x00, 0x13, 0x37, 0x42, 0xFE, 0xED, 0x00, 0x01]) + bytes(range(256)))
    for name in ["valid.epub", "mimetype-late.epub", "wrong-mimetype.epub", "plain.zip", "valid.pdf",
                 "late-header.pdf", "too-late.pdf", "fake.epub", "fake.pdf", "empty.pdf",
                 "sample.mobi", "sample.azw", "sample.djvu", "sample.rtf", "sample.cbr", "sample.fb2.zip",
                 "sample.docx", "sample.cbz", "half-images.zip", "notes.zip", "sample.fb2", "sample.txt",
                 "long.txt", "latin1.txt", "html-page.html", "unknown.bin"]:
        with open(os.path.join(HERE, name), "rb") as f:
            print(f"{name} sha256:{hashlib.sha256(f.read()).hexdigest()}")


if __name__ == "__main__":
    main()
