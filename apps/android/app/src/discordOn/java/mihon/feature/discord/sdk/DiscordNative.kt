package mihon.feature.discord.sdk

import androidx.annotation.Keep

/**
 * The Discord Social SDK has a C++ API only (its Java part is plumbing for the Discord app and the sign-in screen), so
 * `src/discordOn/cpp` wraps what presence needs. Every call comes on the main thread.
 */
internal object DiscordNative {

    /** Called by the native layer from inside [runCallbacks]; the names are looked up from C++. */
    @Keep
    interface Listener {
        /** `discordpp::Client::Status`: 3 is Ready. */
        fun onStatus(status: Int)

        fun onUser(name: String)

        fun onTokens(accessToken: String, refreshToken: String, expiresInSeconds: Int)

        /** [permanent]: Discord rejected the grant itself, so retrying will not help. */
        fun onAuthFailed(message: String, permanent: Boolean)

        fun onPresenceFailed(retryAfterMs: Long)

        fun onTokenExpiring()
    }

    const val STATUS_READY = 3

    fun load() {
        // The SDK's own class loads libdiscord_partner_sdk; ours links against it.
        Class.forName("com.discord.socialsdk.DiscordSocialSdkInit")
        System.loadLibrary("yorin_discord")
    }

    @JvmStatic external fun create(applicationId: Long, listener: Listener)

    @JvmStatic external fun destroy()

    @JvmStatic external fun runCallbacks()

    @JvmStatic
    @Suppress("LongParameterList")
    external fun setPresence(
        watching: Boolean,
        details: String,
        state: String?,
        startMs: Long,
        endMs: Long,
        largeImage: String,
        largeText: String?,
        smallImage: String,
        smallText: String?,
        button1Label: String?,
        button1Url: String?,
        button2Label: String?,
        button2Url: String?,
    )

    @JvmStatic external fun clearPresence()

    /** PKCE sign-in; ends in [Listener.onTokens] or [Listener.onAuthFailed]. */
    @JvmStatic external fun authorize()

    @JvmStatic external fun refresh(refreshToken: String)

    /** Gives the SDK the token and connects (the sign-in's presence goes through that connection). */
    @JvmStatic external fun connect(accessToken: String)

    @JvmStatic external fun disconnect()

    @JvmStatic external fun revoke(accessToken: String)
}
