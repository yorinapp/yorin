#!/usr/bin/env python3
"""Writes watched-bitfield.json, the Stremio watched-bitfield cases (README.md, "watched-bitfield.json").

Standard library only: `python3 contracts/fixtures/stremio-import/generate.py`. Each case states the watched ids
by hand; the reference decoder below must agree with them, so a mistake in either stops the script. The blobs are
real zlib + base64, made the way Stremio makes them. All ids are made up (tt90000xx, kitsu:90000xx).
"""

import base64
import json
import os
import zlib

HERE = os.path.dirname(os.path.abspath(__file__))


# --- building blobs -----------------------------------------------------------------------------------------------

def pack(bits):
    """Bit indexes -> bytes, least significant bit first (bit i is byte i // 8, bit i % 8)."""
    size = (max(bits) // 8 + 1) if bits else 0
    out = bytearray(size)
    for i in bits:
        out[i // 8] |= 1 << (i % 8)
    return bytes(out)


def blob(bits, length=None):
    """base64(zlib(bytes)). `length` pads the bytes to hold that many bits, as Stremio's bitfield does."""
    data = pack(bits)
    if length is not None:
        need = (length + 7) // 8
        data = data + bytes(max(0, need - len(data)))
    return base64.b64encode(zlib.compress(data)).decode()


def field(anchor, anchor_length, bits, length=None):
    return "%s:%d:%s" % (anchor, anchor_length, blob(bits, length))


def stremio_serialize(sorted_ids, watched_ids):
    """What Stremio writes for a list: the last watched video is the anchor, its 1-based position the length."""
    bits = [i for i, v in enumerate(sorted_ids) if v in watched_ids]
    last = bits[-1] if bits else 0
    return field(sorted_ids[last], last + 1 if bits else 0, bits, len(sorted_ids))


# --- the reference rules (README.md) ------------------------------------------------------------------------------

def sort_videos(videos):
    """Stable sort by season, episode, released. A video without both season and episode sorts before all that
    have them; a missing released sorts before any date."""

    def key(v):
        s, e = v.get("season"), v.get("episode")
        info = (0, s, e) if isinstance(s, int) and isinstance(e, int) else (-1, 0, 0)
        released = v.get("released")
        return info + ((0, "") if not released else (1, released))

    return sorted(videos, key=key)


def decode(watched, videos):
    """Watched ids in sorted order, [] when the anchor isn't in the list, None when `watched` is malformed."""
    parts = watched.split(":")
    if len(parts) < 3:
        return None
    anchor, length_text, encoded = ":".join(parts[:-2]), parts[-2], parts[-1]
    if not length_text.isdigit():
        return None
    try:
        data = zlib.decompress(base64.b64decode(encoded, validate=True))
    except Exception:
        return None
    anchor_length = int(length_text)
    ids = [v["id"] for v in sort_videos(videos)]
    if anchor_length == 0 or anchor not in ids:
        return []
    offset = anchor_length - ids.index(anchor) - 1

    def bit(i):
        return 0 <= i < len(data) * 8 and (data[i // 8] >> (i % 8)) & 1 == 1

    return [vid for i, vid in enumerate(ids) if bit(i + offset)]


# --- video lists (as Cinemeta gives them: unsorted) ---------------------------------------------------------------

def ep(series, season, episode, released=None):
    v = {"id": "%s:%d:%d" % (series, season, episode), "season": season, "episode": episode}
    if released:
        v["released"] = released
    return v


def season(series, number, count, year=2024):
    return [ep(series, number, e, "%d-%02d-%02dT00:00:00.000Z" % (year, number, e)) for e in range(1, count + 1)]


A = "tt9000001"
a_s1 = season(A, 1, 5)
a_s1_s2 = a_s1 + season(A, 2, 3)

B = "tt9000002"
b_s1_10 = season(B, 1, 10, 2023)

C = "tt9000003"
c_s1 = season(C, 1, 4, 2022)
c_specials = [ep(C, 0, 1, "2022-12-24T00:00:00.000Z"), ep(C, 0, 2, "2023-06-01T00:00:00.000Z")]

D = "tt9000004"
d_s1_6 = season(D, 1, 6, 2021)

E = "tt9000005"
e_all = season(E, 1, 10, 2020) + season(E, 2, 10, 2021)

K = "kitsu:9000050"
k_eps = [{"id": "%s:%d" % (K, e), "season": 1, "episode": e, "released": "2025-01-%02dT00:00:00.000Z" % e}
         for e in range(1, 7)]

X = "ex9000010"  # an add-on's own ids, no colons in the video ids
x_eps = [{"id": "%sv%d" % (X, e), "season": 1, "episode": e, "released": "2025-03-%02dT00:00:00.000Z" % e}
         for e in range(1, 5)]

F = "tt9000006"
f_videos = [
    {"id": F + ":1:2", "season": 1, "episode": 2, "released": "2024-02-08T00:00:00.000Z"},
    {"id": F + ":1:3-cut", "season": 1, "episode": 3, "released": "2024-02-20T00:00:00.000Z"},
    {"id": F + ":1:3", "season": 1, "episode": 3, "released": "2024-02-15T00:00:00.000Z"},
    {"id": F + ":extra"},
    {"id": F + ":recap", "season": 1},
    {"id": F + ":1:4", "season": 1, "episode": 4},
    {"id": F + ":1:1", "season": 1, "episode": 1, "released": "2024-02-01T00:00:00.000Z"},
    {"id": F + ":1:3-preview", "season": 1, "episode": 3},
]


def shuffled(videos):
    """A fixed, unsorted order: odd positions reversed, then even ones."""
    return list(reversed(videos[1::2])) + videos[0::2]


def ids(series, *pairs):
    return ["%s:%d:%d" % (series, s, e) for s, e in pairs]


CASES = []


def case(name, watched, videos, expect_sorted, expect_watched, note=None):
    got = decode(watched, videos)
    assert got == expect_watched, (name, got, expect_watched)
    if expect_sorted is not None:
        assert [v["id"] for v in sort_videos(videos)] == expect_sorted, (name, [v["id"] for v in sort_videos(videos)])
    c = {"name": name}
    if note:
        c["note"] = note
    c.update({"watched": watched, "videos": videos, "expectSorted": expect_sorted, "expectWatched": expect_watched})
    CASES.append(c)


def sorted_ids(videos):
    return [v["id"] for v in sort_videos(videos)]


# 5-part anchor (`tt…:s:e`), list unchanged
case("5-part anchor, first three episodes watched",
     stremio_serialize(sorted_ids(a_s1), set(ids(A, (1, 1), (1, 2), (1, 3)))),
     shuffled(a_s1), ids(A, (1, 1), (1, 2), (1, 3), (1, 4), (1, 5)),
     ids(A, (1, 1), (1, 2), (1, 3)))

# LSB first across a byte boundary
case("bits are least significant first, across bytes",
     stremio_serialize(sorted_ids(b_s1_10), set(ids(B, (1, 1), (1, 3), (1, 8), (1, 9)))),
     shuffled(b_s1_10), sorted_ids(b_s1_10),
     ids(B, (1, 1), (1, 3), (1, 8), (1, 9)),
     "bytes 0x85 0x01; read most significant first it would give other episodes")

# Episodes added after the anchor: offset 0
case("new episodes after the anchor (offset 0)",
     stremio_serialize(sorted_ids(a_s1), set(ids(A, (1, 1), (1, 2), (1, 3)))),
     shuffled(a_s1_s2), sorted_ids(a_s1_s2),
     ids(A, (1, 1), (1, 2), (1, 3)))

# Episodes added before the anchor (specials, season 0, sort first): offset -2
case("specials added before the anchor shift the bits (offset -2)",
     stremio_serialize(sorted_ids(c_s1), set(ids(C, (1, 2), (1, 4)))),
     c_s1 + c_specials, ids(C, (0, 1), (0, 2), (1, 1), (1, 2), (1, 3), (1, 4)),
     ids(C, (1, 2), (1, 4)),
     "season 0 comes first even though Cinemeta lists it last")

# Episodes gone before the anchor: offset +2
case("episodes gone before the anchor shift the other way (offset +2)",
     stremio_serialize(sorted_ids(d_s1_6), set(ids(D, (1, 4), (1, 6)))),
     shuffled(d_s1_6[2:]), sorted_ids(d_s1_6[2:]),
     ids(D, (1, 4), (1, 6)),
     "bits are read from the decoded bytes, so the anchor's own bit (index 5) is still found")

# Anchor missing: nothing watched
case("anchor not in the list: nothing watched",
     field(A + ":3:1", 9, list(range(9)), 9),
     shuffled(a_s1_s2), sorted_ids(a_s1_s2), [])

# Bits beyond the list are ignored
case("bits beyond the list are ignored",
     field(B + ":1:3", 3, [0, 1, 2, 12, 14], 16),
     shuffled(b_s1_10), sorted_ids(b_s1_10),
     ids(B, (1, 1), (1, 2), (1, 3)))

# 3-part anchor: video ids without colons
case("3-part anchor (video ids without colons)",
     stremio_serialize(sorted_ids(x_eps), {X + "v1", X + "v2"}),
     shuffled(x_eps), [X + "v1", X + "v2", X + "v3", X + "v4"],
     [X + "v1", X + "v2"])

# Kitsu anchor: colons in the id, 5 parts
case("kitsu anchor with colons",
     stremio_serialize(sorted_ids(k_eps), {K + ":1", K + ":2", K + ":3"}),
     shuffled(k_eps), [K + ":%d" % e for e in range(1, 7)],
     [K + ":1", K + ":2", K + ":3"])

# Two seasons, everything watched
case("two seasons all watched",
     stremio_serialize(sorted_ids(e_all), set(v["id"] for v in e_all)),
     shuffled(e_all), sorted_ids(e_all),
     sorted_ids(e_all))

# Missing season/episode or released
case("missing episode or released date: sorted first",
     field(F + ":1:3-cut", 7, [0, 1, 3, 6, 7], 8),
     f_videos,
     [F + ":extra", F + ":recap", F + ":1:1", F + ":1:2", F + ":1:3-preview", F + ":1:3", F + ":1:3-cut", F + ":1:4"],
     [F + ":extra", F + ":recap", F + ":1:2", F + ":1:3-cut", F + ":1:4"],
     "no season and episode sorts before any episode; same season and episode: released ascending, missing first")

# Empty field: anchor length 0
case("anchor length 0: nothing watched",
     field(A + ":1:1", 0, []),
     shuffled(a_s1), sorted_ids(a_s1), [])

# Malformed fields: null (not an error for the import)
for name, watched in [
    ("malformed: too few parts", "tt9000001:1"),
    ("malformed: length not a number", "tt9000001:1:1:x:" + blob([0])),
    ("malformed: not base64", "tt9000001:1:1:1:%%%"),
    ("malformed: base64 but not zlib", "tt9000001:1:1:1:" + base64.b64encode(b"not zlib").decode()),
]:
    case(name, watched, shuffled(a_s1), None, None)

for c in CASES:
    if c["expectSorted"] is None:
        del c["expectSorted"]

out = {
    "about": "Stremio's watched bitfield (stremio-watched-bitfield). Written by generate.py; see README.md.",
    "rules": [
        "watched is anchorId:anchorLength:base64(zlib(bytes)); split on ':', the last part is the blob, the one "
        "before it the length, and everything before joined with ':' is the anchor id (it may hold colons).",
        "Sort the series' videos by season, then episode, then released (ISO date), ascending and stable. A video "
        "without both a season and an episode number sorts before all that have them; a missing released sorts "
        "before any date.",
        "Bit i is (bytes[i / 8] >> (i % 8)) & 1: least significant bit first.",
        "If anchorLength is 0 or the anchor id is not in the sorted list, nothing is watched.",
        "Otherwise offset = anchorLength - indexOf(anchor) - 1, and video i of the sorted list is watched when bit "
        "i + offset is set; bits outside the decoded bytes (negative or past the end) are unset, and bits past "
        "the list are ignored.",
        "A field that does not have three parts, a length that is not a number, bad base64 or bad zlib: "
        "expectWatched is null (the item's episodes stay unwatched, the import goes on).",
    ],
    "cases": CASES,
}

with open(os.path.join(HERE, "watched-bitfield.json"), "w") as f:
    json.dump(out, f, indent=2, ensure_ascii=False)
    f.write("\n")
print("%d cases" % len(CASES))
