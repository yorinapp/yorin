package mihon.feature.translation

import android.content.Context
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.BindingContainer
import dev.zacsweers.metro.ContributesTo
import dev.zacsweers.metro.Provides
import dev.zacsweers.metro.SingleIn
import eu.kanade.tachiyomi.network.NetworkHelper

@ContributesTo(AppScope::class)
@BindingContainer
object TranslationBindings {

    @Provides
    @SingleIn(AppScope::class)
    fun providesTranslationKeys(context: Context): TranslationKeys = TranslationKeys(context)

    @Provides
    @SingleIn(AppScope::class)
    fun providesDeviceModelManager(
        context: Context,
        network: NetworkHelper,
        prefs: TranslationPreferences,
    ): DeviceModelManager = DeviceModelManager(context, network.client, prefs)

    @Provides
    @SingleIn(AppScope::class)
    fun providesTranslationService(
        context: Context,
        network: NetworkHelper,
        prefs: TranslationPreferences,
        keys: TranslationKeys,
        models: DeviceModelManager,
    ): TranslationService = TranslationService(context, network.client, prefs, keys, models)
}
