package mihon.feature.media.ui.detail

import androidx.compose.runtime.Composable
import eu.kanade.tachiyomi.ui.player.PlayButton
import mihon.feature.media.core.MediaStream
import mihon.feature.media.core.StreamKind
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource

/**
 * What Play does under "When I press Play", on a title page and a Continue watching card alike (the same rule on
 * iOS and desktop). The remembered source is the title's `MediaPreferences.playSource`: the add-on, source or server
 * (`StreamGroups.provider`) playback last started from.
 */
object PlayPress {

    sealed interface Action {
        /** Open Where to watch, with [note] on top when Play couldn't start from the remembered source. */
        data class Ask(val note: Note? = null) : Action

        /** Start that source's best stream for the episode; never another source's. */
        data class PlayFrom(val source: String) : Action

        data object PlayBest : Action
    }

    sealed interface Note {
        val source: String

        /** "<source> doesn't have this episode". */
        data class Missing(override val source: String) : Note

        /** "<source> couldn't play it". */
        data class Failed(override val source: String) : Note

        /** "No source could play <episode>" (the source field holds the episode label, e.g. "E5"). */
        data class AllFailed(override val source: String) : Note

        /** Continue on: "<source> isn't installed here", so the title plays from the providers that are. */
        data class NotInstalled(override val source: String) : Note
    }

    sealed interface Resolved {
        data class Play(val stream: MediaStream) : Resolved
        data class Ask(val note: Note) : Resolved
    }

    /**
     * [watchingFrom] is the one source "Watching from" names (null for all sources or none): Play starts it, whatever
     * "When I press Play" says, so choosing a source is never followed by asking for one.
     */
    fun decide(
        behavior: PlayButton,
        remembered: String?,
        longPress: Boolean = false,
        watchingFrom: String? = null,
    ): Action = when {
        longPress -> Action.Ask()
        !watchingFrom.isNullOrBlank() -> Action.PlayFrom(watchingFrom)
        behavior == PlayButton.BEST -> Action.PlayBest
        behavior == PlayButton.ASK || remembered.isNullOrBlank() -> Action.Ask()
        else -> Action.PlayFrom(remembered)
    }

    /**
     * The press rule (as on iOS; the stored "When I press Play" value is no longer consulted): long press asks, else
     * a Watching-from source plays, else the remembered last source, else the best match.
     */
    fun press(remembered: String?, longPress: Boolean = false, watchingFrom: String? = null): Action = when {
        longPress -> Action.Ask()
        !watchingFrom.isNullOrBlank() -> Action.PlayFrom(watchingFrom)
        !remembered.isNullOrBlank() -> Action.PlayFrom(remembered)
        else -> Action.PlayBest
    }

    /** [source]'s best stream among the episode's [streams] (as Continue with picks it), or why Where to watch opens. */
    fun resolve(streams: List<MediaStream>, source: String, kind: StreamKind? = null): Resolved =
        StreamPicker.continueWith(streams, source, kind)?.let(Resolved::Play) ?: Resolved.Ask(Note.Missing(source))

    /** The remembered source's streams all failed to start. */
    fun failed(source: String): Action = Action.Ask(Note.Failed(source))

    @Composable
    fun text(note: Note): String = when (note) {
        is Note.Missing -> stringResource(MR.strings.play_press_missing, note.source)
        is Note.Failed -> stringResource(MR.strings.play_press_failed, note.source)
        is Note.AllFailed -> stringResource(MR.strings.play_press_all_failed, note.source)
        is Note.NotInstalled -> stringResource(MR.strings.play_press_not_installed, note.source)
    }
}
