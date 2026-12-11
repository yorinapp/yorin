# Customizable title pages (iOS first)

Approved by the maintainer on 2026-12-11 on the "Yorin UI" canvas
(https://claude.ai/artifact/JHZTsy99ucpB4Vnz6fycxG, iPhone page, row "Proposed: Customizable title pages").
Prompted by a user's mock-up: one connected glass button bar, Share next to ⋯ at the top right, white icons, and the
other title under the name.

The `.dc.html` files are the canvas artboards (inline styles are the layout; they need the canvas runtime to render).
The `.png` files are local renders of the same boards.

| Board | What it is |
| --- | --- |
| `hdr-Connected` | The new default: one glass bar (Library · Tracking · WebView), Share + ⋯ in one capsule at the top right, the other title under the name |
| `hdr-Styles` | Bar styles: Tiles (today's look), Connected (up to 3, label beside the icon; 4–5 put labels under), Compact (round buttons, up to 5); icon colour Theme or White (an active button keeps the accent) |
| `hdr-Edit` | Customize in place (⋯ › Customize page): − badges remove buttons, a tray adds Download, Select chapters or Edit to the bar or the top right, the ⋯ menu's items reorder or hide, the style switches |
| `hdr-Settings` | Settings › Appearance › Title pages: Manga / Anime / Movies / Books with a live preview, bar style, icons, labels, the bar's buttons in order, the top right Share button, the ⋯ menu's items, Show other title, Details, Same for every type, Reset |
| `hdr-Light` | A movie (4 buttons incl. Trailer) in the light theme with white (text-colour) icons |

Decisions: each type keeps its own layout (Same for every type copies one everywhere); Connected is the new default,
Tiles stays; Show other title appears only when the source or a tracker has a second title.
