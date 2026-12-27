package mihon.feature.titlepage

import androidx.compose.ui.graphics.vector.ImageVector
import dev.icerock.moko.resources.StringResource
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Download
import mihon.icons.materialsymbols.rounded.EditNote
import mihon.icons.materialsymbols.rounded.Favorite
import mihon.icons.materialsymbols.rounded.HourglassEmpty
import mihon.icons.materialsymbols.rounded.Public
import mihon.icons.materialsymbols.rounded.Share
import mihon.icons.materialsymbols.rounded.SmartDisplay
import mihon.icons.materialsymbols.rounded.Sync
import tachiyomi.i18n.MR

val TitleAction.labelRes: StringResource
    get() = when (this) {
        TitleAction.LIBRARY -> MR.strings.label_library
        TitleAction.TRACKING -> MR.strings.manga_tracking_tab
        TitleAction.WEB_VIEW -> MR.strings.action_web_view
        TitleAction.SHARE -> MR.strings.action_share
        TitleAction.TRAILER -> MR.strings.media_trailer
        TitleAction.DOWNLOAD -> MR.strings.manga_download
        TitleAction.INTERVAL -> MR.strings.title_page_update_interval
        TitleAction.NOTES -> MR.strings.action_notes
    }

val TitleAction.icon: ImageVector
    get() = when (this) {
        TitleAction.LIBRARY -> MaterialSymbols.Rounded.Favorite
        TitleAction.TRACKING -> MaterialSymbols.Rounded.Sync
        TitleAction.WEB_VIEW -> MaterialSymbols.Rounded.Public
        TitleAction.SHARE -> MaterialSymbols.Rounded.Share
        TitleAction.TRAILER -> MaterialSymbols.Rounded.SmartDisplay
        TitleAction.DOWNLOAD -> MaterialSymbols.Rounded.Download
        TitleAction.INTERVAL -> MaterialSymbols.Rounded.HourglassEmpty
        TitleAction.NOTES -> MaterialSymbols.Rounded.EditNote
    }

val TitlePageKind.labelRes: StringResource
    get() = when (this) {
        TitlePageKind.MANGA -> MR.strings.media_mode_manga
        TitlePageKind.ANIME -> MR.strings.media_mode_anime
        TitlePageKind.MOVIES -> MR.strings.media_mode_movies_tv
        TitlePageKind.BOOKS -> MR.strings.media_mode_novels
    }

val TitleBarStyle.labelRes: StringResource
    get() = when (this) {
        TitleBarStyle.CONNECTED -> MR.strings.title_page_style_connected
        TitleBarStyle.TILES -> MR.strings.title_page_style_tiles
        TitleBarStyle.COMPACT -> MR.strings.title_page_style_compact
    }

val TitleIconColor.labelRes: StringResource
    get() = when (this) {
        TitleIconColor.THEME -> MR.strings.title_page_icons_theme
        TitleIconColor.WHITE -> MR.strings.title_page_icons_white
    }

/** What a ⋯ menu entry is called in the editor, by its id (see [TitleMenuIds]). */
fun titleMenuLabel(id: String): StringResource = when (id) {
    "refresh" -> MR.strings.action_webview_refresh
    "editCategories" -> MR.strings.action_edit_categories
    "migrate" -> MR.strings.action_migrate
    "suggestions" -> MR.strings.suggestions
    "recommendations" -> MR.strings.suggestions_recommendations
    "share" -> MR.strings.action_share
    "suggest" -> MR.strings.friends_suggest_to_friend
    "recommend" -> MR.strings.account_recommend
    "notes" -> MR.strings.action_notes
    "download" -> MR.strings.manga_download
    "markWatched" -> MR.strings.media_mark_all_watched
    "tracking" -> MR.strings.manga_tracking_tab
    "matchAniList" -> MR.strings.media_match_anilist
    "openBrowser" -> MR.strings.action_open_in_browser
    "webView" -> MR.strings.action_open_in_web_view
    "searchElsewhere" -> MR.strings.novels_search_elsewhere
    "details" -> MR.strings.novels_details_find_menu
    "unlink" -> MR.strings.novels_details_unlink
    "markRead" -> MR.strings.novels_mark_all_read
    "bookFiles" -> MR.strings.novels_download_book
    "markAs" -> MR.strings.title_page_mark_as_kind
    else -> MR.strings.label_more
}
