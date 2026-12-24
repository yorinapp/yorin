package mihon.core.migration.migrations

import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.ContributesIntoSet
import dev.zacsweers.metro.Inject
import eu.kanade.domain.source.service.SourcePreferences
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import mihon.core.migration.Migration
import mihon.core.migration.MigrationContext
import mihon.feature.novels.NovelPreferences
import mihon.feature.sources.SourceChoices

/** Novel plugins hidden from Browse move into the set every source kind shares, which Setup sync carries. */
@Inject
@ContributesIntoSet(AppScope::class)
class NovelHiddenSourcesMigration(
    private val novels: NovelPreferences,
    private val sources: SourcePreferences,
) : Migration {
    override val version: Float = Migration.ALWAYS

    override suspend fun invoke(migrationContext: MigrationContext): Boolean = withContext(Dispatchers.IO) {
        val legacy = novels.hiddenSources.get()
        if (legacy.isNotEmpty()) {
            sources.disabledSources.set(SourceChoices.withLegacyNovelHidden(sources.disabledSources.get(), legacy))
            novels.hiddenSources.set(emptySet())
        }
        true
    }
}
