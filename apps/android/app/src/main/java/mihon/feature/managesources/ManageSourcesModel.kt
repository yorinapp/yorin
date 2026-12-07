package mihon.feature.managesources

/** The segments of Manage sources, matching the app's three modes. */
enum class ManageTab { MANGA, ANIME, MOVIES_TV }

enum class ManageSection { REPOSITORIES, INSTALLED, SERVERS }

/** What a row stands for, which decides how it is removed and where its settings are. */
sealed interface ManagedRef {
    val key: String

    /** An APK extension store (`ExtensionStore.indexUrl`). */
    data class MangaRepo(val indexUrl: String) : ManagedRef {
        override val key get() = "manga-repo:$indexUrl"
    }

    /** A JS source repository (`index.json`). */
    data class JsRepo(val url: String) : ManagedRef {
        override val key get() = "js-repo:$url"
    }

    /** A media source repository (`media.json` or Zangetsu). */
    data class MediaRepo(val url: String) : ManagedRef {
        override val key get() = "media-repo:$url"
    }

    /** A Nuvio/SkyStream plugin repository; removing it removes its providers with it. */
    data class PluginRepo(val url: String) : ManagedRef {
        override val key get() = "plugin-repo:$url"
    }

    /** An installed Aniyomi anime extension (APK), uninstalled through Android's own flow. */
    data class AniyomiExtension(val pkgName: String, val settingsSourceId: Long? = null) : ManagedRef {
        override val key get() = "aniyomi-ext:$pkgName"
    }

    /** A Jellyfin or Emby account. */
    data class MediaServer(val sourceId: Long) : ManagedRef {
        override val key get() = "media-server:$sourceId"
    }

    /** A WebDAV or SMB folder. */
    data class Share(val sourceId: Long) : ManagedRef {
        override val key get() = "share:$sourceId"
    }

    data class SuwayomiServer(val serverId: Long) : ManagedRef {
        override val key get() = "suwayomi:$serverId"
    }

    /** An installed APK extension, uninstalled through Android's own flow. */
    data class MangaExtension(val pkgName: String) : ManagedRef {
        override val key get() = "manga-ext:$pkgName"
    }

    data class JsExtension(val pkg: String) : ManagedRef {
        override val key get() = "js-ext:$pkg"
    }

    data class MediaSource(val sourceId: Long) : ManagedRef {
        override val key get() = "media-source:$sourceId"
    }

    data class StremioAddon(val addonKey: String) : ManagedRef {
        override val key get() = "stremio:$addonKey"
    }

    val isRepository: Boolean get() = this is MangaRepo || this is JsRepo || this is MediaRepo || this is PluginRepo

    /** Uninstalled by Android's own dialog, one confirmation each. */
    val isApk: Boolean get() = this is MangaExtension || this is AniyomiExtension
}

/**
 * One row of Manage sources. [repo] is the repository it came from; [otherRepos] are repositories that can also
 * update it (APK stores sharing a signing key), so it only belongs to [repo] while none of those stay.
 */
data class ManagedItem(
    val ref: ManagedRef,
    val title: String,
    val section: ManageSection,
    val tabs: Set<ManageTab>,
    val subtitle: String = "",
    val repo: ManagedRef? = null,
    val otherRepos: Set<ManagedRef> = emptySet(),
    /** The sources it provides, to find library titles that use them. */
    val sourceIds: Set<Long> = emptySet(),
    val icon: Any? = null,
    /** Shown in red: installed but not loadable. */
    val problem: String? = null,
) {
    fun matches(query: String): Boolean {
        val text = query.trim()
        return text.isEmpty() || title.contains(text, ignoreCase = true) || subtitle.contains(text, ignoreCase = true)
    }
}

object ManageTabs {

    /** Media sources list `type` as anime, movie, tv or series; one without a type is used by Anime browse. */
    fun forMediaTypes(types: Collection<String>): Set<ManageTab> {
        val lower = types.map { it.lowercase() }
        val tabs = buildSet {
            if ("anime" in lower) add(ManageTab.ANIME)
            if (lower.any { it in setOf("movie", "movies", "tv", "series", "show", "shows") }) add(ManageTab.MOVIES_TV)
        }
        return tabs.ifEmpty { setOf(ManageTab.ANIME) }
    }
}

/** A section of one tab: the rows shown and how many are folded away. */
data class ManageSectionState(
    val section: ManageSection,
    val items: List<ManagedItem>,
    val total: Int,
) {
    val hidden: Int get() = total - items.size
}

object ManageSourcesGrouping {

    /** A section folds once it has more than this many rows... */
    const val FOLD_ABOVE = 8

    /** ...and then shows this many until expanded. */
    const val FOLDED_ROWS = 5

    /**
     * The sections of [tab]. Every section shows while not searching, so adding stays one tap away. A search never
     * folds and drops sections without a match.
     */
    fun build(
        items: List<ManagedItem>,
        tab: ManageTab,
        query: String = "",
        expanded: Set<ManageSection> = emptySet(),
    ): List<ManageSectionState> {
        val searching = query.isNotBlank()
        val inTab = items.filter { tab in it.tabs && it.matches(query) }
        return ManageSection.entries.mapNotNull { section ->
            val rows = inTab.filter { it.section == section }
                .sortedWith(compareBy({ it.problem == null }, { it.title.lowercase() }))
            if (searching && rows.isEmpty()) return@mapNotNull null
            val folded = !searching && section !in expanded && rows.size > FOLD_ABOVE
            ManageSectionState(section, if (folded) rows.take(FOLDED_ROWS) else rows, rows.size)
        }
    }
}

object RepoMembership {

    /** Installed rows that came from [repos] and that no remaining repository can update. */
    fun installedFrom(repos: Set<ManagedRef>, items: List<ManagedItem>): List<ManagedItem> =
        items.filter { item ->
            !item.ref.isRepository && item.repo != null && item.repo in repos && (item.otherRepos - repos).isEmpty()
        }

    fun count(repo: ManagedRef, items: List<ManagedItem>): Int = installedFrom(setOf(repo), items).size

    /**
     * For an APK signed with [signatures]: the repository it came from and the other repositories that can update it.
     * Every repository with one of its keys serves it; one that lists it ([listedBy]) is preferred as the owner.
     */
    fun bySigningKey(
        signatures: Collection<String>,
        repos: List<Pair<ManagedRef, String?>>,
        listedBy: Set<ManagedRef> = emptySet(),
    ): Pair<ManagedRef?, Set<ManagedRef>> {
        val signing = repos.filter { (_, key) -> key != null && key in signatures }.map { it.first }
        val owner = signing.firstOrNull { it in listedBy } ?: signing.firstOrNull()
        return owner to (signing.toSet() - setOfNotNull(owner))
    }
}

/** A source in a removal that library titles still use. */
data class LibraryUse(val item: ManagedItem, val sourceId: Long, val titles: Long)

/**
 * What removing a selection does. [items] are the rows picked directly, [cascade] the further installed rows of
 * the picked repositories, removed only when the user keeps "Also remove" on.
 */
data class RemovalPlan(
    val repos: List<ManagedItem>,
    val items: List<ManagedItem>,
    val cascade: List<ManagedItem>,
) {
    val isEmpty: Boolean get() = repos.isEmpty() && items.isEmpty()

    /** Installed rows to remove, before the repositories so nothing is left half-gone if one fails. */
    fun removals(includeCascade: Boolean): List<ManagedItem> = if (includeCascade) items + cascade else items

    /** Every step in order: installed rows, then repositories. */
    fun steps(includeCascade: Boolean): List<ManagedItem> = removals(includeCascade) + repos

    /** APK extensions among the removals: Android asks to confirm each. */
    fun systemUninstalls(includeCascade: Boolean): Int = removals(includeCascade).count { it.ref.isApk }

    /** Sources being removed that library titles use, most used first. Titles stay in the library. */
    fun libraryUse(includeCascade: Boolean, titlesBySource: Map<Long, Long>): List<LibraryUse> =
        removals(includeCascade)
            .flatMap { item -> item.sourceIds.map { id -> LibraryUse(item, id, titlesBySource[id] ?: 0L) } }
            .filter { it.titles > 0 }
            .sortedByDescending { it.titles }

    companion object {

        fun of(selected: Collection<ManagedItem>, all: List<ManagedItem>): RemovalPlan {
            val unique = selected.distinctBy { it.ref }
            val repos = unique.filter { it.ref.isRepository }
            val items = unique.filterNot { it.ref.isRepository }
            val picked = items.mapTo(HashSet()) { it.ref }
            val cascade = RepoMembership.installedFrom(repos.mapTo(HashSet()) { it.ref }, all)
                .filter { it.ref !in picked }
                .distinctBy { it.ref }
            return RemovalPlan(repos, items, cascade)
        }
    }
}
