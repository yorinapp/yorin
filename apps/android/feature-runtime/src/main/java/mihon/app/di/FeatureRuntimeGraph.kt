package mihon.app.di

import android.content.Context
import cafe.adriel.voyager.core.screen.Screen
import dev.zacsweers.metrox.viewmodel.MetroViewModelFactory
import dev.zacsweers.metrox.viewmodel.ViewModelGraph
import eu.kanade.domain.base.BasePreferences
import eu.kanade.domain.extension.interactor.TrustExtension
import eu.kanade.domain.source.service.SourcePreferences
import eu.kanade.domain.track.interactor.AddTracks
import eu.kanade.domain.track.service.DelayedTrackingUpdateWorker
import eu.kanade.domain.track.service.TrackPreferences
import eu.kanade.domain.ui.UiPreferences
import eu.kanade.presentation.player.PlayerHudRenderer
import eu.kanade.presentation.player.PlayerTvOverlayRenderer
import eu.kanade.presentation.reader.appbars.ReaderHudRenderer
import eu.kanade.tachiyomi.core.security.SecurityPreferences
import eu.kanade.tachiyomi.data.backup.create.BackupCreateWorker
import eu.kanade.tachiyomi.data.backup.restore.BackupRestoreWorker
import eu.kanade.tachiyomi.data.cache.CoverCache
import eu.kanade.tachiyomi.data.download.DownloadCache
import eu.kanade.tachiyomi.data.download.DownloadManager
import eu.kanade.tachiyomi.data.download.DownloadWorker
import eu.kanade.tachiyomi.data.library.LibraryUpdateWorker
import eu.kanade.tachiyomi.data.library.MetadataUpdateWorker
import eu.kanade.tachiyomi.data.notification.NotificationReceiver
import eu.kanade.tachiyomi.data.track.TrackerManager
import eu.kanade.tachiyomi.data.track.hardcover.HardcoverTracker
import eu.kanade.tachiyomi.data.track.novellist.NovelListTracker
import eu.kanade.tachiyomi.data.track.novelupdates.NovelUpdatesTracker
import eu.kanade.tachiyomi.data.updater.AppUpdateChecker
import eu.kanade.tachiyomi.extension.ExtensionManager
import eu.kanade.tachiyomi.extension.util.ExtensionInstallActivity
import eu.kanade.tachiyomi.network.JavaScriptEngine
import eu.kanade.tachiyomi.network.NetworkHelper
import eu.kanade.tachiyomi.network.NetworkPreferences
import eu.kanade.tachiyomi.ui.base.delegate.SecureActivityDelegateImpl
import eu.kanade.tachiyomi.ui.main.AppRouterIntentFactory
import eu.kanade.tachiyomi.ui.player.PlayerPreferences
import eu.kanade.tachiyomi.ui.reader.ReaderActivity
import eu.kanade.tachiyomi.ui.reader.setting.ReaderPreferences
import eu.kanade.tachiyomi.ui.setting.track.BaseOAuthLoginActivity
import eu.kanade.tachiyomi.ui.webview.WebViewActivity
import eu.kanade.tachiyomi.util.CrashLogUtil
import kotlinx.serialization.json.Json
import kotlinx.serialization.protobuf.ProtoBuf
import mihon.data.cache.ChapterCache
import mihon.domain.extension.interactor.GetExtensionStoreCountAsFlow
import mihon.domain.extension.repository.ExtensionStoreRepository
import mihon.feature.account.YorinAccount
import mihon.feature.account.continueon.ContinueOnCenter
import mihon.feature.account.continueon.NowPlayingPublisher
import mihon.feature.account.continueon.WatchNextPublisher
import mihon.feature.browse.modern.BrowseStylePreferences
import mihon.feature.browse.modern.ModernScheduleStore
import mihon.feature.cleanup.ReadChapterCleanup
import mihon.feature.discord.DiscordPreferences
import mihon.feature.discord.DiscordPresence
import mihon.feature.foldersync.FolderSync
import mihon.feature.friends.data.FriendsPreferences
import mihon.feature.friends.ui.ArenaAlerts
import mihon.feature.habits.HabitsPreferences
import mihon.feature.habits.ReadingHabits
import mihon.feature.habits.ReadingLock
import mihon.feature.habits.ReadingPlanCenter
import mihon.feature.library.LibraryExtrasPreferences
import mihon.feature.media.anilist.AniListAnimeProvider
import mihon.feature.media.aniyomi.AniyomiExtensionManager
import mihon.feature.media.cloudstream.CloudStreamAddonTypes
import mihon.feature.media.cloudstream.CloudStreamCompanion
import mihon.feature.media.discover.AniListCatalogClient
import mihon.feature.media.discover.CatalogLibrary
import mihon.feature.media.discover.CatalogMatcher
import mihon.feature.media.discover.DiscoverPreferences
import mihon.feature.media.discover.seeall.SeeAllTvRenderer
import mihon.feature.media.download.MediaCaches
import mihon.feature.media.download.MediaDownloadPreferences
import mihon.feature.media.download.MediaDownloads
import mihon.feature.media.jellyfin.JellyfinServers
import mihon.feature.media.nuvio.NuvioPlugins
import mihon.feature.media.runtime.MediaSourceManager
import mihon.feature.media.shares.Shares
import mihon.feature.media.stremio.AnimeDetector
import mihon.feature.media.stremio.StremioAddonManager
import mihon.feature.media.stremio.StremioPreferences
import mihon.feature.media.stremio.StremioProvider
import mihon.feature.media.stremio.importer.StremioImporter
import mihon.feature.media.torbox.TorBox
import mihon.feature.media.torrent.TorrentPreferences
import mihon.feature.media.torrent.TorrentStreaming
import mihon.feature.media.tracking.MediaTrackingManager
import mihon.feature.media.tracking.MediaTrackingPreferences
import mihon.feature.media.tracking.tv.TvRecommendations
import mihon.feature.media.tracking.tv.TvTrackers
import mihon.feature.media.ui.MediaPreferences
import mihon.feature.media.ui.detail.MediaPlaybackLauncher
import mihon.feature.media.ui.detail.MediaSync
import mihon.feature.novels.NovelBookCache
import mihon.feature.novels.NovelBookPlacement
import mihon.feature.novels.NovelContent
import mihon.feature.novels.NovelFiles
import mihon.feature.novels.NovelImporter
import mihon.feature.novels.NovelPreferences
import mihon.feature.novels.NovelSync
import mihon.feature.novels.details.NovelCatalogCovers
import mihon.feature.novels.reader.BookReaderTvHudRenderer
import mihon.feature.novels.runtime.NovelSourceManager
import mihon.feature.novels.tracking.NovelTrackingManager
import mihon.feature.queue.BingeQueue
import mihon.feature.sourcehealth.SourceHealthMonitor
import mihon.feature.sourcehealth.SourceHealthPreferences
import mihon.feature.suwayomi.SuwayomiServers
import mihon.feature.titles.TitleAliases
import mihon.feature.trackerimport.TrackerImportManager
import mihon.feature.tracklibrary.TrackLibraryPreferences
import mihon.feature.translation.TranslationPreferences
import mihon.feature.translation.TranslationService
import mihon.feature.updateerrors.UpdateErrorStore
import mihon.feature.yorinserver.YorinServerConnections
import nl.adaptivity.xmlutil.serialization.XML
import shiori.domain.media.repository.MediaEpisodeRepository
import shiori.domain.media.repository.MediaRepository
import shiori.domain.novel.repository.NovelAnnotationRepository
import shiori.domain.novel.repository.NovelCategoryRepository
import shiori.domain.novel.repository.NovelChapterRepository
import shiori.domain.novel.repository.NovelRepository
import tachiyomi.core.common.preference.PreferenceStore
import tachiyomi.domain.backup.service.BackupPreferences
import tachiyomi.domain.category.interactor.GetCategories
import tachiyomi.domain.category.interactor.ResetCategoryFlags
import tachiyomi.domain.download.service.DownloadPreferences
import tachiyomi.domain.library.service.LibraryPreferences
import tachiyomi.domain.manga.interactor.GetFavorites
import tachiyomi.domain.manga.interactor.ResetViewerFlags
import tachiyomi.domain.source.service.SourceManager
import tachiyomi.domain.storage.service.StoragePreferences
import tachiyomi.domain.track.interactor.UpsertTrack
import yorin.core.capabilities.DeviceCapabilities
import yorin.navigation.RouteRegistry

interface FeatureRuntimeGraph : ViewModelGraph {
    fun inject(readerActivity: ReaderActivity)
    fun inject(webViewActivity: WebViewActivity)
    fun inject(baseOAuthLoginActivity: BaseOAuthLoginActivity)
    fun inject(libraryUpdateWorker: LibraryUpdateWorker)
    fun inject(metadataUpdateWorker: MetadataUpdateWorker)
    fun inject(backupRestoreWorker: BackupRestoreWorker)
    fun inject(backupCreateWorker: BackupCreateWorker)
    fun inject(delayedTrackingUpdateWorker: DelayedTrackingUpdateWorker)
    fun inject(downloadWorker: DownloadWorker)
    fun inject(notificationReceiver: NotificationReceiver)
    fun inject(notificationReceiver: SecureActivityDelegateImpl)
    fun inject(extensionInstallActivity: ExtensionInstallActivity)

    val context: Context
    val deviceCapabilities: DeviceCapabilities
    val routeRegistry: RouteRegistry<Screen>
    val routerIntentFactory: AppRouterIntentFactory
    val playerHudRenderer: PlayerHudRenderer
    val playerTvOverlayRenderer: PlayerTvOverlayRenderer?
    val readerHudRenderer: ReaderHudRenderer
    val bookReaderTvHudRenderer: BookReaderTvHudRenderer?
    val seeAllTvRenderer: SeeAllTvRenderer?
    val preferenceStore: PreferenceStore

    val viewModelFactory: MetroViewModelFactory

    val basePreferences: BasePreferences
    val uiPreferences: UiPreferences
    val readerPreferences: ReaderPreferences
    val playerPreferences: PlayerPreferences
    val translationService: TranslationService
    val translationPreferences: TranslationPreferences
    val mediaPreferences: MediaPreferences
    val networkPreferences: NetworkPreferences
    val libraryPreferences: LibraryPreferences
    val libraryExtrasPreferences: LibraryExtrasPreferences
    val sourcePreferences: SourcePreferences
    val trackPreferences: TrackPreferences
    val backupPreferences: BackupPreferences
    val storagePreferences: StoragePreferences
    val securityPreferences: SecurityPreferences
    val downloadPreferences: DownloadPreferences
    val friendsPreferences: FriendsPreferences
    val yorinAccount: YorinAccount
    val folderSync: FolderSync
    val continueOn: ContinueOnCenter
    val nowPlayingPublisher: NowPlayingPublisher
    val watchNextPublisher: WatchNextPublisher
    val discordPresence: DiscordPresence
    val discordPreferences: DiscordPreferences
    val habitsPreferences: HabitsPreferences
    val readingHabits: ReadingHabits
    val readingPlanCenter: ReadingPlanCenter
    val readingLock: ReadingLock
    val bingeQueue: BingeQueue
    val trackLibraryPreferences: TrackLibraryPreferences
    val arenaAlerts: ArenaAlerts
    val sourceHealthPreferences: SourceHealthPreferences
    val sourceHealthMonitor: SourceHealthMonitor
    val readChapterCleanup: ReadChapterCleanup

    val crashLogUtil: CrashLogUtil
    val downloadManager: DownloadManager
    val updateChecker: AppUpdateChecker
    val trustExtension: TrustExtension
    val extensionStoreRepository: ExtensionStoreRepository

    val sourceManager: SourceManager
    val mediaSourceManager: MediaSourceManager
    val aniyomiExtensionManager: AniyomiExtensionManager
    val mediaRepository: MediaRepository
    val novelRepository: NovelRepository
    val novelChapterRepository: NovelChapterRepository
    val novelAnnotationRepository: NovelAnnotationRepository
    val novelCategoryRepository: NovelCategoryRepository
    val novelSourceManager: NovelSourceManager
    val novelPreferences: NovelPreferences
    val novelContent: NovelContent
    val novelSync: NovelSync
    val novelTrackingManager: NovelTrackingManager
    val novelImporter: NovelImporter
    val novelBookPlacement: NovelBookPlacement
    val novelFiles: NovelFiles
    val novelBookCache: NovelBookCache
    val novelCatalogCovers: NovelCatalogCovers
    val mediaPlaybackLauncher: MediaPlaybackLauncher
    val mediaDownloads: MediaDownloads
    val mediaDownloadPreferences: MediaDownloadPreferences
    val mediaCaches: MediaCaches
    val mediaEpisodeRepository: MediaEpisodeRepository
    val mediaSync: MediaSync
    val mediaTrackingManager: MediaTrackingManager
    val mediaTrackingPreferences: MediaTrackingPreferences
    val tvTrackers: TvTrackers
    val hardcover: HardcoverTracker
    val novelUpdates: NovelUpdatesTracker
    val novelList: NovelListTracker
    val tvRecommendations: TvRecommendations
    val titleAliases: TitleAliases
    val updateErrorStore: UpdateErrorStore
    val discoverPreferences: DiscoverPreferences
    val browseStylePreferences: BrowseStylePreferences
    val modernScheduleStore: ModernScheduleStore
    val stremioPreferences: StremioPreferences
    val torrentPreferences: TorrentPreferences
    val torrentStreaming: TorrentStreaming
    val torBox: TorBox
    val stremioAddonManager: StremioAddonManager
    val cloudStreamCompanion: CloudStreamCompanion
    val cloudStreamAddonTypes: CloudStreamAddonTypes
    val stremioProvider: StremioProvider
    val animeDetector: AnimeDetector
    val jellyfinServers: JellyfinServers
    val shares: Shares
    val suwayomiServers: SuwayomiServers
    val yorinServers: YorinServerConnections
    val nuvioPlugins: NuvioPlugins
    val hayaseSourceManager: mihon.feature.media.hayase.HayaseSourceManager
    val jsExtensionManager: mihon.feature.jssources.JsExtensionManager
    val ireaderManager: mihon.feature.hosts.IReaderManager
    val hostedNovelSources: mihon.feature.hosts.HostedNovelSources
    val catalogMatcher: CatalogMatcher
    val catalogLibrary: CatalogLibrary
    val aniListCatalogClient: AniListCatalogClient
    val aniListAnimeProvider: AniListAnimeProvider
    val trackerManager: TrackerManager
    val trackerImportManager: TrackerImportManager
    val stremioImporter: StremioImporter
    val extensionManager: ExtensionManager
    val chapterCache: ChapterCache
    val coverCache: CoverCache
    val downloadCache: DownloadCache

    val json: Json
    val protoBuf: ProtoBuf
    val xml: XML
    val networkHelper: NetworkHelper
    val javaScriptEngine: JavaScriptEngine

    val getFavorites: GetFavorites
    val getCategories: GetCategories
    val resetViewerFlags: ResetViewerFlags
    val resetCategoryFlags: ResetCategoryFlags
    val addTracks: AddTracks
    val upsertTrack: UpsertTrack

    val getExtensionStoreCountAsFlow: GetExtensionStoreCountAsFlow
}
