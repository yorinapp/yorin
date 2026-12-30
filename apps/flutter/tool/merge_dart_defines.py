"""Prints Flutter's DART_DEFINES (comma-separated base64 `KEY=value` entries) with the keys of a dart-define JSON file
added. Keys already defined keep their value, and empty values are skipped. Used by tool/xcode_dart_defines.sh.

    python3 -I tool/merge_dart_defines.py "$DART_DEFINES" dart_defines.local.json
"""

import base64
import json
import sys


def main(existing: str, path: str) -> str:
    entries = [entry for entry in existing.split(",") if entry]
    defined = set()
    for entry in entries:
        try:
            defined.add(base64.b64decode(entry).decode("utf-8").split("=", 1)[0])
        except (ValueError, UnicodeDecodeError):
            pass
    with open(path, encoding="utf-8") as handle:
        defines = json.load(handle)
    for key in sorted(defines):
        value = str(defines[key])
        if key in defined or not value:
            continue
        entries.append(base64.b64encode(f"{key}={value}".encode("utf-8")).decode("ascii"))
    return ",".join(entries)


if __name__ == "__main__":
    print(main(sys.argv[1], sys.argv[2]))
