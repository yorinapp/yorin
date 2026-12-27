package mihon.feature.discord

import android.app.Activity
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow

/** What Settings › Discord shows about the connection. */
sealed interface DiscordLink {
    /** This build has no Discord SDK. */
    data object Unavailable : DiscordLink

    /** Not linked; the Discord app is installed and takes the presence. */
    data object UsingApp : DiscordLink

    /** Not linked, and no Discord app answers: sign in with Connect. */
    data object NeedsConnect : DiscordLink

    data object Connecting : DiscordLink

    data class Connected(val name: String) : DiscordLink
}

/**
 * The Discord Social SDK behind a small surface. Every call comes on the main thread. The real one lives in the
 * `discordOn` source set, which exists only when the SDK's AAR does; the other builds get [NoDiscordClient].
 */
interface DiscordClient {
    val link: StateFlow<DiscordLink>

    /** Set when Discord refused or could not take the last activity; [retryAfterMs] is 0 when it gave no hint. */
    var onPresenceFailed: ((retryAfterMs: Long) -> Unit)?

    fun start()

    /** Clears the profile and lets go of the SDK. */
    fun stop()

    /** The SDK delivers its callbacks here; called every few hundred ms while presence is on. */
    fun runCallbacks()

    fun setActivity(activity: DiscordActivity)

    fun clearActivity()

    /** Signs in to Discord (OAuth2 with PKCE) from [activity]. */
    fun connect(activity: Activity)

    /** Revokes and forgets the sign-in. */
    fun disconnect()
}

object NoDiscordClient : DiscordClient {
    override val link: StateFlow<DiscordLink> = MutableStateFlow(DiscordLink.Unavailable)
    override var onPresenceFailed: ((Long) -> Unit)? = null
    override fun start() = Unit
    override fun stop() = Unit
    override fun runCallbacks() = Unit
    override fun setActivity(activity: DiscordActivity) = Unit
    override fun clearActivity() = Unit
    override fun connect(activity: Activity) = Unit
    override fun disconnect() = Unit
}
