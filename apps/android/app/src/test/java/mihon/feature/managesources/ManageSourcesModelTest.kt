package mihon.feature.managesources

import io.kotest.matchers.shouldBe
import org.junit.jupiter.api.Test

class ManageSourcesModelTest {

    private val storeA = ManagedRef.MangaRepo("https://a.example/index.min.json")
    private val storeB = ManagedRef.MangaRepo("https://b.example/index.min.json")
    private val mediaRepo = ManagedRef.MediaRepo("https://m.example/media.json")

    private fun repo(ref: ManagedRef, title: String, tabs: Set<ManageTab> = setOf(ManageTab.MANGA)) =
        ManagedItem(ref, title, ManageSection.REPOSITORIES, tabs)

    private fun ext(
        pkg: String,
        repo: ManagedRef? = storeA,
        other: Set<ManagedRef> = emptySet(),
        ids: Set<Long> = setOf(pkg.hashCode().toLong()),
        section: ManageSection = ManageSection.INSTALLED,
    ) = ManagedItem(
        ManagedRef.MangaExtension(pkg),
        pkg,
        section,
        setOf(ManageTab.MANGA),
        repo = repo,
        otherRepos = other,
        sourceIds = ids,
    )

    @Test
    fun `media types pick their tabs, untyped sources go to anime`() {
        ManageTabs.forMediaTypes(listOf("anime")) shouldBe setOf(ManageTab.ANIME)
        ManageTabs.forMediaTypes(listOf("Movie", "TV")) shouldBe setOf(ManageTab.MOVIES_TV)
        ManageTabs.forMediaTypes(listOf("anime", "movie")) shouldBe setOf(ManageTab.ANIME, ManageTab.MOVIES_TV)
        ManageTabs.forMediaTypes(emptyList()) shouldBe setOf(ManageTab.ANIME)
    }

    @Test
    fun `every section shows while not searching, even empty, so adding stays reachable`() {
        val sections = ManageSourcesGrouping.build(listOf(repo(storeA, "Store A")), ManageTab.MANGA)
        sections.map { it.section } shouldBe ManageSection.entries
        ManageSourcesGrouping.build(listOf(repo(storeA, "Store A")), ManageTab.ANIME)
            .map { it.items.size } shouldBe listOf(0, 0, 0)
    }

    @Test
    fun `long sections fold until expanded, broken rows first, then by title`() {
        val many = (1..12).map { ext("ext$it") } + ext("zz").copy(problem = "Not loaded")
        val folded = ManageSourcesGrouping.build(many, ManageTab.MANGA).single { it.section == ManageSection.INSTALLED }
        folded.items.size shouldBe ManageSourcesGrouping.FOLDED_ROWS
        folded.total shouldBe 13
        folded.hidden shouldBe 8
        folded.items.first().title shouldBe "zz"
        folded.items[1].title shouldBe "ext1"

        val open = ManageSourcesGrouping.build(many, ManageTab.MANGA, expanded = setOf(ManageSection.INSTALLED))
            .single { it.section == ManageSection.INSTALLED }
        open.items.size shouldBe 13
    }

    @Test
    fun `search matches title and subtitle, never folds and drops empty sections`() {
        val items = (1..12).map { ext("ext$it") } + repo(storeA, "Store A") +
            ext("other").copy(subtitle = "1.4 · EN · ext-like")
        val sections = ManageSourcesGrouping.build(items, ManageTab.MANGA, query = "EXT")
        sections.map { it.section } shouldBe listOf(ManageSection.INSTALLED)
        sections.single().items.size shouldBe 13
    }

    @Test
    fun `an installed row belongs to its repository unless another remaining store can update it`() {
        val own = ext("own")
        val shared = ext("shared", other = setOf(storeB))
        val elsewhere = ext("elsewhere", repo = storeB)
        val unknown = ext("unknown", repo = null)
        val items = listOf(repo(storeA, "A"), repo(storeB, "B"), own, shared, elsewhere, unknown)

        RepoMembership.installedFrom(setOf(storeA), items) shouldBe listOf(own)
        RepoMembership.installedFrom(setOf(storeA, storeB), items) shouldBe listOf(own, shared, elsewhere)
        RepoMembership.count(storeB, items) shouldBe 1
    }

    @Test
    fun `removing a repository plans its sources, servers included, and library use`() {
        val a = ext("a", ids = setOf(1L))
        val b = ext("b", ids = setOf(2L, 3L))
        val server = ext("suwayomi", ids = setOf(9L), section = ManageSection.SERVERS)
        val media = ManagedItem(
            ManagedRef.MediaSource(42L),
            "Media",
            ManageSection.INSTALLED,
            setOf(ManageTab.ANIME),
            repo = mediaRepo,
            sourceIds = setOf(42L),
        )
        val repoA = repo(storeA, "A")
        val all = listOf(repoA, repo(mediaRepo, "M", setOf(ManageTab.ANIME)), a, b, server, media)

        val plan = RemovalPlan.of(listOf(repoA, a), all)
        plan.repos shouldBe listOf(repoA)
        plan.items shouldBe listOf(a)
        plan.cascade shouldBe listOf(b, server)
        plan.steps(includeCascade = true).map { it.title } shouldBe listOf("a", "b", "suwayomi", "A")
        plan.steps(includeCascade = false).map { it.title } shouldBe listOf("a", "A")
        plan.systemUninstalls(includeCascade = true) shouldBe 3

        val counts = mapOf(1L to 2L, 3L to 7L, 42L to 5L)
        plan.libraryUse(includeCascade = true, counts).map { it.sourceId to it.titles } shouldBe
            listOf(3L to 7L, 1L to 2L)
        plan.libraryUse(includeCascade = false, counts).map { it.sourceId } shouldBe listOf(1L)
    }

    @Test
    fun `a plain item selection has no cascade`() {
        val a = ext("a")
        val plan = RemovalPlan.of(listOf(a, a), listOf(repo(storeA, "A"), a))
        plan.items shouldBe listOf(a)
        plan.cascade shouldBe emptyList()
        plan.repos shouldBe emptyList()
    }

    @Test
    fun `an aniyomi extension belongs to the repository signing it, preferring the one listing it`() {
        val animeA = ManagedRef.MediaRepo("https://a.example/anime/index.min.json")
        val animeB = ManagedRef.MediaRepo("https://b.example/anime/index.min.json")
        val unsigned = ManagedRef.MediaRepo("https://c.example/media.json")
        val repos = listOf(animeA to "key1", animeB to "key1", unsigned to null)

        RepoMembership.bySigningKey(listOf("key1"), repos) shouldBe (animeA to setOf(animeB))
        RepoMembership.bySigningKey(listOf("key1"), repos, listedBy = setOf(animeB)) shouldBe (animeB to setOf(animeA))
        RepoMembership.bySigningKey(listOf("other"), repos) shouldBe (null to emptySet())
    }

    @Test
    fun `removing an aniyomi repository plans its apks, and servers are removed with their sources`() {
        val animeRepo = ManagedRef.MediaRepo("https://a.example/anime/index.min.json")
        val apk = ManagedItem(
            ManagedRef.AniyomiExtension("eu.kanade.tachiyomi.animeextension.en.sample", settingsSourceId = 5L),
            "Sample",
            ManageSection.INSTALLED,
            setOf(ManageTab.ANIME),
            repo = animeRepo,
            sourceIds = setOf(5L),
        )
        val jellyfin = ManagedItem(
            ManagedRef.MediaServer(77L),
            "Home",
            ManageSection.SERVERS,
            setOf(ManageTab.ANIME, ManageTab.MOVIES_TV),
            sourceIds = setOf(77L),
        )
        val suwayomi = ManagedItem(
            ManagedRef.SuwayomiServer(3L),
            "Suwayomi",
            ManageSection.SERVERS,
            setOf(ManageTab.MANGA),
            sourceIds = setOf(31L, 32L),
        )
        val repoRow = repo(animeRepo, "Anime", setOf(ManageTab.ANIME))
        val all = listOf(repoRow, apk, jellyfin, suwayomi)

        val plan = RemovalPlan.of(listOf(repoRow, jellyfin, suwayomi), all)
        plan.cascade shouldBe listOf(apk)
        plan.items shouldBe listOf(jellyfin, suwayomi)
        plan.steps(includeCascade = true).map { it.title } shouldBe listOf("Home", "Suwayomi", "Sample", "Anime")
        plan.systemUninstalls(includeCascade = true) shouldBe 1
        plan.systemUninstalls(includeCascade = false) shouldBe 0
        plan.libraryUse(includeCascade = true, mapOf(77L to 4L, 32L to 2L, 5L to 1L))
            .map { it.item.title to it.titles } shouldBe listOf("Home" to 4L, "Suwayomi" to 2L, "Sample" to 1L)
    }

    @Test
    fun `plugin repositories are repositories without installed rows of their own`() {
        val plugins = ManagedRef.PluginRepo("https://p.example/manifest.json")
        plugins.isRepository shouldBe true
        val row = repo(plugins, "Plugins", setOf(ManageTab.MOVIES_TV))
        RemovalPlan.of(listOf(row), listOf(row)).cascade shouldBe emptyList()
        ManageSourcesGrouping.build(listOf(row), ManageTab.MOVIES_TV).first().items shouldBe listOf(row)
    }
}
