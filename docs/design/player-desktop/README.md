# Desktop player redesign

Approved by the maintainer on 2026-12-27. Boards: "Proposed: Player (desktop)" on the Desktop page of the Yorin UI
canvas (https://claude.ai/artifact/JHZTsy99ucpB4Vnz6fycxG#page-desktop). Each `.dc.html` is the board source; each
`.jpg` is its rendering at 1440×900.

| Board | What it shows |
| --- | --- |
| `pp-controls` | Playing with controls shown: one bottom bar, seek preview with the segment name, a tooltip with the shortcut, Skip opening |
| `pp-paused` | Paused: dimmed video, big play button, episode title and description bottom left |
| `pp-episodes` | The side panel, Episodes tab: season picker, thumbnails with progress, Now playing |
| `pp-tracks` | Audio & subs tab: audio, subtitles, Find online, Add a file, Translate, Timing, Look |
| `pp-sources` | Sources tab: quality badge, details, Playing and Didn't answer states, two switches |
| `pp-loading` | Starting a source: which source, which try, Try the next source, Choose a source |
| `pp-error` | Couldn't play: the reason, Try the next source (primary), Choose a source, Copy details |
| `pp-upnext` | Up next card during the credits, and the key feedback notice (volume) |
| `pp-shortcuts` | Keyboard shortcuts sheet (`?`); new: Shift+arrows 1 min, `<` `>` speed, `?` |

Decisions: a click on the video still plays or pauses and a double-click goes full screen; the panel sits over the
video; the player stays dark in both themes, like iOS.
