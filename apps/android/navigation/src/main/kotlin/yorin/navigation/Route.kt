package yorin.navigation

import java.io.Serializable

enum class AppSection {
    HOME,
    SEARCH,
    LIBRARY,
    ANIME,
    MOVIES,
    MANGA,
    SOURCES,
    SETTINGS,
}

enum class SettingsSection {
    MAIN,
    APPEARANCE,
    LIBRARY,
    READER,
    WATCHING,
    MEDIA,
    DOWNLOADS,
    TRACKING,
    BROWSE,
    BACKUP,
    SECURITY,
    ADVANCED,
    ABOUT,
    SEARCH,
    DATA,
    TORBOX,
    ACCOUNT,
}

sealed interface Route : Serializable {
    data class Home(val section: AppSection = AppSection.HOME) : Route

    data class MangaDetail(val mangaId: Long, val fromSource: Boolean = false) : Route

    data class MediaDetail(
        val sourceId: Long,
        val url: String,
        val title: String = "",
        val posterUrl: String? = null,
    ) : Route

    data class Search(val query: String = "", val scope: String? = null) : Route

    data class GlobalSearch(val query: String = "", val extensionFilter: String? = null) : Route

    data class Sources(val kind: String? = null, val query: String? = null, val link: String? = null) : Route

    data class Settings(val section: SettingsSection = SettingsSection.MAIN) : Route

    data class CatalogInfo(val sourceId: Long, val catalogId: String, val title: String = "") : Route

    data object DownloadQueue : Route

    data object History : Route

    data object Updates : Route

    data object Categories : Route

    data object BingeQueue : Route

    data object LibrarySections : Route

    data object Account : Route

    data object MigrationConfig : Route

    data object ManageSources : Route

    data object Contributors : Route

    data class NovelDetail(val novelId: Long) : Route

    data class WebView(val url: String, val initialTitle: String? = null, val sourceId: Long? = null) : Route

    data class Reader(val mangaId: Long, val chapterId: Long, val initialPage: Int? = null) : Route

    data class Player(val sourceId: Long, val mediaUrl: String, val episodeUrl: String? = null) : Route

    val isUtilityRoute: Boolean
        get() = when (this) {
            is Sources,
            is Settings,
            is CatalogInfo,
            Categories,
            BingeQueue,
            LibrarySections,
            Account,
            MigrationConfig,
            ManageSources,
            Contributors,
            is NovelDetail,
            is WebView,
            -> true

            is Home,
            is MangaDetail,
            is MediaDetail,
            is Search,
            is GlobalSearch,
            DownloadQueue,
            History,
            Updates,
            is Reader,
            is Player,
            -> false
        }
}
