package mihon.feature.sources.browse

import io.kotest.matchers.shouldBe
import mihon.feature.managesources.ManageSection
import mihon.feature.managesources.ManageTab
import mihon.feature.managesources.ManagedItem
import mihon.feature.managesources.ManagedRef
import mihon.feature.media.ui.MediaMode
import mihon.feature.sources.AvailableSource
import mihon.feature.sources.SourceKind
import mihon.feature.sources.SourceUpdate
import org.junit.jupiter.api.Test

class SourcesSettingsPlannerTest {

    private val url = "https://repo.example/index.json"
    private val repo = ManagedItem(
        ManagedRef.MediaRepo(url),
        "Example Repo",
        ManageSection.REPOSITORIES,
        setOf(ManageTab.ANIME, ManageTab.MOVIES_TV),
    )

    private fun offered(id: String, kind: SourceKind, installed: Boolean = false, runnable: Boolean = true) =
        AvailableSource(id, "S$id", "en", runnable, installed, kind, url, "1", null)

    private fun installedItem(id: Long, tab: ManageTab) = ManagedItem(
        ManagedRef.MediaSource(id),
        "I$id",
        ManageSection.INSTALLED,
        setOf(tab),
        repo = repo.ref,
    )

    @Test
    fun `sections follow the order of the modes that are on`() {
        SourcesSettingsPlanner.sections(setOf(MediaMode.NOVELS, MediaMode.MANGA, MediaMode.MOVIES_TV)) shouldBe
            listOf(MediaMode.MANGA, MediaMode.MOVIES_TV, MediaMode.NOVELS)
    }

    @Test
    fun `repository progress counts one kind only`() {
        val available = listOf(
            offered("1", SourceKind.ANIME, installed = true),
            offered("2", SourceKind.ANIME),
            offered("3", SourceKind.ANIME, runnable = false),
            offered("4", SourceKind.MOVIES_TV),
        )
        val items = listOf(repo, installedItem(1, ManageTab.ANIME), installedItem(4, ManageTab.MOVIES_TV))
        val updates = listOf(SourceUpdate(ManagedRef.MediaSource(1).key, "I1"))
        val anime = SourcesSettingsPlanner.repoProgress(repo, url, MediaMode.ANIME, available, items, updates)
        anime shouldBe RepoProgress(installed = 1, offered = 2, updates = 1)
        anime.fraction shouldBe 0.5f
        SourcesSettingsPlanner.repoProgress(repo, url, MediaMode.MOVIES_TV, available, items, updates) shouldBe
            RepoProgress(installed = 0, offered = 1, updates = 0)
    }

    @Test
    fun `a repository that lists nothing falls back to what is installed from it`() {
        val items = listOf(repo, installedItem(1, ManageTab.ANIME))
        val progress = SourcesSettingsPlanner.repoProgress(repo, url, MediaMode.ANIME, emptyList(), items, emptyList())
        progress shouldBe RepoProgress(installed = 1, offered = 0, updates = 0)
        progress.fraction shouldBe 0f
    }
}
