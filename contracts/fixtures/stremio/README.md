# Stremio fixtures

Rules: `docs/streaming-reliability.md`. Every add-on name, title and URL here is invented (`example.org`).

| File | What | Readers |
| --- | --- | --- |
| `cinemeta_*.json`, `opensubtitles_*.json` | Recorded catalog, meta, manifest and subtitles answers | each platform's Stremio parser tests |
| `routes.json` | Resource URLs keep the manifest's query; `base` per manifest URL | `StremioRoutes` (iOS, Android, Flutter), `routes.rs` |
| `manifest-answers.json` | `answers(resource, type, id)` over every matching resources entry | `StremioManifest` / `manifest.rs` |
| `stream-facts.json` | Facts read from a stream's text | `StreamFacts` (iOS, Android), `StremioStreamFacts` (Flutter), `yorin_media_core::stream_facts` |
| `stream-fields.json` | `proxyHeaders.response`, embedded subtitle `label` and language keys | the stream parsers |

## Stream facts, exactly

- `text` = name, title, description, `behaviorHints.filename` (present ones) joined by `\n`; `lower` = lowercased.
- `norm` = `lower` with `dd+` → `ddp` and `hdr10+` → `hdr10plus`. **Tokens** = maximal runs of ASCII `a-z0-9` in
  `norm`. A "pair" is two adjacent tokens.
- **Service tags** come from the name only: lowercase it, split on whitespace and `[](){}|/,:`; strip leading and
  trailing `+`, `⚡` and U+FE0F from each piece. A piece equal to `rd`, `ad`, `pm`, `tb`, `dl`, `oc`, `ed` is a tag:
  with a stripped `+` or `⚡` it is a cached tag, else a bare tag. The first tag names the service.
- Without a tag, a token (or a pair joined) equal to `realdebrid`, `alldebrid`, `premiumize`, `torbox`,
  `debridlink`, `offcloud`, `easydebrid` names it (`rd` … `ed`).
- Uncached marks: `⏳` or `⬇` in `text`, token `uncached`, pair `not cached`. Cached marks: `⚡` in `text`, a cached
  tag, token `cached` or `instant`.
- `debrid` = the service; else `unknown` when any cached or uncached mark is present; else `none`.
- `cached` = unknown (JSON `"unknown"`) when `debrid` is `none`; else `false` on an uncached mark; else `true` on a
  cached mark; else `false` when the name's tokens contain `download`; else `false` on a bare tag; else unknown.
- `sizeBytes` = `behaviorHints.videoSize` when > 0; else the first number in `lower` (digits, optionally `.` or `,`
  and digits, not preceded by a digit, `.` or `,`) followed by optional spaces and a unit word `kb`, `kib`, `mb`,
  `mib`, `gb`, `gib`, `tb`, `tib` (powers of 1024), truncated to an integer; else null.
- `resolution` = the first token among `4320p 2160p 4k uhd 1440p 1080p 720p 576p 480p 360p 240p` (`4k`, `uhd` →
  `2160p`), else null.
- `hdr` = `dv` (token `dv`, `dovi`, `dolbyvision`, pair `dolby vision`), else `hdr10plus` (token `hdr10plus`), else
  `hdr10` (token `hdr`, `hdr10`), else `none`.
- `codec` = `av1` (token `av1`), else `h265` (`x265`, `h265`, `hevc`, pair `h 265`), else `h264` (`x264`, `h264`,
  `avc`, pair `h 264`), else `other`.
- `tenBit` = token `10bit`, `10bits`, `hi10p`, `hi10`, or pair `10 bit` / `10 bits`.
- `audio`, in this order: `aac` (a token starting `aac`), `ac3` (`ac3`, or `dd` followed only by digits), `eac3`
  (`eac3`, a token starting `ddp`), `dts` (a token starting `dts`), `truehd` (`truehd`, pair `true hd`), `atmos`.
- `languages`, in this order, by token or flag in `text`: `en` english eng 🇬🇧 🇺🇸 · `ja` japanese jpn jap 🇯🇵 ·
  `fr` french fre fra vff vf 🇫🇷 · `de` german ger deu 🇩🇪 · `es` spanish spa esp latino castellano 🇪🇸 🇲🇽 ·
  `it` italian ita 🇮🇹 · `pt` portuguese por 🇵🇹 🇧🇷 · `ru` russian rus 🇷🇺 · `ko` korean kor 🇰🇷 ·
  `zh` chinese chs cht mandarin 🇨🇳 🇹🇼 · `hi` hindi hin 🇮🇳 · `ar` arabic ara 🇸🇦 · `mul` multi dual.

Emoji and flags are matched as code-point sequences (`⚡️` contains `⚡`), never as whole graphemes.
