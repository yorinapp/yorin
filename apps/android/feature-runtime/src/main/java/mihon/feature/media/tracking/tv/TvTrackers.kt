package mihon.feature.media.tracking.tv

import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.SingleIn
import eu.kanade.tachiyomi.data.track.simkl.SimklAccount
import eu.kanade.tachiyomi.data.track.simkl.SimklApi
import eu.kanade.tachiyomi.data.track.trakt.TraktAccount
import eu.kanade.tachiyomi.data.track.trakt.TraktApi
import eu.kanade.tachiyomi.network.NetworkHelper
import mihon.app.AppBuildConfig
import tachiyomi.core.common.preference.PreferenceStore

/** The Movies & TV trackers, Trakt and Simkl, with their logins. */
@Inject
@SingleIn(AppScope::class)
class TvTrackers(preferenceStore: PreferenceStore, network: NetworkHelper) {
    val traktAccount = TraktAccount(preferenceStore)
    val simklAccount = SimklAccount(preferenceStore)

    val trakt by lazy { TraktApi(AppBuildConfig.traktClientId, traktAccount, network.client) }
    val simkl by lazy {
        SimklApi(AppBuildConfig.simklClientId, AppBuildConfig.versionName, simklAccount, network.client)
    }

    val tmdb by lazy { TmdbClient(AppBuildConfig.tmdbReadToken, network.client) }
}
