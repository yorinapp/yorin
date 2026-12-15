# Extensions on iPhone (beta): proposed boards

Proposed boards for `docs/ios-on-device-extensions.md`, copied from the "Yorin UI" canvas (page iPhone & iPad,
under "Proposed: Extensions on iPhone (beta)"). `canvas.json` holds that row's entries; PNGs in `screenshots/` are
headless renders of the same files. The look follows the approved iOS Settings › Sources boards (`bs-Manage`,
`bs-Repo`).

| Board | Shows |
| --- | --- |
| `ios-ExtOff` | Settings › Sources › Manga: "Run extensions on this iPhone" (beta) off, with the one-time download size (light) |
| `ios-ExtDownloading` | Downloading the runtime: progress, Cancel, signature check (dark) |
| `ios-ExtOn` | On: ready state, runtime version and size, extensions on this iPhone, Remove runtime (dark) |
| `ios-ExtFailed` | Couldn't start (not enough memory): Try again, Download the runtime again; extensions paused (light) |
| `ios-ExtRepo` | A Mihon repository: installed, converting, Install, and one "Not supported on iPhone yet" row (dark) |
| `ios-ExtPaused` | Browse › Manga with paused on-device sources and a Try again banner (dark) |

Light boards use a darker accent (`#9C4E08`) than the current light token (`#B25A0A`), which is 4.29:1 on the
page background and fails 4.5:1.

Status: approved by the owner on 2026-12-14, with the recommendations: the switch stays in Settings › Sources › Manga; light accent text must pass 4.5:1 (#9C4E08 on these boards; the older boards' #B25A0A fails and is a canvas colour, not an app token); unsupported extensions stay visible with a badge. Names, repositories and sizes are examples.
