package eu.kanade.tachiyomi.ui.main

import android.animation.ValueAnimator
import android.content.Intent
import android.graphics.Color
import android.os.Build
import android.view.View
import android.view.animation.PathInterpolator
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalContext
import androidx.core.animation.doOnEnd
import androidx.core.splashscreen.SplashScreen
import androidx.interpolator.view.animation.LinearOutSlowInInterpolator
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.ProcessLifecycleOwner
import androidx.lifecycle.lifecycleScope
import androidx.lifecycle.repeatOnLifecycle
import cafe.adriel.voyager.core.screen.Screen
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.Navigator
import cafe.adriel.voyager.navigator.currentOrThrow
import eu.kanade.presentation.more.AppMigratingScreen
import eu.kanade.presentation.more.settings.screen.browse.ExtensionStoresScreen
import eu.kanade.presentation.more.settings.screen.data.RestoreBackupScreen
import eu.kanade.tachiyomi.data.notification.NotificationReceiver
import eu.kanade.tachiyomi.ui.base.activity.BaseActivity
import eu.kanade.tachiyomi.ui.more.NewUpdateScreen
import eu.kanade.tachiyomi.util.system.dpToPx
import eu.kanade.tachiyomi.util.system.updaterEnabled
import eu.kanade.tachiyomi.util.view.setComposeContent
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.launch
import logcat.LogPriority
import mihon.app.di.appGraph
import mihon.core.migration.Migrator
import mihon.domain.database.repository.DatabaseRepository
import mihon.feature.account.AccountLinks
import mihon.feature.sources.SourceKind
import mihon.feature.sources.SourcesScreen
import tachiyomi.core.common.util.system.logcat
import tachiyomi.domain.release.interactor.GetApplicationRelease
import yorin.account.AccountConfig
import kotlin.time.Duration.Companion.seconds
import kotlin.time.TimeSource

internal class LaunchState {
    var ready = false
        set(value) {
            field = value
            if (value) mihon.app.LaunchGate.firstScreenShown()
        }

    // A second link can arrive while migration still blocks composition of the navigator.
    private val intents = Channel<Intent>(Channel.UNLIMITED)

    fun enqueue(intent: Intent) {
        intents.trySend(intent).getOrThrow()
    }

    suspend fun collectIntents(navigator: Navigator, handle: (Intent, Navigator) -> Unit) {
        for (intent in intents) handle(intent, navigator)
    }
}

internal fun BaseActivity.setLaunchContent(
    state: LaunchState,
    splashScreen: SplashScreen?,
    databaseRepository: DatabaseRepository,
    content: @Composable () -> Unit,
) {
    if (!isTaskRoot && intent.action == Intent.ACTION_MAIN) {
        finish()
        return
    }

    addOnNewIntentListener(state::enqueue)
    if (splashScreen != null) {
        state.enqueue(intent)
        appGraph.basePreferences.incognitoMode.set(false)
        if (appGraph.libraryPreferences.autoClearChapterCache.get()) {
            lifecycleScope.launch { appGraph.chapterCache.clear() }
        }
    }

    val isAppMigrating = MutableStateFlow(Migrator.isRunning)
    lifecycleScope.launch {
        Migrator.awaitAndRelease()
        isAppMigrating.value = false
    }
    // Uncaught on purpose: a failed database migration otherwise leaves the migrating screen up for good,
    // while the crash screen tells what went wrong and lets the logs be shared
    lifecycleScope.launch { databaseRepository.awaitOpen() }

    setComposeContent {
        val appMigrating by isAppMigrating.collectAsState()
        val databaseMigrating by databaseRepository.isMigrating.collectAsState()
        val migrating = appMigrating || databaseMigrating
        var migratingSince by remember { mutableStateOf(if (migrating) TimeSource.Monotonic.markNow() else null) }
        LaunchedEffect(migrating) {
            val since = migratingSince
            if (migrating) {
                if (since == null) migratingSince = TimeSource.Monotonic.markNow()
            } else if (since != null) {
                // A migration that finishes right away would otherwise only flash the screen
                delay(MIGRATING_SCREEN_MIN_DURATION - since.elapsedNow())
                migratingSince = null
            }
        }
        if (migrating || migratingSince != null) {
            AppMigratingScreen()
            // Release the splash screen so the reason for the wait shows
            LaunchedEffect(Unit) { state.ready = true }
            return@setComposeContent
        }
        content()
    }

    val startTime = System.currentTimeMillis()
    splashScreen?.setKeepOnScreenCondition {
        val elapsed = System.currentTimeMillis() - startTime
        elapsed <= SPLASH_MIN_DURATION || (!state.ready && elapsed <= SPLASH_MAX_DURATION)
    }
    setSplashScreenExitAnimation(splashScreen)
}

internal fun BaseActivity.dismissNotification(intent: Intent) {
    val notificationId = intent.getIntExtra("notificationId", -1)
    if (notificationId > -1) {
        NotificationReceiver.dismissNotification(
            applicationContext,
            notificationId,
            intent.getIntExtra("groupId", 0),
        )
    }
}

internal fun BaseActivity.handleViewIntent(intent: Intent, navigator: Navigator, open: (Screen) -> Unit) {
    val uri = intent.data ?: return
    when {
        uri.path?.endsWith(".tachibk") == true -> {
            navigator.popUntilRoot()
            open(RestoreBackupScreen(uri.toString()))
        }
        uri.scheme == AccountConfig.SCHEME -> AccountLinks.handle(this, uri, open)
        uri.scheme.equals("lnreader", ignoreCase = true) -> {
            navigator.popUntilRoot()
            open(SourcesScreen(SourceKind.NOVELS, link = uri.toString()))
        }
        uri.scheme == "aidoku" && uri.host == "addSourceList" -> {
            val listUrl = uri.getQueryParameter("url") ?: return
            navigator.popUntilRoot()
            open(SourcesScreen(SourceKind.MANGA, link = listUrl))
        }
        (uri.scheme == "tachiyomi" && uri.host == "add-repo") ||
            (uri.scheme == "mihon" && uri.host == "extension-store") -> {
            val repo = uri.getQueryParameter("url") ?: return
            navigator.popUntilRoot()
            open(ExtensionStoresScreen(repo))
        }
    }
}

@Composable
internal fun CheckForUpdates(
    navigator: Navigator = LocalNavigator.currentOrThrow,
    isUpdateScreen: (Screen) -> Boolean = { it is NewUpdateScreen },
    open: (Screen) -> Unit = navigator::push,
) {
    val context = LocalContext.current
    val preferences = context.appGraph.basePreferences

    LaunchedEffect(Unit) {
        if (!updaterEnabled) return@LaunchedEffect
        // On every app open: each time the app comes to the foreground, not on each return from the reader.
        ProcessLifecycleOwner.get().lifecycle.repeatOnLifecycle(Lifecycle.State.STARTED) {
            if (!preferences.checkAppUpdates.get()) return@repeatOnLifecycle
            // The release lookup and its JSON compete with the library's first load
            mihon.app.LaunchGate.awaitIdle()
            try {
                val result = context.appGraph.updateChecker.checkForUpdate()
                if (
                    result is GetApplicationRelease.Result.NewUpdate &&
                    result.release.version != preferences.skippedAppUpdate.get() &&
                    navigator.items.none(isUpdateScreen)
                ) {
                    val updateScreen = NewUpdateScreen(
                        versionName = result.release.version,
                        changelogInfo = result.release.info,
                        releaseLink = result.release.releaseLink,
                        downloadLink = result.release.downloadLink,
                    )
                    open(updateScreen)
                }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                logcat(LogPriority.ERROR, e)
            }
        }
    }

    LaunchedEffect(Unit) {
        mihon.app.LaunchGate.awaitIdle()
        try {
            context.appGraph.extensionManager.checkForUpdates()
        } catch (e: Exception) {
            logcat(LogPriority.ERROR, e)
        }
    }
}

/**
 * The launch intro's exit (docs/brand-launch-animation.md in the monorepo): the logo grows 14 % and fades
 * while the splash fades into the app. Android 12+ has just played the animated icon
 * (splash_icon_animated); older Android shows the still logo, and its content also slides up a little.
 *
 * Before Android 12 the status and navigation bar color is set to transparent while the custom animation
 * runs and restored after it.
 */
@Suppress("Deprecation")
private fun BaseActivity.setSplashScreenExitAnimation(splashScreen: SplashScreen?) {
    if (splashScreen == null) return
    val root = findViewById<View>(android.R.id.content)
    val legacy = Build.VERSION.SDK_INT < Build.VERSION_CODES.S
    if (legacy) {
        window.statusBarColor = Color.TRANSPARENT
        window.navigationBarColor = Color.TRANSPARENT
    }

    splashScreen.setOnExitAnimationListener { splashProvider ->
        val icon = splashProvider.iconView
        // For some reason the SplashScreen applies (incorrect) Y translation to the iconView
        if (legacy) icon.translationY = 0F

        val logoAnim = ValueAnimator.ofFloat(0F, 1F).apply {
            interpolator = PathInterpolator(0.4F, 0F, 0.7F, 0.2F)
            duration = SPLASH_EXIT_LOGO_DURATION
            addUpdateListener { va ->
                val value = va.animatedValue as Float
                icon.alpha = 1F - value
                icon.scaleX = 1F + 0.14F * value
                icon.scaleY = 1F + 0.14F * value
            }
        }

        val splashAnim = ValueAnimator.ofFloat(1F, 0F).apply {
            interpolator = PathInterpolator(0.2F, 0F, 0.2F, 1F)
            duration = SPLASH_EXIT_ANIM_DURATION
            startDelay = SPLASH_EXIT_FADE_DELAY
            addUpdateListener { va ->
                val value = va.animatedValue as Float
                splashProvider.view.alpha = value
            }
            doOnEnd {
                splashProvider.remove()
            }
        }

        if (legacy) {
            ValueAnimator.ofFloat(1F, 0F).apply {
                interpolator = LinearOutSlowInInterpolator()
                duration = SPLASH_EXIT_ANIM_DURATION
                addUpdateListener { va ->
                    val value = va.animatedValue as Float
                    root.translationY = value * 16.dpToPx
                }
            }.start()
        }
        logoAnim.start()
        splashAnim.start()
    }
}

// The animated icon (Android 12+) closes its ring and lights the star by 640 ms; the still one needs less.
private val SPLASH_MIN_DURATION = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) 640 else 500 // ms
private const val SPLASH_MAX_DURATION = 5000 // ms
private const val SPLASH_EXIT_ANIM_DURATION = 300L // ms
private const val SPLASH_EXIT_FADE_DELAY = 40L // ms
private const val SPLASH_EXIT_LOGO_DURATION = 260L // ms

private val MIGRATING_SCREEN_MIN_DURATION = 1.seconds
