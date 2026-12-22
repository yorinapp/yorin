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
import eu.kanade.presentation.player.TouchPlayerControls
import eu.kanade.presentation.reader.appbars.DpadReaderOverlay
import eu.kanade.presentation.reader.appbars.ReaderHudRenderer
import eu.kanade.presentation.reader.appbars.TouchReaderOverlay
import eu.kanade.tachiyomi.ui.main.AppRouterIntentFactory
import eu.kanade.tachiyomi.ui.main.DeepLinkRouterActivity
import eu.kanade.tachiyomi.ui.main.mobileRouteRegistry
import eu.kanade.tachiyomi.ui.main.tvRouteRegistry
import kotlinx.coroutines.CoroutineExceptionHandler
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.serialization.json.Json
import kotlinx.serialization.protobuf.ProtoBuf
import logcat.LogPriority
import mihon.core.metro.AppCoroutineScope
import mihon.core.metro.IsDebugBuild
import nl.adaptivity.xmlutil.XmlDeclMode
import nl.adaptivity.xmlutil.core.XmlVersion
import nl.adaptivity.xmlutil.serialization.XML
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
