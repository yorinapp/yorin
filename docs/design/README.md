# Design

Yorin's UI is designed before it is built (rule YOR-15, skill `yorin:ui-ux`). The working copy lives on the "Yorin
UI" design canvas: one page per app (iPhone & iPad, Android, Android TV, Desktop, Website), each with **Current**
(every shipped screen, dark and light) and **Proposed: <feature>** (boards waiting for approval), plus an **Ideas**
page.

This folder keeps the approved designs with the code, one subfolder per feature:

- `<feature>/` holds the approved boards (`.dc.html` files in the canvas's Design Component format, plus its
  `canvas.json`) and a short README: what was approved, when, and which screens it covers.
- The boards need the canvas runtime to render; read them as specs (markup and inline styles are the layout, the
  script at the bottom holds the sample data).
- When a feature ships, its canvas boards move from Proposed to Current; the copy here stays as the record.

| Folder | What it is |
| --- | --- |
| `desktop-2026-12/` | The desktop "vibrant" redesign (0.1.15) and the first Novels title page |
