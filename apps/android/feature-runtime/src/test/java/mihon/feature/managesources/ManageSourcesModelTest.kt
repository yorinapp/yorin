package mihon.feature.managesources

import io.kotest.matchers.shouldBe
import mihon.feature.media.cloudstream.CloudStreamModes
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
    fun `CloudStream extensions pick their tabs by type`() {
        val anime = CloudStreamModes.Serves(anime = true, moviesTV = false)
        ManageTabs.forAddon(servesAnime = false, cloudStream = anime) shouldBe setOf(ManageTab.ANIME)
        ManageTabs.forAddon(servesAnime = true, cloudStream = null) shouldBe setOf(ManageTab.ANIME, ManageTab.MOVIES_TV)
        ManageTabs.forAddon(servesAnime = false, cloudStream = null) shouldBe setOf(ManageTab.MOVIES_TV)
        ManageTabs.forCloudStreamRepo(listOf(listOf("AnimeMovie"))) shouldBe setOf(ManageTab.ANIME)
        ManageTabs.forCloudStreamRepo(listOf(listOf("OVA"), listOf("Movie"))) shouldBe
            setOf(ManageTab.ANIME, ManageTab.MOVIES_TV)
        ManageTabs.forCloudStreamRepo(emptyList()) shouldBe setOf(ManageTab.MOVIES_TV)
    }

    @Test
    fun `every section shows while not searching, even empty, so adding stays reachable`() {
        val sections = ManageSourcesGrouping.build(listOf(repo(storeA, "Store A")), ManageTab.MANGA)
        sections.map { it.section } shouldBe ManageSection.entries
        ManageSourcesGrouping.build(listOf(repo(storeA, "Store A")), ManageTab.ANIME)
            .map { it.items.size } shouldBe listOf(0, 0, 0)
    }

    @Test
    fun `installed rows group by repository, long groups start collapsed, broken rows first`() {
        val many = (1..12).map { ext("a$it") } + ext("zz").copy(problem = "Not loaded")
        val few = (1..3).map { ext("b$it", repo = storeB) }
        val items = many + few + repo(storeA, "Store A") + repo(storeB, "Beta") + ext("loose", repo = null)
        val installed = ManageSourcesGrouping.build(items, ManageTab.MANGA)
            .single { it.section == ManageSection.INSTALLED }
        installed.groupHeaders shouldBe true
        installed.folds shouldBe false
        installed.groups.map { it.repoTitle } shouldBe listOf("Beta", "Store A", null)
        installed.groups.map { it.total } shouldBe listOf(3, 13, 1)
        installed.groups[1].collapsed shouldBe true
        installed.items.size shouldBe 4

        val opened = ManageSourcesGrouping.build(items, ManageTab.MANGA, toggledGroups = setOf(storeA.key))
            .single { it.section == ManageSection.INSTALLED }.groups[1]
        opened.items.first().title shouldBe "zz"
        opened.items[1].title shouldBe "a1"
    }

    @Test
    fun `a lone short group shows no header, other sections still fold as a whole`() {
        val items = (1..3).map { ext("e$it") } + (1..12).map { repo(ManagedRef.JsRepo("https://r$it.example"), "R$it") }
        val sections = ManageSourcesGrouping.build(items, ManageTab.MANGA)
        sections.single { it.section == ManageSection.INSTALLED }.groupHeaders shouldBe false
        val repos = sections.single { it.section == ManageSection.REPOSITORIES }
        repos.folds shouldBe true
        repos.items.size shouldBe ManageSourcesGrouping.FOLDED_ROWS
    }

    @Test
    fun `a lone short group stays open even if it was collapsed, a missing repository is named by its host`() {
        val items = (1..3).map { ext("b$it", repo = storeB) }
        val installed = ManageSourcesGrouping.build(items, ManageTab.MANGA, toggledGroups = setOf(storeB.key))
            .single { it.section == ManageSection.INSTALLED }
        installed.items.size shouldBe 3
        installed.groups.single().repoTitle shouldBe "b.example"
    }

    @Test
    fun `a search shows no Show less`() {
        val items = (1..12).map { repo(ManagedRef.JsRepo("https://r$it.example"), "R$it") }
        ManageSourcesGrouping.build(items, ManageTab.MANGA, query = "R", expanded = setOf(ManageSection.REPOSITORIES))
            .single().folds shouldBe false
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
