package mihon.core.migration.migrations

import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.ContributesIntoSet
import dev.zacsweers.metro.Inject
import eu.kanade.domain.source.service.SourcePreferences
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import mihon.core.migration.Migration
import mihon.core.migration.MigrationContext
import mihon.feature.browse.modern.BrowseStylePreferences
import mihon.feature.media.ui.MediaMode
import mihon.feature.sources.SourceChoices

/** Modern Browse's own anime and add-on pins move into the shared pinned set, once. */
@Inject
@ContributesIntoSet(AppScope::class)
class ModernPinsMigration(
    private val style: BrowseStylePreferences,
    private val sources: SourcePreferences,
) : Migration {
    override val version: Float = Migration.ALWAYS

    override suspend fun invoke(migrationContext: MigrationContext): Boolean = withContext(Dispatchers.IO) {
        val moved = mutableSetOf<String>()
        for (mode in listOf(MediaMode.ANIME, MediaMode.MOVIES_TV)) {
            val own = style.layout(mode).pinned
            if (own.isEmpty()) continue
            own.mapTo(moved) { if (mode == MediaMode.MOVIES_TV) SourceChoices.addonId(it).toString() else it }
            style.update(mode) { it.copy(pinned = emptyList()) }
        }
        if (moved.isNotEmpty()) sources.pinnedSources.set(sources.pinnedSources.get() + moved)
        true
    }
}
