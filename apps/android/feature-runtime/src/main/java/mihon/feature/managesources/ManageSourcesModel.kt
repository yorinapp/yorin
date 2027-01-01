package mihon.feature.managesources

import mihon.feature.media.cloudstream.CloudStreamModes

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

    /** An Aidoku source list (`index.min.json`). */
    data class AidokuRepo(val url: String) : ManagedRef {
        override val key get() = "aidoku-repo:$url"
    }

    /** A Shosetsu repository (`index.json` with `scripts` and `libraries`). */
    data class ShosetsuRepo(val url: String) : ManagedRef {
        override val key get() = "shosetsu-repo:$url"
    }

    /** An IReader repository (a list of extensions). */
    data class IReaderRepo(val url: String) : ManagedRef {
        override val key get() = "ireader-repo:$url"
    }

    /** A Kotatsu parser file the user added ([file] is its name in the app's storage). */
    data class KotatsuFile(val file: String) : ManagedRef {
        override val key get() = "kotatsu-file:$file"
    }

    /** An installed Shosetsu extension (its numeric id). */
    data class ShosetsuExtension(val id: String) : ManagedRef {
        override val key get() = "shosetsu-ext:$id"
    }

    /** An installed IReader extension (its package). */
    data class IReaderExtension(val pkg: String) : ManagedRef {
        override val key get() = "ireader-ext:$pkg"
    }

    /** A media source repository (`media.json` or Zangetsu). */
    data class MediaRepo(val url: String) : ManagedRef {
        override val key get() = "media-repo:$url"
    }

    /** A Nuvio/SkyStream plugin repository; removing it removes its providers with it. */
    data class PluginRepo(val url: String) : ManagedRef {
        override val key get() = "plugin-repo:$url"
    }

    /** A CloudStream repository, whose extensions run in the CloudStream add-on. */
    data class CloudStreamRepo(val url: String) : ManagedRef {
        override val key get() = "cloudstream-repo:$url"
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

    /** A connected Yorin server: its Mihon sources, Suwayomi sources and CloudStream add-ons. */
    data class YorinServer(val serverId: Long) : ManagedRef {
        override val key get() = "yorin-server:$serverId"
    }

    /** An installed APK extension, uninstalled through Android's own flow. */
    data class MangaExtension(val pkgName: String) : ManagedRef {
        override val key get() = "manga-ext:$pkgName"
    }

    data class JsExtension(val pkg: String) : ManagedRef {
        override val key get() = "js-ext:$pkg"
    }

    /** An installed Aidoku package (`en.example`). */
    data class AidokuExtension(val id: String) : ManagedRef {
        override val key get() = "aidoku-ext:$id"
    }

    data class MediaSource(val sourceId: Long) : ManagedRef {
        override val key get() = "media-source:$sourceId"
    }

    /** An installed Hayase torrent, subtitle or web-seed extension (`hayase.<manifest>.<id>`). */
    data class HayaseSource(val sourceId: String) : ManagedRef {
        override val key get() = "hayase:$sourceId"
    }

    data class StremioAddon(val addonKey: String) : ManagedRef {
        override val key get() = "stremio:$addonKey"
    }

    /** An LNReader plugin repository (`plugins.json`). */
    data class NovelRepo(val url: String) : ManagedRef {
        override val key get() = "novel-repo:$url"
    }

    data class NovelPlugin(val pluginId: String) : ManagedRef {
        override val key get() = "novel-plugin:$pluginId"
    }

    /** An OPDS book server. */
    data class OpdsServer(val sourceId: Long) : ManagedRef {
        override val key get() = "opds:$sourceId"
    }

    val isRepository: Boolean
        get() = this is MangaRepo || this is JsRepo || this is AidokuRepo || this is MediaRepo || this is PluginRepo ||
            this is NovelRepo ||
            this is ShosetsuRepo || this is IReaderRepo ||
            this is CloudStreamRepo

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
    /** Installed but its signature is not trusted yet: the fix is Trust, not a reinstall. */
    val untrusted: Boolean = false,
    /** From a repository Yorin does not check. */
    val unverified: Boolean = false,
    /** The source's own site, for "Open site". */
    val siteUrl: String? = null,
    /** The kinds the one Sources page files it under, for rows the three tabs do not hold (novels, books). */
    val extraKinds: Set<mihon.feature.sources.SourceKind> = emptySet(),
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

    /**
     * A Stremio add-on: a CloudStream extension with known types ([cloudStream]) by `CloudStreamModes`, any other in
     * Movies & TV, and in Anime too when it serves anime ([servesAnime]).
     */
    fun forAddon(servesAnime: Boolean, cloudStream: CloudStreamModes.Serves?): Set<ManageTab> =
        if (cloudStream != null) {
            forModes(cloudStream)
        } else if (servesAnime) {
            setOf(ManageTab.ANIME, ManageTab.MOVIES_TV)
        } else {
            setOf(ManageTab.MOVIES_TV)
        }

    /** A CloudStream repository: every tab one of its extensions lists under; Movies & TV when it has none. */
    fun forCloudStreamRepo(extensionTypes: List<List<String>>): Set<ManageTab> =
        extensionTypes.flatMapTo(HashSet()) { forModes(CloudStreamModes.serves(it)) }
            .ifEmpty { setOf(ManageTab.MOVIES_TV) }

    private fun forModes(serves: CloudStreamModes.Serves): Set<ManageTab> = buildSet {
        if (serves.anime) add(ManageTab.ANIME)
        if (serves.moviesTV) add(ManageTab.MOVIES_TV)
    }
}

/** A section of one tab: the rows shown and how many are folded away. */
data class ManageSectionState(
    val section: ManageSection,
    val items: List<ManagedItem>,
    val total: Int,
    /** The installed section's rows by repository; empty for the other sections, which fold as a whole instead. */
    val groups: List<ManageGroup> = emptyList(),
    /** Opened with "Show all", so it offers "Show less". */
    val expanded: Boolean = false,
) {
    val hidden: Int get() = total - items.size

    /** Whether the section folds as a whole ("Show all"), rather than group by group. */
    val folds: Boolean get() = groups.isEmpty() &&
        (hidden > 0 || (expanded && total > ManageSourcesGrouping.FOLD_ABOVE))

    /** A lone short group needs no header: its rows show as they are. */
    val groupHeaders: Boolean
        get() = groups.size > 1 || (groups.singleOrNull()?.let { it.total > ManageSourcesGrouping.FOLD_ABOVE } == true)
}

/**
 * Installed rows from one repository ([repo], titled [repoTitle] when its row is known), or of one kind when they came
 * from none. [items] is empty while the group is collapsed.
 */
data class ManageGroup(
    val key: String,
    val repo: ManagedRef?,
    val repoTitle: String?,
    val items: List<ManagedItem>,
    val total: Int,
    /** A row of the group, for its kind when it has no repository title. */
    val sample: ManagedItem,
) {
    val collapsed: Boolean get() = items.isEmpty()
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
        toggledGroups: Set<String> = emptySet(),
    ): List<ManageSectionState> {
        val searching = query.isNotBlank()
        val inTab = items.filter { tab in it.tabs && it.matches(query) }
        return ManageSection.entries.mapNotNull { section ->
            val rows = inTab.filter { it.section == section }
                .sortedWith(compareBy({ it.problem == null }, { it.title.lowercase() }))
            if (searching && rows.isEmpty()) return@mapNotNull null
            if (section == ManageSection.INSTALLED) {
                val groups = groups(rows, items, searching, toggledGroups)
                return@mapNotNull ManageSectionState(section, groups.flatMap { it.items }, rows.size, groups)
            }
            val folded = !searching && section !in expanded && rows.size > FOLD_ABOVE
            ManageSectionState(
                section,
                if (folded) rows.take(FOLDED_ROWS) else rows,
                rows.size,
                expanded = !searching && section in expanded,
            )
        }
    }

    /**
     * [rows] by the repository they came from, repositories by name first, then rows without one by kind. A group
     * longer than [FOLD_ABOVE] starts collapsed and a short one open; [toggled] holds the keys the user flipped. A
     * search opens every group.
     */
    private fun groups(
        rows: List<ManagedItem>,
        all: List<ManagedItem>,
        searching: Boolean,
        toggled: Set<String>,
    ): List<ManageGroup> = rows
        .groupBy { it.repo?.key ?: "kind:${it.ref::class.simpleName}" }
        .let { byKey ->
            // A lone short group has no header to reopen it with, so it is always open.
            val lone = byKey.size == 1 && byKey.values.single().size <= FOLD_ABOVE
            byKey.map { (key, members) -> Triple(key, members, lone) }
        }
        .map { (key, members, lone) ->
            val repo = members.first().repo
            val open = searching || lone || (members.size <= FOLD_ABOVE) != (key in toggled)
            ManageGroup(
                key = key,
                repo = repo,
                repoTitle = repo?.let { ref -> all.firstOrNull { it.ref == ref }?.title ?: repoLabel(ref) },
                items = if (open) members else emptyList(),
                total = members.size,
                sample = members.first(),
            )
        }
        .sortedWith(compareBy({ it.repoTitle == null }, { it.repoTitle?.lowercase() }, { it.key }))

    /** A repository no longer in the list, named by its address. */
    private fun repoLabel(ref: ManagedRef): String? {
        val url = when (ref) {
            is ManagedRef.MangaRepo -> ref.indexUrl
            is ManagedRef.JsRepo -> ref.url
            is ManagedRef.AidokuRepo -> ref.url
            is ManagedRef.MediaRepo -> ref.url
            is ManagedRef.PluginRepo -> ref.url
            is ManagedRef.CloudStreamRepo -> ref.url
            is ManagedRef.NovelRepo -> ref.url
            is ManagedRef.ShosetsuRepo -> ref.url
            is ManagedRef.IReaderRepo -> ref.url
            else -> return null
        }
        return runCatching { java.net.URI(url).host }.getOrNull() ?: url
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
