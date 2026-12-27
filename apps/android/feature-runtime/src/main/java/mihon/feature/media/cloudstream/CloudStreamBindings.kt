package mihon.feature.media.cloudstream

import android.content.Context
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.BindingContainer
import dev.zacsweers.metro.ContributesTo
import dev.zacsweers.metro.Provides
import dev.zacsweers.metro.SingleIn
import eu.kanade.tachiyomi.extension.ExtensionManager
import eu.kanade.tachiyomi.network.NetworkHelper
import eu.kanade.tachiyomi.util.system.isNightlyBuildType
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch
import mihon.app.AppBuildConfig
import mihon.core.metro.AppCoroutineScope
import mihon.feature.media.stremio.StremioAddonManager
import tachiyomi.core.common.preference.PreferenceStore
import java.io.File

@ContributesTo(AppScope::class)
@BindingContainer
object CloudStreamBindings {

    @Provides
    @SingleIn(AppScope::class)
    fun providesCloudStreamUrls(): CloudStreamUrls = CloudStreamUrls()

    @Provides
    @SingleIn(AppScope::class)
    fun providesCloudStreamAddonTypes(): CloudStreamAddonTypes = CloudStreamAddonTypes()

    @Provides
    @SingleIn(AppScope::class)
    fun providesCloudStreamCompanion(
        context: Context,
        network: NetworkHelper,
        addons: StremioAddonManager,
        extensions: ExtensionManager,
        @AppCoroutineScope scope: CoroutineScope,
        preferences: PreferenceStore,
        types: CloudStreamAddonTypes,
    ): CloudStreamCompanion = CloudStreamCompanion(
        context = context,
        client = network.client,
        addons = addons,
        extensions = extensions,
        scope = scope,
        directory = File(context.filesDir, "cloudstream"),
        nightly = AppBuildConfig.yorinNightly || isNightlyBuildType,
        preferences = preferences,
    ).also { companion ->
        // The companion's installed extensions decide their add-ons' Browse modes (CloudStreamModes).
        scope.launch { companion.state.collect { types.setCompanion(it.repos) } }
    }
}
