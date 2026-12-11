package mihon.feature.titlepage

import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.platform.LocalContext
import eu.kanade.domain.ui.UiPreferences
import mihon.app.di.appGraph
import tachiyomi.presentation.core.util.collectAsState

/** A page's (or the editor's) layout, read from and written to the preferences; views using it follow every change. */
class TitleLayoutState(
    private val preferences: UiPreferences,
    val kind: TitlePageKind,
    val layout: TitlePageLayout,
    val sameForEveryType: Boolean,
) {

    fun update(change: (TitlePageLayout) -> TitlePageLayout) = write(change(layout))

    /** Switching on makes this kind's layout the shared one. */
    fun setSameForEveryType(on: Boolean) {
        if (on && !sameForEveryType) {
            preferences.titlePagesShared.set(TitlePageLayout.encode(layout))
        } else if (!on && sameForEveryType) {
            // Switching off keeps the edits made while it was on in this kind
            preferences.titlePageOwn(kind).set(TitlePageLayout.encode(layout))
        }
        preferences.titlePagesSame.set(on)
    }

    fun reset() = write(TitlePageLayout.defaults(kind))

    private fun write(value: TitlePageLayout) {
        val json = TitlePageLayout.encode(value)
        if (sameForEveryType) preferences.titlePagesShared.set(json) else preferences.titlePageOwn(kind).set(json)
    }
}

@Composable
fun rememberTitleLayout(kind: TitlePageKind): TitleLayoutState {
    val preferences = LocalContext.current.appGraph.uiPreferences
    val own = remember(kind) { preferences.titlePageOwn(kind) }
    val same by preferences.titlePagesSame.collectAsState()
    val shared by preferences.titlePagesShared.collectAsState()
    val ownJson by own.collectAsState()
    val layout = remember(same, shared, ownJson, kind) {
        TitlePageLayout.decode(if (same) shared else ownJson, kind)
    }
    return TitleLayoutState(preferences, kind, layout, same)
}
