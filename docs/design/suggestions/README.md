# Suggestions boards

The approved boards for the series page's **Suggestions** section (From <source> + Recommended). Spec:
`docs/suggestions.md`. The originals are on the "Yorin UI" canvas; this folder is the copy that stays with the repo.

## Approval

Approved by the maintainer on 2026-12-29 on the Yorin UI canvas (https://claude.ai/artifact/JHZTsy99ucpB4Vnz6fycxG),
rows "Proposed: Suggestions (From the source + Recommended)" on the iPhone & iPad, Android, Android TV and Desktop
pages: every board listed below.

Decisions:

1. **iPad** uses the iPad title page's side panel with the same two rows; it has no board of its own.
2. **Desktop** opens a small menu on a tapped recommendation, not a sheet (`d-sugg-menu`).
3. **See all** opens on the row it was tapped from (From <source> or Recommended).

Added with the approval ("make it optional", "make it nice"):

- **Optional:** Settings get a **Suggestions** switch (on by default) and one switch per row, **From the source** and
  **Recommended**. A row that is off is not shown or loaded; with both off the section is gone. The section's
  collapsed or expanded state is remembered.
- **Polish:** skeleton cards while loading, covers fade in, no spinners; an **In library** mark on titles already in
  the library; a failed row shows one line with **Retry** (per row, the other row stays); nothing loads until the
  section is visible (and expanded).

## mockups/

`.dc.html` files in the canvas's Design Component format (one artboard each; they need the canvas runtime to render,
so read them as specs: markup and inline styles are the layout, the script at the bottom holds sample data and
interactions). `canvas.json` is the canvas layout at version `1798536171-3dbc` (positions and titles; the
Suggestions boards are the `*-sugg-*` entries). No uploaded image assets are used: covers are drawn placeholders, the
only external references are Google Fonts (Inter, Outfit) and the canvas `support.js`.

| Platform | Board | What it is |
| --- | --- | --- |
| iPhone | `i-iphone-sugg-series.dc.html` | Series page with both rows (dark) |
| iPhone | `i-iphone-sugg-series-light.dc.html` | Series page (light) |
| iPhone | `i-iphone-sugg-sheet.dc.html` | Opening a recommendation (sheet) |
| iPhone | `i-iphone-sugg-seeall.dc.html` | See all |
| iPhone | `i-iphone-sugg-states.dc.html` | States: loading, empty, one provider failed, collapsed |
| iPad | none | Same rows in the iPad title page's side panel (decision 1) |
| Android | `a-phone-sugg-series.dc.html` | Series page, long press (dark) |
| Android | `a-phone-sugg-series-light.dc.html` | Series page (light) |
| Android | `a-phone-sugg-sheet.dc.html` | Opening a recommendation (bottom sheet) |
| Android | `a-phone-sugg-seeall.dc.html` | See all |
| Android | `a-phone-sugg-states.dc.html` | States: loading, empty, one site failed, collapsed |
| Android TV | `a-tv-sugg-series.dc.html` | Series page |
| Android TV | `a-tv-sugg-sheet.dc.html` | Opening a recommendation (side panel, focus on Open) |
| Android TV | `a-tv-sugg-seeall.dc.html` | See all (focus on the first card) |
| Android TV | `a-tv-sugg-states.dc.html` | States: loading, empty, one site failed with Retry focused |
| Desktop | `d-sugg-title.dc.html` | Title page (dark) |
| Desktop | `d-sugg-title-light.dc.html` | Title page (light) |
| Desktop | `d-sugg-menu.dc.html` | Menu on a recommendation (decision 2) |
| Desktop | `d-sugg-seeall.dc.html` | See all |
| Desktop | `d-sugg-states.dc.html` | States (dark) |
| Desktop | `d-sugg-states-light.dc.html` | States (light) |

The Flutter app builds from the iPhone boards (and the Android/TV boards for its Android look and TV focus).
