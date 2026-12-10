#!/usr/bin/env python3
"""Builds the fixture EPUBs from src/<name>/ into <name>.epub, reproducibly.

Run from anywhere: python3 -I contracts/fixtures/novels/epub/build.py

- `mimetype` is the first entry, stored (uncompressed), with no extra field, as the OCF spec requires.
- Every other file follows in sorted path order with a fixed time (1980-01-01) and fixed attributes.
- epub2-ncx is stored throughout, so its bytes are the same on every machine (ids.json pins its sha256).
- epub3-nav is deflated, so readers are tested on compressed entries too; its bytes can differ with another zlib.

Prints the sha256 of each file built. If epub2-ncx.epub changes, update its case in ../ids.json.
"""

import hashlib
import os
import sys
import zipfile

HERE = os.path.dirname(os.path.abspath(__file__))
BOOKS = {
    "epub2-ncx": zipfile.ZIP_STORED,
    "epub3-nav": zipfile.ZIP_DEFLATED,
}
FIXED_TIME = (1980, 1, 1, 0, 0, 0)


def entry(name, compress):
    info = zipfile.ZipInfo(name, date_time=FIXED_TIME)
    info.compress_type = compress
    info.create_system = 3
    info.external_attr = 0o100644 << 16
    return info


def build(name, compress):
    src = os.path.join(HERE, "src", name)
    out = os.path.join(HERE, name + ".epub")
    files = []
    for root, _, names in os.walk(src):
        for n in names:
            if n.startswith("."):
                continue
            path = os.path.join(root, n)
            files.append(os.path.relpath(path, src).replace(os.sep, "/"))
    files = sorted(f for f in files if f != "mimetype")
    with zipfile.ZipFile(out, "w") as z:
        with open(os.path.join(src, "mimetype"), "rb") as f:
            z.writestr(entry("mimetype", zipfile.ZIP_STORED), f.read())
        for rel in files:
            with open(os.path.join(src, rel), "rb") as f:
                z.writestr(entry(rel, compress), f.read(), compresslevel=9 if compress else None)
    with open(out, "rb") as f:
        print(f"{name}.epub sha256:{hashlib.sha256(f.read()).hexdigest()}")


def main():
    names = sys.argv[1:] or list(BOOKS)
    for name in names:
        build(name, BOOKS[name])


if __name__ == "__main__":
    main()
