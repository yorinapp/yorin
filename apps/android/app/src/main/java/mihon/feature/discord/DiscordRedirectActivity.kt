package mihon.feature.discord

import android.app.Activity
import android.content.Intent
import android.os.Bundle

/**
 * The Discord sign-in redirect (`discord-<application id>:/authorize/callback`). It hands the link to the SDK's own
 * activity, which finishes the code exchange; a build without the SDK has no such activity and just closes.
 */
class DiscordRedirectActivity : Activity() {

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        intent.data?.let { uri ->
            runCatching {
                startActivity(Intent(Intent.ACTION_VIEW, uri).setClassName(packageName, SDK_ACTIVITY))
            }
        }
        finish()
    }

    private companion object {
        const val SDK_ACTIVITY = "com.discord.socialsdk.AuthenticationActivity"
    }
}
