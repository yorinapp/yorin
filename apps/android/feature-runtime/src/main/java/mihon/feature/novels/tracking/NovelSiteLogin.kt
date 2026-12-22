package mihon.feature.novels.tracking

import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.webkit.CookieManager
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import eu.kanade.presentation.more.settings.Preference
import eu.kanade.presentation.webview.WebViewScreenContent
import eu.kanade.tachiyomi.data.track.novel.NovelTrackers
import eu.kanade.tachiyomi.data.track.novellist.NovelListApi
import eu.kanade.tachiyomi.data.track.novellist.NovelListAuth
import eu.kanade.tachiyomi.data.track.novelupdates.NovelUpdatesApi
import eu.kanade.tachiyomi.data.track.novelupdates.NovelUpdatesPages
import eu.kanade.tachiyomi.ui.base.activity.BaseActivity
import eu.kanade.tachiyomi.util.system.openInBrowser
import eu.kanade.tachiyomi.util.system.toast
import eu.kanade.tachiyomi.util.view.setComposeContent
import kotlinx.coroutines.delay
import mihon.app.di.appGraph
import mihon.feature.media.tracking.tv.ui.TvTrackerRow
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource

/** The two sites, as the login page and Settings › Tracking know them. */
private enum class NovelSite(val trackerId: Long, val title: String, val loginUrl: String, val cookieUrl: String) {
    NOVEL_UPDATES(
        NovelTrackers.NOVEL_UPDATES,
        NovelUpdatesApi.NAME,
        NovelUpdatesApi.LOGIN_URL,
        NovelUpdatesPages.BASE,
    ),
    NOVELLIST(NovelTrackers.NOVELLIST, NovelListApi.NAME, NovelListApi.LOGIN_URL, NovelListApi.SITE),
    ;

    companion object {
        fun of(trackerId: Long) = entries.first { it.trackerId == trackerId }
    }
}

/**
 * The login page of Novel Updates or NovelList in a WebView. The user logs in on the site's own page; this only reads
 * the session cookie the site sets (never the password) and closes once it is there.
 */
class NovelSiteLoginActivity : BaseActivity() {

    init {
        registerSecureActivity(this)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val site = NovelSite.entries.firstOrNull { it.trackerId == intent.getLongExtra(TRACKER_KEY, 0) }
        if (site == null) {
            finish()
            return
        }
        setComposeContent {
            LaunchedEffect(Unit) {
                // The cookie shows up some time after the page that sets it has loaded
                while (true) {
                    if (accept(site)) {
                        toast(MR.strings.login_success)
                        finish()
                        return@LaunchedEffect
                    }
                    delay(1500)
                }
            }
            WebViewScreenContent(
                onNavigateUp = { finish() },
                initialTitle = site.title,
                url = site.loginUrl,
                // Cloudflare ties its clearance to the browser's identity: the requests use the same one
                defaultUserAgentProvider = {
                    if (site == NovelSite.NOVEL_UPDATES) {
                        NovelUpdatesApi.USER_AGENT
                    } else {
                        appGraph.networkHelper.defaultUserAgentProvider()
                    }
                },
                onShare = {},
                onOpenInBrowser = { openInBrowser(it, forceDefaultBrowser = true) },
                onClearCookies = { CookieManager.getInstance().removeAllCookies(null) },
            )
        }
    }

    /** Keeps the session when the site's cookie is in the WebView. */
    private fun accept(site: NovelSite): Boolean {
        val cookies = runCatching { CookieManager.getInstance().getCookie(site.cookieUrl) }.getOrNull()
        return when (site) {
            NovelSite.NOVEL_UPDATES -> NovelUpdatesPages.isLoggedInCookie(cookies).also {
                if (it) appGraph.novelUpdates.account.save(cookies!!)
            }
            NovelSite.NOVELLIST -> NovelListAuth.tokenFromCookies(cookies)?.also {
                appGraph.novelList.account.save(it)
            } != null
        }
    }

    companion object {
        private const val TRACKER_KEY = "tracker_id"

        fun newIntent(context: Context, trackerId: Long) = Intent(context, NovelSiteLoginActivity::class.java)
            .putExtra(TRACKER_KEY, trackerId)
    }
}

/** Forgets the site's cookies in the WebView, so the next login starts clean. */
private fun clearSiteCookies(site: NovelSite) {
    val manager = CookieManager.getInstance()
    val names = manager.getCookie(site.cookieUrl).orEmpty().split(';').map { it.substringBefore('=').trim() }
    names.filter { it.isNotEmpty() }.forEach { name ->
        manager.setCookie(site.cookieUrl, "$name=; Max-Age=0; Path=/")
    }
    manager.flush()
}

private val NovelUpdatesBrand = Color(0xFF1B6EA8)
private val NovelListBrand = Color(0xFF6D4AFF)

/** Settings › Tracking › Novel sites: Novel Updates and NovelList, logged in through the site's own page. */
@Composable
fun novelSitePreferences(): Preference.PreferenceGroup {
    val context = LocalContext.current
    val graph = remember { context.appGraph }
    return Preference.PreferenceGroup(
        title = stringResource(MR.strings.novels_tracking_sites),
        preferenceItems = listOf(
            siteRow(NovelSite.NOVEL_UPDATES, "NU", NovelUpdatesBrand, graph.novelUpdates.account),
            siteRow(NovelSite.NOVELLIST, "NL", NovelListBrand, graph.novelList.account),
            Preference.PreferenceItem.InfoPreference(stringResource(MR.strings.novels_tracking_sites_info)),
        ),
    )
}

private fun siteRow(
    site: NovelSite,
    initials: String,
    color: Color,
    account: eu.kanade.tachiyomi.data.track.novel.WebLoginAccount,
) = Preference.PreferenceItem.CustomPreference(title = site.title) {
    val context = LocalContext.current
    val loggedIn by account.loggedIn.collectAsState()
    TvTrackerRow(
        name = site.title,
        initials = initials,
        color = color,
        loggedIn = loggedIn,
        username = "",
        onLogIn = { context.startActivity(NovelSiteLoginActivity.newIntent(context, site.trackerId)) },
        onLogOut = {
            account.logout()
            clearSiteCookies(site)
        },
    )
}
