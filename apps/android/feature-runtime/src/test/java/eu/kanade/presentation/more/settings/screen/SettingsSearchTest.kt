package eu.kanade.presentation.more.settings.screen

import androidx.compose.runtime.Composable
import cafe.adriel.voyager.core.screen.Screen
import eu.kanade.presentation.more.settings.Preference
import io.kotest.matchers.shouldBe
import org.junit.jupiter.api.Test

class SettingsSearchTest {

    private val route = object : Screen {
        override val key = "test-screen"

        @Composable
        override fun Content() {}
    }

    private fun item(title: String) = Preference.PreferenceItem.TextPreference(title = title)

    @Test
    fun `the same title twice gives one result`() {
        val index = listOf(
            SettingsData(
                title = "Reader",
                route = route,
                contents = listOf(
                    item("Books"),
                    item("Books"),
                    Preference.PreferenceGroup("Books", preferenceItems = listOf(item("Books"), item("Books"))),
                ),
            ),
        )

        val results = search(index, "book", isLtr = true)

        results.map { it.listKey() }.distinct().size shouldBe results.size
    }

    @Test
    fun `every result of a search has its own list key`() {
        val index = listOf(
            SettingsData("A", route, listOf(item("Book shelf"), item("Book shelf"))),
            SettingsData("B", route, listOf(item("Book shelf"))),
        )

        val results = search(index, "book", isLtr = true)

        results.map { it.listKey() }.toSet().size shouldBe results.size
    }
}
