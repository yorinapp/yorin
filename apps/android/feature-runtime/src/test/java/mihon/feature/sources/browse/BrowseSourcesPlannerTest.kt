package mihon.feature.sources.browse

import io.kotest.matchers.shouldBe
import mihon.feature.sources.AvailableSource
import mihon.feature.sources.SourceKind
import org.junit.jupiter.api.Test

class BrowseSourcesPlannerTest {

    private data class Row(
        override val key: String,
        override val name: String,
        override val lang: String,
        override val pinned: Boolean = false,
        override val lastUsed: Boolean = false,
    ) : Listed

    private val rows = listOf(
        Row("1", "Zeta", "en"),
        Row("2", "alpha", "en"),
        Row("3", "Yoru", "ja", pinned = true),
        Row("4", "Kumo", "en", lastUsed = true),
        Row("5", "Hikari", "en", pinned = true, lastUsed = true),
        Row("6", "Mixed", ""),
        Row("7", "Home", "suwayomi:Home server"),
    )

    @Test
    fun `last used then pinned then language groups, each source once`() {
        val plan = planOf(rows, "", ViewOptions())
        plan.lastUsed.map { it.key } shouldBe listOf("5", "4")
        plan.pinned.map { it.key } shouldBe listOf("3")
        plan.groups.map { it.lang } shouldBe listOf("suwayomi:Home server", "en", "")
        plan.groups[1].rows.map { it.name } shouldBe listOf("alpha", "Zeta")
        plan.flat shouldBe null
    }

    @Test
    fun `hidden sections fold their sources into the list below`() {
        val plan = planOf(rows, "", ViewOptions(lastUsed = false, pinned = false))
        plan.lastUsed shouldBe emptyList()
        plan.pinned shouldBe emptyList()
        plan.groups.first { it.lang == "en" }.rows.map { it.name } shouldBe
            listOf("alpha", "Hikari", "Kumo", "Zeta")
        plan.groups.first { it.lang == "ja" }.rows.map { it.name } shouldBe listOf("Yoru")
    }

    @Test
    fun `one list is A to Z without the language groups`() {
        val plan = planOf(rows, "", ViewOptions(groupByLanguage = false))
        plan.groups shouldBe emptyList()
        plan.flat!!.map { it.name } shouldBe listOf("alpha", "Home", "Mixed", "Zeta")
    }

    @Test
    fun `search filters every section`() {
        val plan = planOf(rows, " ku", ViewOptions())
        plan.lastUsed.map { it.name } shouldBe listOf("Kumo")
        plan.pinned shouldBe emptyList()
        plan.groups shouldBe emptyList()
        planOf(rows, "nothing", ViewOptions()).isEmpty shouldBe true
    }

    private fun planOf(list: List<Row>, query: String, options: ViewOptions) =
        BrowseSourcesPlanner.plan(list, query, options)

    private fun offered(
        id: String,
        repo: String,
        lang: String = "en",
        kind: SourceKind = SourceKind.ANIME,
        installed: Boolean = false,
        popular: Boolean = false,
        runnable: Boolean = true,
    ) = AvailableSource(
        id = id,
        name = "Source $id",
        lang = lang,
        runnable = runnable,
        installed = installed,
        kind = kind,
        repoUrl = repo,
        version = "1",
        icon = null,
        popular = popular,
    )

    @Test
    fun `get more makes a card per repository, the biggest first and open with three sources`() {
        val available = listOf(
            offered("a1", "https://a.example/r", popular = true),
            offered("a2", "https://a.example/r"),
            offered("a3", "https://a.example/r", lang = "ja"),
            offered("a4", "https://a.example/r"),
            offered("a5", "https://a.example/r", installed = true),
            offered("b1", "https://b.example/r"),
            offered("b2", "https://b.example/r", lang = "fr"),
            offered("m1", "https://b.example/r", kind = SourceKind.MANGA),
        )
        val cards = BrowseSourcesPlanner.getMore(available, SourceKind.ANIME, listOf("en", "ja"))
        cards.map { it.repoUrl } shouldBe listOf("https://a.example/r", "https://b.example/r")
        cards[0].notInstalled shouldBe 4
        cards[0].languages shouldBe listOf("en", "ja")
        cards[0].expanded shouldBe true
        cards[0].shown.map { it.id } shouldBe listOf("a1", "a2", "a4")
        cards[1].notInstalled shouldBe 1
        cards[1].expanded shouldBe false
        cards[1].shown shouldBe emptyList()
    }

    @Test
    fun `get more skips repositories with nothing to install in your languages and sources that cannot run`() {
        val available = listOf(
            offered("a1", "https://a.example/r", lang = "fr"),
            offered("b1", "https://b.example/r", runnable = false),
            offered("c1", "https://c.example/r", installed = true),
        )
        BrowseSourcesPlanner.getMore(available, SourceKind.ANIME, listOf("en")) shouldBe emptyList()
    }

    @Test
    fun `get more reads books from the plugin repositories and filters by name`() {
        val available = listOf(
            offered("n1", "https://n.example/p", kind = SourceKind.NOVELS),
            offered("n2", "https://n.example/p", kind = SourceKind.NOVELS),
        )
        BrowseSourcesPlanner.getMore(available, SourceKind.BOOKS, listOf("en"))[0].notInstalled shouldBe 2
        BrowseSourcesPlanner.getMore(available, SourceKind.BOOKS, listOf("en"), "n2")[0].notInstalled shouldBe 1
    }
}
