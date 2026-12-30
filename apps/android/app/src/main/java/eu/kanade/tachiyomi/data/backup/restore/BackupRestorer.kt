package eu.kanade.tachiyomi.data.backup.restore

import android.content.Context
import android.net.Uri
import dev.zacsweers.metro.Assisted
import dev.zacsweers.metro.AssistedFactory
import dev.zacsweers.metro.AssistedInject
import eu.kanade.tachiyomi.data.backup.BackupDecoder
import eu.kanade.tachiyomi.data.backup.BackupNotifier
import eu.kanade.tachiyomi.data.backup.CloudStreamBackup
import eu.kanade.tachiyomi.data.backup.MangaRepoBackup
import eu.kanade.tachiyomi.data.backup.models.Backup
import eu.kanade.tachiyomi.data.backup.models.BackupCategory
import eu.kanade.tachiyomi.data.backup.models.BackupExtensionStore
import eu.kanade.tachiyomi.data.backup.models.BackupMangaRepo
import eu.kanade.tachiyomi.data.backup.models.BackupPreference
import eu.kanade.tachiyomi.data.backup.models.BackupSource
import eu.kanade.tachiyomi.data.backup.models.BackupSourcePreferences
import eu.kanade.tachiyomi.data.backup.restore.restorers.AnimeRestorer
import eu.kanade.tachiyomi.data.backup.restore.restorers.CategoriesRestorer
import eu.kanade.tachiyomi.data.backup.restore.restorers.ExtensionStoreRestorer
import eu.kanade.tachiyomi.data.backup.restore.restorers.MangaRestorer
import eu.kanade.tachiyomi.data.backup.restore.restorers.NovelRestorer
import eu.kanade.tachiyomi.data.backup.restore.restorers.PreferenceRestorer
import eu.kanade.tachiyomi.data.download.DownloadCache
import eu.kanade.tachiyomi.util.system.createFileInCacheDir
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.chunked
import kotlinx.coroutines.launch
import logcat.LogPriority
import mihon.feature.aidoku.AidokuManager
import mihon.feature.common.utils.seriesKey
import mihon.feature.hosts.IReaderManager
import mihon.feature.hosts.KotatsuManager
import mihon.feature.hosts.ShosetsuManager
import mihon.feature.jssources.JsExtensionManager
import mihon.feature.media.cloudstream.CloudStreamCompanion
import mihon.feature.queue.BingeQueue
import mihon.feature.translation.TranslationPreferences
import mihon.feature.translation.TranslationSettingsBackup
import tachiyomi.core.common.i18n.stringResource
import tachiyomi.core.common.util.system.logcat
import tachiyomi.domain.source.repository.StubSourceRepository
import tachiyomi.domain.source.service.SourceManager
import tachiyomi.i18n.MR
import yorin.account.SetupKeys
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.concurrent.CopyOnWriteArrayList
import kotlin.concurrent.atomics.AtomicInt
import kotlin.concurrent.atomics.ExperimentalAtomicApi
import kotlin.concurrent.atomics.incrementAndFetch

@OptIn(ExperimentalAtomicApi::class)
@AssistedInject
class BackupRestorer(
    @Assisted private val notifier: BackupNotifier,
    @Assisted private val isSync: Boolean,
    private val context: Context,
    private val downloadCache: DownloadCache,
    private val categoriesRestorer: CategoriesRestorer,
    private val preferenceRestorer: PreferenceRestorer,
    private val extensionStoreRestorer: ExtensionStoreRestorer,
    private val jsExtensionManager: JsExtensionManager,
    private val aidokuManager: AidokuManager,
    private val kotatsuManager: KotatsuManager,
    private val shosetsuManager: ShosetsuManager,
    private val ireaderManager: IReaderManager,
    private val mangaRestorer: MangaRestorer,
    private val backupDecoder: BackupDecoder,
    private val sourceManager: SourceManager,
    private val stubSourceRepository: StubSourceRepository,
    private val animeRestorer: AnimeRestorer,
    private val novelRestorer: NovelRestorer,
    private val bingeQueue: BingeQueue,
    private val cloudStreamCompanion: CloudStreamCompanion,
    private val translationPreferences: TranslationPreferences,
) {

    @AssistedFactory
    fun interface Factory {
        fun create(notifier: BackupNotifier, isSync: Boolean): BackupRestorer
    }

    private var restoreAmount = 0
    private val restoreProgress = AtomicInt(0)
    private val errors = CopyOnWriteArrayList<Pair<Date, String>>()

    /**
     * Mapping of source ID to source name from backup data
     */
    private var sourceMapping: Map<Long, String> = emptyMap()

    suspend fun restore(uri: Uri, options: RestoreOptions) {
        val startTime = System.currentTimeMillis()

        restoreFromFile(uri, options)

        // Invalidate download cache to ensure UI reflects any restored downloads
        if (options.libraryEntries) {
            try {
                downloadCache.invalidateCache()
            } catch (e: Exception) {
                logcat(LogPriority.ERROR, e) { "Failed to invalidate download cache after restore" }
            }
        }

        val time = System.currentTimeMillis() - startTime

        val logFile = writeErrorLog()

        notifier.showRestoreComplete(
            time,
            errors.size,
            logFile.parent,
            logFile.name,
            isSync,
        )
    }

    private suspend fun restoreFromFile(uri: Uri, options: RestoreOptions) {
        val (entryCount, backup, animeEntryCount) = backupDecoder.decodeMetadata(uri)

        // Store source mapping for error messages
        val backupMaps = backup.backupSources
        sourceMapping = backupMaps.associate { it.sourceId to it.name }

        if (options.libraryEntries) {
            restoreSourceNames(backupMaps)
            restoreAmount += entryCount
        }
        if (options.categories) {
            restoreAmount += 1
        }
        if (options.appSettings) {
            restoreAmount += 1
        }
        if (options.extensionStores) {
            restoreAmount += backup.backupExtensionStores.size
        }
        if (options.sourceSettings) {
            restoreAmount += 1
        }
        if (options.media) {
            restoreAmount += animeEntryCount
        }
        if (options.novels) {
            restoreAmount += backup.backupNovels.size
        }

        coroutineScope {
            val restoreCategoriesJob = if (options.categories) {
                restoreCategories(backup.backupCategories)
            } else {
                null
            }
            val restorePreferencesJob = if (options.appSettings) {
                backup.shioriExtras?.let { TranslationSettingsBackup(translationPreferences).restore(it.settings) }
                restoreAppPreferences(
                    backup.backupPreferences,
                    backup.backupCategories.takeIf { options.categories },
                    restoreCategoriesJob,
                )
            } else {
                null
            }
            if (options.libraryEntries && backup.backupQueue.isNotEmpty()) {
                // After the app preferences, which carry the queue too: the two queues are merged
                launch {
                    restorePreferencesJob?.join()
                    bingeQueue.merge(backup.backupQueue.map { seriesKey(it.source, it.url) to it.dailyCount })
                }
            }
            if (options.sourceSettings) {
                restoreSourcePreferences(backup.backupSourcePreferences)
            }
            if (options.libraryEntries) {
                restoreManga(
                    uri,
                    if (options.categories) backup.backupCategories else emptyList(),
                    restoreCategoriesJob,
                )
            }
            if (options.extensionStores) {
                restoreExtensionStores(backup.backupExtensionStores)
                restoreMangaRepos(
                    MangaRepoBackup.lift(
                        backup.shioriExtras?.mangaRepos.orEmpty(),
                        backup.shioriExtras?.mediaSourceRepos.orEmpty(),
                    ).first,
                )
                if (backup.backupCloudStreamRepos.isNotEmpty()) {
                    cloudStreamCompanion.restoreRepositories {
                        CloudStreamBackup.merge(it, backup.backupCloudStreamRepos)
                    }
                }
            }
            if (options.media) {
                restoreAnime(uri, backup)
            }
            if (options.novels) {
                restoreNovels(backup)
            }

            // TODO: optionally trigger online library + tracker update
        }
    }

    // Without a stub, a source that isn't installed has no name for the next backup to write
    private suspend fun restoreSourceNames(backupSources: List<BackupSource>) {
        backupSources
            .filter { it.name.isNotBlank() }
            .filter {
                sourceManager.get(it.sourceId) == null && stubSourceRepository.getStubSource(it.sourceId) == null
            }
            .forEach { stubSourceRepository.upsertStubSource(it.sourceId, lang = "", name = it.name) }
    }

    private fun CoroutineScope.restoreCategories(backupCategories: List<BackupCategory>) = launch {
        ensureActive()
        categoriesRestorer(backupCategories)

        val progress = restoreProgress.incrementAndFetch()
        notifier.showRestoreProgress(
            context.stringResource(MR.strings.categories),
            progress,
            restoreAmount,
            isSync,
        )
    }

    private fun CoroutineScope.restoreManga(
        uri: Uri,
        backupCategories: List<BackupCategory>,
        categoriesRestoreJob: Job?,
    ) = launch {
        categoriesRestoreJob?.join()

        backupDecoder.decodeEntries(uri)
            .chunked(100)
            .collect { chunk ->
                val restoredAsBatch = try {
                    ensureActive()
                    mangaRestorer.restore(chunk, backupCategories)
                    true
                } catch (e: Exception) {
                    ensureActive()
                    logcat(LogPriority.WARN, e) { "Batch restore failed, retrying entry by entry" }
                    false
                }

                if (restoredAsBatch) {
                    restoreProgress.addAndFetch(chunk.size)
                } else {
                    chunk.forEach {
                        ensureActive()

                        try {
                            mangaRestorer.restore(listOf(it), backupCategories)
                        } catch (e: Exception) {
                            ensureActive()
                            val sourceName = sourceMapping[it.source] ?: it.source.toString()
                            errors.add(Date() to "${it.title} [$sourceName]: ${e.message}")
                        }

                        restoreProgress.incrementAndFetch()
                    }
                }

                notifier.showRestoreProgress(chunk.last().title, restoreProgress.load(), restoreAmount, isSync)
            }
    }

    private fun CoroutineScope.restoreAnime(uri: Uri, backup: Backup) = launch {
        animeRestorer.restore(
            entries = backupDecoder.decodeAnimeEntries(uri),
            backupCategories = backup.backupAnimeCategories,
            extras = backup.shioriExtras,
            onError = { anime, e ->
                val sourceName = backup.backupAnimeSources.find { it.sourceId == anime.source }?.name
                    ?.takeIf { it.isNotBlank() }
                    ?: anime.source.toString()
                errors.add(Date() to "${anime.title} [$sourceName]: ${e.message}")
            },
        ) { anime ->
            notifier.showRestoreProgress(anime.title, restoreProgress.incrementAndFetch(), restoreAmount, isSync)
        }
    }

    private fun CoroutineScope.restoreNovels(backup: Backup) = launch {
        novelRestorer.restore(
            entries = backup.backupNovels,
            backupCategories = backup.backupNovelCategories,
            extras = backup.shioriExtras,
            onError = { novel, e ->
                val sourceName = backup.backupNovelSources.find { it.sourceId == novel.source }?.name
                    ?.takeIf { it.isNotBlank() }
                    ?: novel.source.toString()
                errors.add(Date() to "${novel.title} [$sourceName]: ${e.message}")
            },
        ) { novel ->
            notifier.showRestoreProgress(novel.title, restoreProgress.incrementAndFetch(), restoreAmount, isSync)
        }
    }

    private fun CoroutineScope.restoreAppPreferences(
        preferences: List<BackupPreference>,
        categories: List<BackupCategory>?,
        categoriesRestoreJob: Job?,
    ) = launch {
        ensureActive()
        categoriesRestoreJob?.join()
        preferenceRestorer.restoreApp(
            preferences,
            categories,
        )

        val progress = restoreProgress.incrementAndFetch()
        notifier.showRestoreProgress(
            context.stringResource(MR.strings.app_settings),
            progress,
            restoreAmount,
            isSync,
        )
    }

    private fun CoroutineScope.restoreSourcePreferences(preferences: List<BackupSourcePreferences>) = launch {
        ensureActive()
        preferenceRestorer.restoreSource(preferences)

        val progress = restoreProgress.incrementAndFetch()
        notifier.showRestoreProgress(
            context.stringResource(MR.strings.source_settings),
            progress,
            restoreAmount,
            isSync,
        )
    }

    /** The repos in `ShioriExtras.mangaRepos`, merged into their lists (unrun kinds kept): one address is one repo, none removed. */
    private fun restoreMangaRepos(repos: List<BackupMangaRepo>) {
        val merged = MangaRepoBackup.merge(
            backup = repos,
            local = jsExtensionManager.repositories.value.map { it to MangaRepoBackup.YORIN_JS } +
                aidokuManager.repositories.value.map { it to MangaRepoBackup.AIDOKU } +
                jsExtensionManager.shimRepositories.value.map { it.url to it.format } +
                kotatsuManager.addresses.map { it to MangaRepoBackup.KOTATSU } +
                shosetsuManager.repositories.value.map { it to MangaRepoBackup.SHOSETSU } +
                ireaderManager.repositories.value.map { it to MangaRepoBackup.IREADER } +
                MangaRepoBackup.kept(context).map { it.url to it.kind },
            runs = MangaRepoBackup.RUNS,
            key = { SetupKeys.normalize(it) ?: it.trim() },
        )
        val added = merged.added
        // Kinds this build doesn't run are kept and written back in the next backups.
        MangaRepoBackup.keep(context, merged.kept)
        jsExtensionManager.restoreRepositories(added.filter { it.kind == MangaRepoBackup.YORIN_JS }.map { it.url })
        aidokuManager.restoreRepositories(added.filter { it.kind == MangaRepoBackup.AIDOKU }.map { it.url })
        kotatsuManager.restore(added.filter { it.kind == MangaRepoBackup.KOTATSU }.map { it.url })
        shosetsuManager.restoreRepositories(added.filter { it.kind == MangaRepoBackup.SHOSETSU }.map { it.url })
        // An IReader repository goes to both stores: the JVM host runs its APK and JAR entries, the shim its JS ones.
        ireaderManager.restoreRepositories(added.filter { it.kind == MangaRepoBackup.IREADER }.map { it.url })
        jsExtensionManager.restoreShimRepositories(
            added.filter { it.kind in MangaRepoBackup.SHIMS }
                .map { JsExtensionManager.ShimRepoRef(it.kind, it.url) },
        )
    }

    private fun CoroutineScope.restoreExtensionStores(
        backupExtensionStores: List<BackupExtensionStore>,
    ) = launch {
        backupExtensionStores
            .chunked(100)
            .forEach { chunk ->
                chunk.forEach {
                    ensureActive()

                    try {
                        extensionStoreRestorer(it)
                    } catch (e: Exception) {
                        errors.add(Date() to "Error Adding Repo: ${it.name} : ${e.message}")
                    }

                    restoreProgress.incrementAndFetch()
                }
                notifier.showRestoreProgress(
                    context.stringResource(MR.strings.extensionStores),
                    restoreProgress.load(),
                    restoreAmount,
                    isSync,
                )
            }
    }

    private fun writeErrorLog(): File {
        try {
            if (errors.isNotEmpty()) {
                val file = context.createFileInCacheDir("mihon_restore_error.txt")
                val sdf = SimpleDateFormat("yyyy-MM-dd HH:mm:ss.SSS", Locale.getDefault())

                file.bufferedWriter().use { out ->
                    errors.forEach { (date, message) ->
                        out.write("[${sdf.format(date)}] $message\n")
                    }
                }
                return file
            }
        } catch (_: Exception) {
            // Empty
        }
        return File("")
    }
}
