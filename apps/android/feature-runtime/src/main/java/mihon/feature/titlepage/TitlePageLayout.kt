package mihon.feature.titlepage

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import java.text.Normalizer

/** The kinds of title page that have a layout of their own. */
enum class TitlePageKind { MANGA, ANIME, MOVIES, BOOKS }

/** How the button bar under the title looks. */
enum class TitleBarStyle(val maxButtons: Int) {
    /** One capsule, the buttons side by side with hairline dividers. */
    CONNECTED(5),

    /** A card per button, the label under the icon. */
    TILES(4),

    /** Round buttons with the label under. */
    COMPACT(5),
}

/** The colour of the bar's icons and labels: the theme's accent, or the text colour for every glyph. */
enum class TitleIconColor { THEME, WHITE }

/** The actions a button in the bar can run. [id] is also the id of the same entry in the ⋯ menu. */
enum class TitleAction(val id: String) {
    LIBRARY("library"),
    TRACKING("tracking"),
    WEB_VIEW("webView"),
    SHARE("share"),
    TRAILER("trailer"),
    DOWNLOAD("download"),
    INTERVAL("interval"),
    NOTES("notes"),
    ;

    companion object {
        /** The actions a kind of page can show, in the order the Add menu lists them. */
        fun available(kind: TitlePageKind): List<TitleAction> = when (kind) {
            TitlePageKind.MANGA -> listOf(LIBRARY, TRACKING, WEB_VIEW, SHARE, DOWNLOAD, INTERVAL, NOTES)
            TitlePageKind.ANIME -> listOf(LIBRARY, TRACKING, WEB_VIEW, SHARE)
            TitlePageKind.MOVIES -> listOf(LIBRARY, TRACKING, TRAILER, WEB_VIEW, SHARE)
            TitlePageKind.BOOKS -> listOf(LIBRARY, TRACKING, WEB_VIEW, SHARE, DOWNLOAD)
        }
    }
}

/** The ids of the ⋯ menu entries each kind of page has, in their default order; a page leaves out those that don't apply. */
object TitleMenuIds {
    private val video = listOf(
        "refresh",
        "markWatched",
        "editCategories",
        "tracking",
        "matchAniList",
        "recommend",
        "share",
        "openBrowser",
    )

    fun forKind(kind: TitlePageKind): List<String> = when (kind) {
        TitlePageKind.MANGA -> listOf(
            "refresh",
            "editCategories",
            "migrate",
            "suggestions",
            "recommendations",
            "share",
            "suggest",
            "recommend",
            "notes",
            "download",
        )
        TitlePageKind.ANIME -> video.toMutableList().apply {
            addAll(indexOf("recommend"), listOf("suggestions", "recommendations"))
        }
        TitlePageKind.MOVIES -> video
        TitlePageKind.BOOKS -> listOf(
            "webView", "searchElsewhere", "details", "unlink", "editCategories", "refresh", "markRead",
            "bookFiles", "markAs", "share", "download",
        )
    }
}

/** How one kind of title page is laid out: the button bar, the top right, the ⋯ menu and the title. */
@Serializable
data class TitlePageLayout(
    val barStyle: TitleBarStyle = TitleBarStyle.CONNECTED,
    val iconColor: TitleIconColor = TitleIconColor.THEME,
    /** The bar's buttons in order; the bar shows those that apply to the title, up to the style's maximum. */
    val barButtons: List<TitleAction> = listOf(TitleAction.LIBRARY, TitleAction.TRACKING, TitleAction.WEB_VIEW),
    /** Share sits next to ⋯ at the top right, and leaves the bar. */
    val topShare: Boolean = true,
    /** ⋯ entries the reader hid, and the order they chose; entries not listed keep their default place after. */
    val menuHidden: List<String> = emptyList(),
    val menuOrder: List<String> = emptyList(),
    /** A second title under the name, when the title has another one. */
    val showOtherTitle: Boolean = true,
) {

    /** The bar's buttons for a page that offers [available], in the chosen order, cut to what the style fits. */
    fun shownButtons(available: Set<TitleAction>): List<TitleAction> =
        barButtons.filter { it in available && !(topShare && it == TitleAction.SHARE) }.take(barStyle.maxButtons)

    /** The ⋯ entries to show, in order: [defaults] arranged by [menuOrder], without hidden ones and the action entries, which [pinned] lists. */
    fun menuItems(defaults: List<String>): List<String> =
        arranged(defaults.filter { !isAction(it) }).filter { it !in menuHidden }

    /** [defaults] in the chosen order, hidden ones included: the saved order first, entries it doesn't know after. */
    fun arranged(defaults: List<String>): List<String> =
        menuOrder.filter { it in defaults } + defaults.filter { it !in menuOrder }

    companion object {
        /** Library · Tracking · WebView everywhere, with the Trailer for movies and TV; Share is at the top right. */
        fun defaults(kind: TitlePageKind): TitlePageLayout = when (kind) {
            TitlePageKind.MOVIES -> TitlePageLayout(
                barButtons = listOf(
                    TitleAction.LIBRARY,
                    TitleAction.TRACKING,
                    TitleAction.TRAILER,
                    TitleAction.WEB_VIEW,
                ),
            )
            else -> TitlePageLayout()
        }

        /** Connected puts the label beside the icon up to three buttons, and under it for four or five. */
        fun labelsBeside(count: Int): Boolean = count <= 3

        fun isAction(id: String): Boolean = TitleAction.entries.any { it.id == id }

        /** The actions the ⋯ menu carries at its top: every one not in the bar, and not Share while it is at the top right. */
        fun pinned(inBar: List<TitleAction>, topShare: Boolean): List<TitleAction> {
            val taken = taken(inBar, topShare)
            return TitleAction.entries.filter { it.id !in taken }
        }

        /** [full] with the elements of [shown] replaced, in their places, by [reordered]; the others keep theirs. */
        fun <T> merged(full: List<T>, shown: List<T>, reordered: List<T>): List<T> {
            val shownSet = shown.toSet()
            val next = reordered.iterator()
            return full.map { if (it in shownSet && next.hasNext()) next.next() else it }
        }

        /** Menu entries that live elsewhere on the page: the bar's actions, and Share at the top right. */
        fun taken(inBar: List<TitleAction>, topShare: Boolean): Set<String> =
            inBar.map { it.id }.toSet() + if (topShare) setOf(TitleAction.SHARE.id) else emptySet()

        /** The second title to show under [shown]: [other] when it is switched on and really differs. */
        fun otherTitle(shown: String, other: String?, enabled: Boolean): String? {
            if (!enabled || other == null) return null
            val clean = other.trim()
            return clean.takeIf { it.isNotEmpty() && fold(it) != fold(shown) }
        }

        private fun fold(value: String): String =
            Normalizer.normalize(value.trim(), Normalizer.Form.NFD)
                .replace(Regex("\\p{Mn}+"), "")
                .lowercase()

        private val json = Json {
            ignoreUnknownKeys = true
            encodeDefaults = true
        }

        /** Reads leniently: an unknown action or value, or a missing field, falls back by itself; the layout is never reset. */
        fun decode(raw: String, kind: TitlePageKind): TitlePageLayout {
            val obj = runCatching { json.parseToJsonElement(raw) as? JsonObject }.getOrNull()
                ?: return defaults(kind)
            val base = defaults(kind)
            fun strings(key: String): List<String>? =
                (obj[key] as? JsonArray)?.mapNotNull { (it as? JsonPrimitive)?.takeIf { p -> p.isString }?.content }
            fun bool(key: String): Boolean? = (obj[key] as? JsonPrimitive)?.booleanOrNull
            fun text(key: String): String? = (obj[key] as? JsonPrimitive)?.takeIf { it.isString }?.content
            return TitlePageLayout(
                barStyle = TitleBarStyle.entries.firstOrNull { it.name == text("barStyle") } ?: base.barStyle,
                iconColor = TitleIconColor.entries.firstOrNull { it.name == text("iconColor") } ?: base.iconColor,
                barButtons = strings("barButtons")
                    ?.mapNotNull { id -> TitleAction.entries.firstOrNull { it.name == id } }
                    ?.distinct()
                    ?: base.barButtons,
                topShare = bool("topShare") ?: base.topShare,
                menuHidden = strings("menuHidden") ?: base.menuHidden,
                menuOrder = strings("menuOrder") ?: base.menuOrder,
                showOtherTitle = bool("showOtherTitle") ?: base.showOtherTitle,
            )
        }

        fun encode(layout: TitlePageLayout): String = json.encodeToString(layout)
    }
}
