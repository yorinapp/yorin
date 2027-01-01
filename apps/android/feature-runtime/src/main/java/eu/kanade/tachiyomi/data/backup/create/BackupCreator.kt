package eu.kanade.tachiyomi.data.backup.create

import android.content.Context
import android.net.Uri
import com.hippo.unifile.UniFile
import dev.zacsweers.metro.Assisted
import dev.zacsweers.metro.AssistedFactory
import dev.zacsweers.metro.AssistedInject
import eu.kanade.tachiyomi.data.backup.BackupFileValidator
import eu.kanade.tachiyomi.data.backup.BackupWriter
import eu.kanade.tachiyomi.data.backup.CloudStreamBackup
import eu.kanade.tachiyomi.data.backup.MangaRepoBackup
import eu.kanade.tachiyomi.data.backup.create.creators.AnimeBackupCreator
import eu.kanade.tachiyomi.data.backup.create.creators.CategoriesBackupCreator
import eu.kanade.tachiyomi.data.backup.create.creators.ExtensionStoresBackupCreator
import eu.kanade.tachiyomi.data.backup.create.creators.MangaBackupCreator
import eu.kanade.tachiyomi.data.backup.create.creators.NovelBackupCreator
import eu.kanade.tachiyomi.data.backup.create.creators.PreferenceBackupCreator
import eu.kanade.tachiyomi.data.backup.create.creators.QueueBackupCreator
import eu.kanade.tachiyomi.data.backup.create.creators.SourcesBackupCreator
import eu.kanade.tachiyomi.data.backup.models.Backup
import eu.kanade.tachiyomi.data.backup.models.BackupCategory
import eu.kanade.tachiyomi.data.backup.models.BackupCloudStreamRepo
import eu.kanade.tachiyomi.data.backup.models.BackupExtensionStore
import eu.kanade.tachiyomi.data.backup.models.BackupManga
import eu.kanade.tachiyomi.data.backup.models.BackupMangaRepo
import eu.kanade.tachiyomi.data.backup.models.BackupPreference
import eu.kanade.tachiyomi.data.backup.models.BackupSource
import eu.kanade.tachiyomi.data.backup.models.BackupSourcePreferences
import eu.kanade.tachiyomi.data.backup.models.MediaBackupFields
import eu.kanade.tachiyomi.data.backup.models.ShioriExtras
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.emptyFlow
import kotlinx.serialization.protobuf.ProtoBuf
import logcat.LogPriority
import mihon.app.AppBuildConfig
import mihon.feature.aidoku.AidokuManager
import mihon.feature.hosts.IReaderManager
import mihon.feature.hosts.KotatsuManager
import mihon.feature.hosts.ShosetsuManager
import mihon.feature.jssources.JsExtensionManager
import mihon.feature.media.cloudstream.CloudStreamCompanion
import mihon.feature.translation.TranslationPreferences
import mihon.feature.translation.TranslationSettingsBackup
import okio.buffer
import okio.gzip
import okio.sink
import tachiyomi.core.common.i18n.stringResource
import tachiyomi.core.common.util.system.logcat
import tachiyomi.domain.backup.service.BackupPreferences
import tachiyomi.domain.manga.interactor.GetFavorites
import tachiyomi.domain.manga.model.Manga
import tachiyomi.domain.manga.repository.MangaRepository
import tachiyomi.i18n.MR
import yorin.account.SetupKeys
import java.io.FileOutputStream
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlin.time.Clock

@AssistedInject
class BackupCreator(
    @Assisted private val isAutoBackup: Boolean,
    private val context: Context,
    private val parser: ProtoBuf,
    private val getFavorites: GetFavorites,
    private val backupPreferences: BackupPreferences,
    private val mangaRepository: MangaRepository,
    private val categoriesBackupCreator: CategoriesBackupCreator,
    private val mangaBackupCreator: MangaBackupCreator,
    private val preferenceBackupCreator: PreferenceBackupCreator,
    private val extensionStoresBackupCreator: ExtensionStoresBackupCreator,
    private val sourcesBackupCreator: SourcesBackupCreator,
    private val backupFileValidator: BackupFileValidator,
    private val animeBackupCreator: AnimeBackupCreator,
    private val novelBackupCreator: NovelBackupCreator,
    private val queueBackupCreator: QueueBackupCreator,
    private val jsExtensionManager: JsExtensionManager,
    private val aidokuManager: AidokuManager,
    private val kotatsuManager: KotatsuManager,
    private val shosetsuManager: ShosetsuManager,
    private val ireaderManager: IReaderManager,
    private val cloudStreamCompanion: CloudStreamCompanion,
    private val translationPreferences: TranslationPreferences,
) {
    @AssistedFactory
    fun interface Factory {
        fun create(isAutoBackup: Boolean): BackupCreator
    }

    suspend fun backup(uri: Uri, options: BackupOptions): String {
        var file: UniFile? = null
        try {
            file = if (isAutoBackup) {
                // Get dir of file and create
                val dir = UniFile.fromUri(context, uri)

                // Delete older backups
                dir?.listFiles { _, filename -> FILENAME_REGEX.matches(filename) }
                    .orEmpty()
                    .sortedByDescending { it.name }
                    .drop(MAX_AUTO_BACKUPS - 1)
                    .forEach { it.delete() }

                // Create new file to place backup
                dir?.createFile(getFilename())
            } else {
                UniFile.fromUri(context, uri)
            }

            if (file == null || !file.isFile) {
                throw IllegalStateException(context.stringResource(MR.strings.create_backup_file_error))
            }

            val nonFavoriteManga = if (options.readEntries) mangaRepository.getReadMangaNotInLibrary() else emptyList()
            val backupManga = backupMangas(getFavorites.await() + nonFavoriteManga, options)

            file.openOutputStream()
                .also {
                    // Force overwrite old file
                    (it as? FileOutputStream)?.channel?.truncate(0)
                }
                .sink().gzip().buffer().use {
                    val writer = BackupWriter(it, parser)
                    val sourceIds = mutableSetOf<Long>()
                    backupManga.collect { manga ->
                        writer.writeEntry(manga)
                        sourceIds += manga.source
                    }
                    val animeSourceIds = mutableSetOf<Long>()
                    if (options.media) {
                        animeBackupCreator(options).collect { anime ->
                            writer.writeAnimeEntry(anime)
                            animeSourceIds += anime.source
                        }
                    }
                    val novelSourceIds = mutableSetOf<Long>()
                    if (options.novels) {
                        novelBackupCreator(options).collect { novel ->
                            writer.writeNovelEntry(novel)
                            novelSourceIds += novel.source
                        }
                    }
                    writer.writeMetadata(
                        Backup(
                            backupManga = emptyList(),
                            backupCategories = backupCategories(options),
                            backupSources = backupSources(sourceIds),
                            backupPreferences = backupAppPreferences(options),
                            backupExtensionStores = backupExtensionStores(options),
                            backupSourcePreferences = backupSourcePreferences(options),
                            backupQueue = if (options.libraryEntries) queueBackupCreator() else emptyList(),
                            backupCloudStreamRepos = backupCloudStreamRepos(options),
                        ).apply {
                            if (options.media) animeBackupCreator.fillMetadata(this, animeSourceIds, options)
                            novelBackupCreator.fillMetadata(this, novelSourceIds, options)
                            addMangaRepos(this, options)
                            addTranslationSettings(this, options)
                        },
                    )
                    if (writer.isEmpty) {
                        throw IllegalStateException(context.stringResource(MR.strings.empty_backup_error))
                    }
                }
            val fileUri = file.uri

            // Make sure it's a valid backup file
            backupFileValidator.validate(fileUri)

            if (isAutoBackup) {
                backupPreferences.lastAutoBackupTimestamp.set(Clock.System.now().toEpochMilliseconds())
            }

            return fileUri.toString()
        } catch (e: Exception) {
            logcat(LogPriority.ERROR, e)
            file?.delete()
            throw e
        }
    }

    private suspend fun backupCategories(options: BackupOptions): List<BackupCategory> {
        if (!options.categories) return emptyList()

        return categoriesBackupCreator()
    }

    private fun backupMangas(mangas: List<Manga>, options: BackupOptions): Flow<BackupManga> {
        if (!options.libraryEntries) return emptyFlow()

        return mangaBackupCreator(mangas, options)
    }

    private suspend fun backupSources(sourceIds: Set<Long>): List<BackupSource> {
        return sourcesBackupCreator(sourceIds)
    }

    private fun backupAppPreferences(options: BackupOptions): List<BackupPreference> {
        if (!options.appSettings) return emptyList()

        return preferenceBackupCreator.createApp(includePrivatePreferences = options.privateSettings)
    }

    private suspend fun backupExtensionStores(options: BackupOptions): List<BackupExtensionStore> {
        if (!options.extensionStores) return emptyList()

        return extensionStoresBackupCreator()
    }

    private suspend fun backupCloudStreamRepos(options: BackupOptions): List<BackupCloudStreamRepo> {
        if (!options.extensionStores) return emptyList()
        return CloudStreamBackup.toBackup(cloudStreamCompanion.savedRepositories())
    }

    /** Yorin JS repos, Aidoku source lists, shim repos, Kotatsu parser files, Shosetsu and IReader repositories and the kept rows in `ShioriExtras.mangaRepos` (Mihon's repos are in 106). */
    private fun addMangaRepos(metadata: Backup, options: BackupOptions) {
        if (!options.extensionStores) return
        val all = jsExtensionManager.repositories.value.map {
            BackupMangaRepo(url = it, kind = MangaRepoBackup.YORIN_JS)
        } + aidokuManager.repositories.value.map {
            BackupMangaRepo(url = it, kind = MangaRepoBackup.AIDOKU)
        } + jsExtensionManager.shimRepositories.value.map {
            BackupMangaRepo(url = it.url, kind = it.format)
        } + kotatsuManager.addresses.map {
            BackupMangaRepo(url = it, kind = MangaRepoBackup.KOTATSU)
        } + shosetsuManager.repositories.value.map {
            BackupMangaRepo(url = it, kind = MangaRepoBackup.SHOSETSU)
        } + ireaderManager.repositories.value.map {
            BackupMangaRepo(url = it, kind = MangaRepoBackup.IREADER)
        } + MangaRepoBackup.kept(context)
        // An IReader repository in the shim list and the JVM list is one row.
        val repos = MangaRepoBackup.distinct(all) { SetupKeys.normalize(it) ?: it.trim() }
        if (repos.isEmpty()) return
        val extras = metadata.shioriExtras ?: ShioriExtras(
            formatVersion = MediaBackupFields.EXTRAS_CURRENT_FORMAT_VERSION,
            appId = AnimeBackupCreator.APP_ID,
        )
        metadata.shioriExtras = extras.copy(mangaRepos = repos)
    }

    /** `translation.*` settings in `ShioriExtras.settings`; API keys never. */
    private fun addTranslationSettings(metadata: Backup, options: BackupOptions) {
        if (!options.appSettings) return
        val settings = TranslationSettingsBackup(translationPreferences).toSettings()
        val extras = metadata.shioriExtras ?: ShioriExtras(
            formatVersion = MediaBackupFields.EXTRAS_CURRENT_FORMAT_VERSION,
            appId = AnimeBackupCreator.APP_ID,
        )
        metadata.shioriExtras = extras.copy(settings = extras.settings + settings)
    }

    private suspend fun backupSourcePreferences(options: BackupOptions): List<BackupSourcePreferences> {
        if (!options.sourceSettings) return emptyList()

        return preferenceBackupCreator.createSource(includePrivatePreferences = options.privateSettings)
    }

    companion object {
        private const val MAX_AUTO_BACKUPS: Int = 4
        private val FILENAME_REGEX =
            """${AppBuildConfig.applicationId}_\d{4}-\d{2}-\d{2}_\d{2}-\d{2}.tachibk""".toRegex()

        fun getFilename(): String {
            val date = SimpleDateFormat("yyyy-MM-dd_HH-mm", Locale.ENGLISH).format(Date())
            return "${AppBuildConfig.applicationId}_$date.tachibk"
        }
    }
}
