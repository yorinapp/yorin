package mihon.feature.suggestions

import android.os.Bundle
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import eu.kanade.tachiyomi.ui.base.activity.BaseActivity
import eu.kanade.tachiyomi.util.view.setComposeContent
import yorin.core.capabilities.DeviceCapabilities
import yorin.designsystem.theme.LocalDeviceCapabilities

/**
 * Debug only: the Suggestions section on made-up data. Extras: `state` is `series` (both rows), `sheet` (the tap
 * sheet over it), `seeall` (a full page, `tab` source or recommended), `states` (loading, empty, one site failed, collapsed, one under the other); `tv` is true for the
 * TV look.
 *
 * adb shell am start -n app.yorin.friends.debug/mihon.feature.suggestions.SuggestionsPreviewActivity --es state series
 */
class SuggestionsPreviewActivity : BaseActivity() {

    private val source = RowState.Loaded(
        listOf(
            "Ink & Ember",
            "The Last Lantern",
            "Moonlit Workshop",
            "Glass Garden",
            "Paper Crowns",
            "Clockwork Orchard",
        )
            .mapIndexed { index, title -> SourceCard("/s$index", title, null) },
    )

    private val recommendedCards = listOf(
        RecommendedCard("Brushfire Saga", null, listOf("anilist", "mangaupdates", "myanimelist"), emptyMap(), null, 90),
        RecommendedCard("The Spell Weaver", null, listOf("anilist", "myanimelist"), emptyMap(), null, 60),
        RecommendedCard("Copper Familiar", null, listOf("mangaupdates"), emptyMap(), null, 30),
        RecommendedCard("Atlas of Wands", null, listOf("anilist"), emptyMap(), null, 25),
        RecommendedCard("Rune Bakery", null, listOf("anilist", "mangaupdates"), emptyMap(), null, 20),
    )

    private val marks = LibraryMarks(entries = setOf(1L to "/s2"))

    private fun actions(onOpen: (RecommendedCard) -> Unit = {}) = SuggestionsActions(
        {}, {}, {}, {}, {}, {}, null, {}, onOpen,
    )

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val state = intent.getStringExtra("state") ?: "series"
        val tv = intent.getBooleanExtra("tv", false)
        setComposeContent {
            val capabilities = if (tv) DeviceCapabilities.TvDefault else DeviceCapabilities.MobileDefault
            CompositionLocalProvider(LocalDeviceCapabilities provides capabilities) {
                Column(
                    Modifier
                        .fillMaxSize()
                        .background(MaterialTheme.colorScheme.background)
                        .statusBarsPadding()
                        .then(if (state == "seeall") Modifier else Modifier.verticalScroll(rememberScrollState())),
                ) {
                    when (state) {
                        "seeall" -> SuggestionsSeeAllContent(
                            page = if (intent.getStringExtra("tab") == "source") {
                                SuggestionsSeeAllScreen.Page.SOURCE
                            } else {
                                SuggestionsSeeAllScreen.Page.RECOMMENDED
                            },
                            padding = PaddingValues(top = 56.dp),
                            sourceName = "Example Source",
                            sourceId = 1L,
                            source = SourceFullState(source),
                            recommended = RowState.Loaded(
                                recommendedCards + recommendedCards.take(2).map {
                                    it.copy(title = it.title + " II")
                                },
                                listOf(Suggestions.Provider.MYANIMELIST),
                            ),
                            library = marks,
                            english = false,
                            actions = actions(),
                        )
                        "states" -> {
                            section(RowState.Loading, RowState.Failed, fromOn = true, recommendedOn = false)
                            section(RowState.Empty, RowState.Idle, fromOn = true, recommendedOn = false)
                            section(
                                RowState.Idle,
                                RowState.Loaded(recommendedCards.take(4), listOf(Suggestions.Provider.MYANIMELIST)),
                                fromOn = false,
                                recommendedOn = true,
                            )
                            section(RowState.Idle, RowState.Idle, fromOn = true, recommendedOn = true, expanded = false)
                        }
                        else -> {
                            section(source, RowState.Loaded(recommendedCards), fromOn = true, recommendedOn = true)
                            if (state == "sheet") {
                                RecommendationSheet(
                                    card = recommendedCards.first(),
                                    title = recommendedCards.first().title,
                                    sourceName = "Example Source",
                                    lastAction = SuggestionsHost.ACTION_SOURCE,
                                    modeName = "Manga",
                                    working = false,
                                    onOpenInSource = {},
                                    onSearchAll = {},
                                    onView = {},
                                    onDismiss = {},
                                )
                            }
                        }
                    }
                }
            }
        }
    }

    @androidx.compose.runtime.Composable
    private fun section(
        source: RowState<SourceCard>,
        recommended: RowState<RecommendedCard>,
        fromOn: Boolean,
        recommendedOn: Boolean,
        expanded: Boolean = true,
    ) {
        SuggestionsContent(
            expanded = expanded,
            fromOn = fromOn,
            recommendedOn = recommendedOn,
            sourceName = "Example Source",
            sourceId = 1L,
            source = source,
            recommended = recommended,
            library = marks,
            english = false,
            actions = actions(),
        )
    }
}
