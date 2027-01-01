package mihon.app.di

import android.content.Context
import android.content.Intent
import cafe.adriel.voyager.core.screen.Screen
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.BindingContainer
import dev.zacsweers.metro.Provides
import dev.zacsweers.metro.SingleIn
import eu.kanade.presentation.player.DpadPlayerControls
import eu.kanade.presentation.player.PlayerHudRenderer
import eu.kanade.presentation.player.PlayerSheetActions
import eu.kanade.presentation.player.PlayerTvOverlayRenderer
import eu.kanade.presentation.player.TouchPlayerControls
import eu.kanade.presentation.player.TvNextEpisodeOverlay
import eu.kanade.presentation.player.TvSubtitlesAudioPanel
import eu.kanade.presentation.reader.appbars.DpadReaderOverlay
import eu.kanade.presentation.reader.appbars.ReaderHudRenderer
import eu.kanade.presentation.reader.appbars.TouchReaderOverlay
import eu.kanade.tachiyomi.network.NetworkHelper
import eu.kanade.tachiyomi.ui.main.AppRouterIntentFactory
import eu.kanade.tachiyomi.ui.main.DeepLinkRouterActivity
import eu.kanade.tachiyomi.ui.main.mobileRouteRegistry
import eu.kanade.tachiyomi.ui.main.tvRouteRegistry
import eu.kanade.tachiyomi.ui.player.PlayerState
import eu.kanade.tachiyomi.ui.player.UpNext
import kotlinx.coroutines.CoroutineExceptionHandler
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.serialization.json.Json
import kotlinx.serialization.protobuf.ProtoBuf
import logcat.LogPriority
import mihon.core.metro.AppCoroutineScope
import mihon.core.metro.IsDebugBuild
import mihon.feature.discord.AniListCovers
import mihon.feature.discord.DiscordClients
import mihon.feature.discord.DiscordPreferences
import mihon.feature.discord.DiscordPresence
import mihon.feature.media.discover.seeall.SeeAllTvRenderer
import mihon.feature.media.discover.seeall.TvSeeAll
import mihon.feature.novels.reader.BookReaderTvHudRenderer
import mihon.feature.tv.TvBookReaderChrome
import nl.adaptivity.xmlutil.XmlDeclMode
import nl.adaptivity.xmlutil.core.XmlVersion
import nl.adaptivity.xmlutil.serialization.XML
import tachiyomi.core.common.preference.PreferenceStore
import tachiyomi.core.common.util.system.logcat
import yorin.core.capabilities.DeviceCapabilities
import yorin.navigation.RouteRegistry

@BindingContainer
object AppBindings {

    @Provides
    @SingleIn(AppScope::class)
    fun providesDeviceCapabilities(context: Context): DeviceCapabilities =
        AndroidDeviceCapabilitiesFactory.create(context)

    @Provides
    @SingleIn(AppScope::class)
    fun providesRouteRegistry(capabilities: DeviceCapabilities): RouteRegistry<Screen> =
        if (capabilities.isDpad) tvRouteRegistry else mobileRouteRegistry

    @Provides
    @SingleIn(AppScope::class)
    fun providesRouterIntentFactory(): AppRouterIntentFactory =
        AppRouterIntentFactory { context -> Intent(context, DeepLinkRouterActivity::class.java) }

    @Provides
    @SingleIn(AppScope::class)
    fun providesPlayerHudRenderer(capabilities: DeviceCapabilities): PlayerHudRenderer =
        if (capabilities.supportsTouchGestures) {
            PlayerHudRenderer { props ->
                TouchPlayerControls(
                    state = props.state,
                    position = props.position,
                    system = props.system,
                    stepSeconds = props.stepSeconds,
                    fullscreen = props.fullscreen,
                    controlsVisible = props.controlsVisible,
                    showChrome = props.showChrome,
                    canEnterPip = props.canEnterPip,
                    onAction = props.onAction,
                    onVisibilityChange = props.onVisibilityChange,
                    onScrubbing = props.onScrubbing,
                )
            }
        } else {
            PlayerHudRenderer { props ->
                DpadPlayerControls(
                    input = props.input,
                    state = props.state,
                    position = props.position,
                    seekSeconds = props.stepSeconds,
                    showChrome = props.showChrome,
                    loading = props.loading,
                    sheet = props.sheet,
                    overlayFocus = props.overlayFocus,
                    aboveBar = props.aboveBar,
                    canOpenTitle = props.canOpenTitle,
                    onAction = props.onAction,
                    onHide = props.onHide,
                    onInteract = props.onInteract,
                    onScrubbing = props.onScrubbing,
                )
            }
        }

    @Provides
    @SingleIn(AppScope::class)
    fun providesReaderHudRenderer(capabilities: DeviceCapabilities): ReaderHudRenderer =
        if (capabilities.supportsTouchGestures) {
            ReaderHudRenderer { state, onAction -> TouchReaderOverlay(state, onAction) }
        } else {
            DpadReaderOverlay
        }

    @Provides
    @SingleIn(AppScope::class)
    fun providesPlayerTvOverlayRenderer(capabilities: DeviceCapabilities): PlayerTvOverlayRenderer? =
        if (capabilities.supportsTouchGestures) {
            null
        } else {
            object : PlayerTvOverlayRenderer {
                @androidx.compose.runtime.Composable
                override fun RenderSubtitlesAudio(state: PlayerState, actions: PlayerSheetActions) {
                    TvSubtitlesAudioPanel(state = state, actions = actions)
                }

                @androidx.compose.runtime.Composable
                override fun androidx.compose.foundation.layout.BoxScope.RenderNextEpisode(
                    upNext: UpNext,
                    state: PlayerState,
                    onPlay: () -> Unit,
                    onCancel: () -> Unit,
                    cancelFocus: androidx.compose.ui.focus.FocusRequester,
                ) {
                    val next = upNext.episode
                    val title = next.title?.takeIf { it.isNotBlank() } ?: "E${next.number}"
                    val meta = listOfNotNull(
                        next.season?.let { "S$it" },
                        state.currentSource,
                    ).joinToString(" · ")
                    TvNextEpisodeOverlay(
                        countdown = upNext.countdown ?: 0,
                        episodeTitle = title,
                        metadata = meta,
                        artwork = next.previewUrl ?: state.artworkUrl,
                        onPlayNow = onPlay,
                        onWatchCredits = onCancel,
                        currentTitle = state.title,
                        currentEpisode = state.episode?.title,
                    )
                }
            }
        }

    @Provides
    @SingleIn(AppScope::class)
    fun providesBookReaderTvHudRenderer(capabilities: DeviceCapabilities): BookReaderTvHudRenderer? =
        if (capabilities.supportsTouchGestures) {
            null
        } else {
            BookReaderTvHudRenderer { visible, model, onContents, onTextSize, onTheme, onReadAloud ->
                if (visible) {
                    TvBookReaderChrome(
                        bookAndVolume = model.novel?.title.orEmpty(),
                        chapterTitle = model.chapter?.name.orEmpty(),
                        progress = model.progression.toFloat(),
                        minutesLeft = model.minutesLeft?.toInt() ?: 0,
                        onContents = onContents,
                        onTextSize = onTextSize,
                        onTheme = onTheme,
                        onReadAloud = onReadAloud,
                    )
                }
            }
        }

    @Provides
    @SingleIn(AppScope::class)
    fun providesSeeAllTvRenderer(capabilities: DeviceCapabilities): SeeAllTvRenderer? =
        if (capabilities.supportsTouchGestures) {
            null
        } else {
            SeeAllTvRenderer { title, state, viewModel, onOpen, onBack ->
                TvSeeAll(title, state, viewModel, onOpen, onBack)
            }
        }

    @Provides
    @SingleIn(AppScope::class)
    @AppCoroutineScope
    fun providesAppCoroutineScope(@IsDebugBuild isDebugBuild: Boolean): CoroutineScope {
        val handler = CoroutineExceptionHandler { _, throwable ->
            if (isDebugBuild) {
                val thread = Thread.currentThread()
                thread.uncaughtExceptionHandler?.uncaughtException(thread, throwable)
            } else {
                logcat(LogPriority.ERROR, throwable) { "Uncaught exception in the app scope" }
            }
        }
        return CoroutineScope(SupervisorJob() + Dispatchers.IO + handler)
    }

    /** Discord presence: its calls and the SDK's callbacks run on the main looper. */
    @Provides
    @SingleIn(AppScope::class)
    fun providesDiscordPresence(
        context: Context,
        preferenceStore: PreferenceStore,
        preferences: DiscordPreferences,
        network: NetworkHelper,
        json: Json,
    ): DiscordPresence {
        val handler = CoroutineExceptionHandler { _, throwable ->
            logcat(LogPriority.ERROR, throwable) { "Discord presence failed" }
        }
        return DiscordPresence(
            preferences = preferences,
            client = DiscordClients.create(context, preferenceStore),
            scope = CoroutineScope(SupervisorJob() + Dispatchers.Main + handler),
            covers = AniListCovers(network.client, json),
        )
    }

    @Provides
    @SingleIn(AppScope::class)
    fun providesJson(): Json = Json {
        ignoreUnknownKeys = true
        explicitNulls = false
    }

    @Provides
    @SingleIn(AppScope::class)
    fun providesXML(): XML = XML.v1 {
        policy {
            ignoreUnknownChildren()
            autoPolymorphic = true
        }
        xmlDeclMode = XmlDeclMode.Charset
        xmlVersion = XmlVersion.XML10
        setIndent(2)
    }

    @Provides
    @SingleIn(AppScope::class)
    fun providesProtoBuf(): ProtoBuf = ProtoBuf
}
