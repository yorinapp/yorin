# Sources cleanup

One Add repo screen for every format, one row per source whatever its languages, and Settings › Source languages.

- Approved: 2026-12-30, with both default answers: (1) a source opens in the language used last for it, else the first
  of the user's languages; (2) "Show every language" is one setting that syncs across devices.
- Canvas: "Yorin UI", https://claude.ai/code/artifact/8bfb438a-d9e4-4673-8f4f-37f979244471, rows
  "Proposed: Sources cleanup".
- Rules and cases: `contracts/fixtures/sources/language-groups.json`.

| Board | What |
| --- | --- |
| `sc-i-add-dark`, `sc-i-add-light` | iPhone: Add repo, every format |
| `sc-i-add-states` | iPhone: loading, error, already added |
| `sc-i-browse-dark`, `sc-i-browse-light` | iPhone: Sources, one row per source, language menu |
| `sc-i-languages` | iPhone: Settings › Source languages |
| `sc-ipad-add` | iPad: Add repo |
| `sc-a-add`, `sc-a-browse` | Android |
| `sc-d-add`, `sc-d-sources` | Desktop |

The iOS canvas note: every repo kind ends on the one Add screen; a source with no icon in its repo gets a letter
tile; the pick list and Browse show one row per source, "12 languages" instead of 12 rows; Source languages applies
to everything, including extensions installed on the device.
