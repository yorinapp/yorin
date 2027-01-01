package eu.kanade.domain.extension.interactor

import dev.zacsweers.metro.Inject
import eu.kanade.domain.source.service.SourcePreferences
import eu.kanade.tachiyomi.extension.ExtensionManager
import eu.kanade.tachiyomi.util.system.LocaleHelper
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.onStart
import mihon.feature.media.aniyomi.AniyomiExtensionManager
import mihon.feature.media.runtime.MediaSourceManager
import java.util.Locale

/**
 * Every language the Languages screen offers: what the Mihon, Aniyomi and media repositories list, what is
 * installed, the enabled ones (so they can be turned off) and a base set, so the screen is never empty.
 */
@Inject
class GetExtensionLanguages(
    private val preferences: SourcePreferences,
    private val extensionManager: ExtensionManager,
    private val aniyomi: AniyomiExtensionManager,
    private val media: MediaSourceManager,
) {
    fun subscribe(): Flow<List<String>> {
        val mihon = combine(
            extensionManager.availableExtensionsFlow,
            extensionManager.loadedExtensionsFlow.onStart { emit(emptyList()) },
        ) { available, loaded ->
            available.flatMap { ext -> ext.sources.map { it.lang } + ext.lang } + loaded.map { it.lang }
        }
        val anime = combine(aniyomi.available, aniyomi.installed) { available, installed ->
            available.values.flatten().flatMap { ext -> ext.sources.map { it.lang } + ext.lang } +
                installed.values.map { it.lang }
        }
        val others = media.available.onStart { emit(emptyList()) }.let { available ->
            combine(available, media.installed) { listed, installed ->
                listed.map { it.lang } + installed.orEmpty().values.map { it.entry.lang }
            }
        }
        return combine(preferences.enabledLanguages.changes(), mihon, anime, others) { enabled, a, b, c ->
            merge(enabled, a + b + c, Locale.getDefault().language)
        }
    }

    companion object {
        /** Enabled languages first, then [LocaleHelper.comparator]. Blank codes are dropped. */
        fun merge(enabled: Set<String>, discovered: Collection<String?>, deviceLanguage: String): List<String> {
            return (discovered.asSequence() + enabled + listOf("all", "en", deviceLanguage))
                .filterNotNull()
                .filter { it.isNotBlank() }
                .distinct()
                .sortedWith(compareBy<String> { it !in enabled }.then(LocaleHelper.comparator))
                .toList()
        }
    }
}
