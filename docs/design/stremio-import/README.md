# Import from Stremio: proposed boards

Proposed boards for `docs/stremio-import.md`, copied from the "Yorin UI" canvas (rows "Proposed: Import from
Stremio" on the iPhone & iPad, Android, Android TV and Desktop pages). `canvas.json` holds those rows' entries;
PNGs in `screenshots/` are headless renders of the same files. All data is synthetic (you@example.com, code 4HO4,
counts only).

| Board | Page | Shows |
| --- | --- | --- |
| `si-iPhoneSettings` | iPhone | Settings › Library: "Import from Stremio" under "Import from trackers"; below the dashed line, the signed-in state (email, Import again, Disconnect) |
| `si-iPhoneLink` | iPhone | Sheet: Sign in on stremio.com, 4-character code, QR, Open stremio.com, Waiting for Stremio…, Cancel, password and not-affiliated footnote |
| `si-iPhonePreview` | iPhone | What was found: 128 movies, 46 shows, 12 anime; 9 in progress; 1,204 episodes; 3 can't be placed; Library, Watch progress, Add-ons (7) on; Import |
| `si-iPhoneResult` | iPhone | Done: added 171, already in library 15, skipped 3 with Show skipped, Done |
| `si-iPhonePreviewLight` | iPhone | `si-iPhonePreview` in the light theme |
| `si-AndroidPreview` | Android | Phone version of the preview |
| `si-TvLink` | Android TV | 1920×1080: code and QR side by side, "Scan with your phone or go to link.stremio.com", D-pad focus on Cancel |
| `si-Desktop` | Desktop | Settings › Tracking with the import dialog at the preview step (Code done, Preview, Result), keyboard focus ring on Import |

Colours are the tokens the neighbouring boards already use (iOS `ios-Ext*`, Android/TV `ys-*`/`cs-*`, desktop
`ys-DesktopSettings`). Accent text passes 4.5:1: iOS light uses `#9C4E08`, as the `ios-Ext*` boards do. On Android,
accent text and the Import button use the canvas's lighter pink `#f06aa5` with dark text (6.3:1), because white on
`#E91E7A` is 4.26:1. `#E91E7A` stays on the switch tracks. The desktop focus ring is the app's `--color-focus`
(dark): `rgb(255 194 122 / 0.55)`, 2 px, offset 2 px.

Status: approved 2026-12-15
