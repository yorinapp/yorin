package eu.kanade.tachiyomi.network.interceptor

import eu.kanade.tachiyomi.network.resilience.SheetResult
import java.util.concurrent.CompletableFuture

/**
 * The hand-off to the visible check: [WebViewChallengeEnvironment] posts a [Pending] and the app's [launcher] opens
 * its WebView screen on it, which closes itself once [Pending.solved] and reports how it ended.
 */
object ChallengeSheetHost {

    class Pending(
        val url: String,
        val userAgent: String?,
        val headers: Map<String, String>,
        val solved: () -> Boolean,
    ) {
        val result = CompletableFuture<SheetResult>()

        /** Set by the screen once it is on display. */
        @Volatile var shown = false

        /** Set by the checker when it no longer needs the screen. */
        @Volatile var closeRequested = false
    }

    @Volatile var launcher: ((Pending) -> Unit)? = null

    @Volatile var pending: Pending? = null
}
