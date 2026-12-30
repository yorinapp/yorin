package mihon.feature.discord

import android.app.Activity
import android.content.Context
import android.content.pm.PackageManager
import androidx.annotation.Keep
import com.discord.socialsdk.DiscordSocialSdkInit
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import logcat.LogPriority
import mihon.feature.discord.sdk.DiscordNative
import tachiyomi.core.common.util.system.logcat

/**
 * Presence through the Discord Social SDK. With the Discord app installed and signed in it works with no sign-in of
 * ours (SDK 1.10+, over the app's own service); otherwise Connect signs in with OAuth2 and PKCE as a public client
 * (no secret, redirect `discord-<application id>:/authorize/callback`) and presence goes through that connection.
 */
@Keep
internal class SdkDiscordClient(
    private val app: Context,
    private val tokens: DiscordTokens,
    private val clock: () -> Long = System::currentTimeMillis,
) : DiscordClient, DiscordNative.Listener {

    private val mutableLink = MutableStateFlow(idleLink())
    override val link: StateFlow<DiscordLink> = mutableLink
    override var onPresenceFailed: ((Long) -> Unit)? = null

    private var started = false
    private var broken = false
    private var signingIn = false
    private var connecting = false
    private var refreshing = false
    private var standIn: Activity? = null

    private fun idleLink(): DiscordLink = when {
        broken -> DiscordLink.Unavailable
        tokens.read() != null -> DiscordLink.Connected(tokens.name.orEmpty())
        discordAppInstalled() -> DiscordLink.UsingApp
        else -> DiscordLink.NeedsConnect
    }

    private fun discordAppInstalled() = runCatching { app.packageManager.getPackageInfo(DISCORD_PACKAGE, 0) }.isSuccess

    override fun start() {
        if (started || broken) return
        val loaded = runCatching { DiscordNative.load() }.onFailure {
            logcat(LogPriority.ERROR, it) { "Discord SDK failed to load" }
        }
        if (loaded.isFailure) {
            broken = true
            mutableLink.value = DiscordLink.Unavailable
            return
        }
        started = true
        engineActivity(standIn())
        DiscordNative.create(DiscordPresenceRules.APPLICATION_ID, this)
        val saved = tokens.read()
        if (saved != null) {
            if (saved.expiresAtMs - clock() < REFRESH_AHEAD_MS) refresh(saved) else connectWith(saved.access)
        }
        mutableLink.value = idleLink()
    }

    override fun stop() {
        if (!started) return
        started = false
        signingIn = false
        connecting = false
        DiscordNative.destroy()
        mutableLink.value = idleLink()
    }

    override fun runCallbacks() {
        if (started) DiscordNative.runCallbacks()
    }

    override fun setActivity(activity: DiscordActivity) {
        if (!started) return
        val (first, second) = activity.buttons.take(2).let { it.getOrNull(0) to it.getOrNull(1) }
        DiscordNative.setPresence(
            watching = activity.watching,
            details = activity.details,
            state = activity.state,
            startMs = activity.startMs ?: 0,
            endMs = activity.endMs ?: 0,
            largeImage = activity.largeImage,
            largeText = activity.largeText,
            smallImage = activity.smallImage,
            smallText = activity.smallText,
            button1Label = first?.label,
            button1Url = first?.url,
            button2Label = second?.label,
            button2Url = second?.url,
        )
    }

    override fun clearActivity() {
        if (started) DiscordNative.clearPresence()
    }

    override fun connect(activity: Activity) {
        if (!started || signingIn) return
        signingIn = true
        mutableLink.value = DiscordLink.Connecting
        // The SDK opens its sign-in screen from this activity, so it is the engine's until the sign-in ends.
        engineActivity(activity)
        DiscordNative.authorize()
    }

    override fun disconnect() {
        val saved = tokens.read()
        tokens.clear()
        if (started) {
            if (saved != null) DiscordNative.revoke(saved.access)
            DiscordNative.disconnect()
        }
        connecting = false
        mutableLink.value = idleLink()
    }

    private fun connectWith(access: String) {
        connecting = true
        DiscordNative.connect(access)
    }

    private fun refresh(saved: DiscordTokens.Tokens) {
        if (refreshing) return
        refreshing = true
        DiscordNative.refresh(saved.refresh)
    }

    /** The SDK reads its context and package from an activity; this one only carries the application's. */
    private fun standIn(): Activity = standIn ?: AppActivity(app).also { standIn = it }

    private fun engineActivity(activity: Activity) = DiscordSocialSdkInit.setEngineActivity(activity)

    private fun signInEnded() {
        if (!signingIn) return
        signingIn = false
        engineActivity(standIn())
    }

    override fun onStatus(status: Int) {
        if (status == DiscordNative.STATUS_READY) {
            connecting = false
        } else if (status == STATUS_DISCONNECTED && connecting) {
            // The saved token was refused: one refresh, then back to the sign-in.
            connecting = false
            tokens.read()?.let(::refresh)
        }
    }

    override fun onUser(name: String) {
        tokens.writeName(name)
        if (tokens.read() != null) mutableLink.value = DiscordLink.Connected(name)
    }

    override fun onTokens(accessToken: String, refreshToken: String, expiresInSeconds: Int) {
        refreshing = false
        tokens.write(DiscordTokens.Tokens(accessToken, refreshToken, clock() + expiresInSeconds * 1000L))
        signInEnded()
        mutableLink.value = DiscordLink.Connected(tokens.name.orEmpty())
        connectWith(accessToken)
    }

    override fun onAuthFailed(message: String, permanent: Boolean) {
        logcat(LogPriority.WARN) { "Discord sign-in failed: $message" }
        refreshing = false
        connecting = false
        if (permanent) tokens.clear()
        signInEnded()
        mutableLink.value = idleLink()
    }

    override fun onPresenceFailed(retryAfterMs: Long) {
        // Not signed in and the Discord app does not answer either: only Connect can show presence.
        if (tokens.read() == null && mutableLink.value == DiscordLink.UsingApp && retryAfterMs == 0L) {
            mutableLink.value = DiscordLink.NeedsConnect
        }
        onPresenceFailed?.invoke(retryAfterMs)
    }

    override fun onTokenExpiring() {
        tokens.read()?.let(::refresh)
    }

    private class AppActivity(private val app: Context) : Activity() {
        override fun getApplicationContext(): Context = app
        override fun getPackageManager(): PackageManager = app.packageManager
        override fun getPackageName(): String = app.packageName
    }

    private companion object {
        const val DISCORD_PACKAGE = "com.discord"
        const val STATUS_DISCONNECTED = 0

        /** A token that runs out within a day is refreshed at start. */
        const val REFRESH_AHEAD_MS = 24 * 60 * 60 * 1000L
    }
}
