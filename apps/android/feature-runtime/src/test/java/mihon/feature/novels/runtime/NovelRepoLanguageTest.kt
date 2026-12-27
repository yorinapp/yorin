package mihon.feature.novels.runtime

import io.kotest.matchers.shouldBe
import mihon.feature.sources.AvailableSource
import mihon.feature.sources.SourceKind
import mihon.feature.sources.browse.BrowseSourcesPlanner
import org.junit.jupiter.api.Test

/** A plugin repository names languages in words; Browse compares codes. */
class NovelRepoLanguageTest {

    private val repo = "https://repo.invalid/plugins.json"

    private val index = """
        [
          {"id":"a","name":"Alpha","site":"https://a.invalid","lang":"English","version":"1.0.0","url":"a.js"},
          {"id":"b","name":"Beta","site":"https://b.invalid","lang":"English","version":"1.0.0","url":"b.js"},
          {"id":"c","name":"Gamma","site":"https://c.invalid","lang":"Português","version":"1.0.0","url":"c.js"},
          {"id":"d","name":"Delta","site":"https://d.invalid","lang":"日本語","version":"1.0.0","url":"d.js"},
          {"id":"e","name":"Epsilon","site":"https://e.invalid","lang":"Bahasa Indonesia","version":"1.0.0","url":"e.js"},
          {"id":"f","name":"Zeta","site":"https://f.invalid","lang":"fr","version":"1.0.0","url":"f.js"}
        ]
    """.trimIndent()

    @Test
    fun `language names become codes and codes stay`() {
        val codes = NovelRepoParser.parse(repo, index).entries.map { it.languageCode }
        codes shouldBe listOf("en", "en", "pt", "ja", "id", "fr")
        NovelLanguages.code("Multi") shouldBe "all"
        NovelLanguages.code("Klingon") shouldBe "Klingon"
    }

    @Test
    fun `a repository's plugins show in Get more for the user's language`() {
        val available = NovelRepoParser.parse(repo, index).entries.map { entry ->
            AvailableSource(
                id = "novel:${entry.pluginId}",
                name = entry.name,
                lang = entry.languageCode,
                runnable = true,
                installed = false,
                kind = SourceKind.NOVELS,
                repoUrl = entry.repository,
                version = entry.version,
                icon = null,
            )
        }
        val cards = BrowseSourcesPlanner.getMore(available, SourceKind.BOOKS, listOf("en"))
        cards.map { it.repoUrl } shouldBe listOf(repo)
        cards[0].notInstalled shouldBe 2
        cards[0].shown.map { it.name } shouldBe listOf("Alpha", "Beta")
        BrowseSourcesPlanner.installable(available, SourceKind.BOOKS, listOf("en")).size shouldBe 2
    }
}
