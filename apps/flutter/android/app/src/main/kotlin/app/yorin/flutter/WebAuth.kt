package app.yorin.flutter

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import androidx.browser.customtabs.CustomTabsIntent
import io.flutter.plugin.common.MethodChannel
import java.lang.ref.WeakReference

/**
 * Account sign-in in a Custom Tab (Dart `channelWebAuthenticate`, channel `app.yorin/web_auth`), the Android side of
 * iOS's `ASWebAuthenticationSession`: the page opens in a Custom Tab on top of the app, [WebAuthCallbackActivity]
 * catches `yorin://auth-callback`, hands the URL back and brings the app's own activity forward again (clearing the
 * tab). Closing the tab without signing in ends the request with `cancelled`.
 */
object WebAuth {
    private var pending: MethodChannel.Result? = null
    private var host: WeakReference<Activity>? = null
    private var leftForPage = false

    fun attach(activity: Activity, channel: MethodChannel) {
        host = WeakReference(activity)
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "authenticate" -> {
                    val url = call.argument<String>("url")
                    if (url == null) {
                        result.error("failed", "No sign-in page.", null)
                    } else {
                        authenticate(activity, Uri.parse(url), result)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun authenticate(activity: Activity, url: Uri, result: MethodChannel.Result) {
        // One sign-in at a time: an older one still waiting is cancelled.
        pending?.error("cancelled", "Sign-in was cancelled.", null)
        pending = result
        leftForPage = false
        try {
            CustomTabsIntent.Builder()
                .setShareState(CustomTabsIntent.SHARE_STATE_OFF)
                .build()
                .launchUrl(activity, url)
        } catch (error: ActivityNotFoundException) {
            pending = null
            result.error("failed", "No browser can open the sign-in page.", null)
        }
    }

    /** The app's activity went behind the page. */
    fun hostPaused() {
        if (pending != null) leftForPage = true
    }

    /** The app's activity came back without a callback: the page was closed. */
    fun hostResumed() {
        val result = pending ?: return
        if (!leftForPage) return
        pending = null
        leftForPage = false
        result.error("cancelled", "Sign-in was cancelled.", null)
    }

    /** `yorin://auth-callback?...` arrived: answer the waiting request and return to the app. */
    fun deliver(uri: Uri) {
        val result = pending
        pending = null
        leftForPage = false
        result?.success(uri.toString())
        val activity = host?.get() ?: return
        // Started from the app's own activity, so it lands in that task: CLEAR_TOP closes the Custom Tab above it
        // and brings the task forward, SINGLE_TOP keeps the running Flutter activity.
        activity.startActivity(
            Intent(activity, activity.javaClass)
                .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP),
        )
    }
}

/** Receives `yorin://auth-callback` from the sign-in page (see [WebAuth]); shows nothing. */
class WebAuthCallbackActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        intent?.data?.let(WebAuth::deliver)
        finish()
    }
}
