package eu.kanade.tachiyomi.network.resilience

import eu.kanade.tachiyomi.network.interceptor.CloudflareBypassException
import okhttp3.Interceptor
import okhttp3.Request
import okhttp3.Response

/** Tags a request as a download (images, books, episodes) so a rate limit retries it once after the pause. */
class DownloadRequest

/**
 * The shared rules for every source on the app's OkHttp client: a per-host rate-limit pause, one bot check at a time
 * per host (hidden WebView, then a visible one), and words instead of a bare HTTP code for a blocked network.
 */
class SourceResilienceInterceptor(
    private val coordinator: ChallengeCoordinator,
    private val env: ChallengeEnvironment,
    private val messages: ResilienceMessages,
    private val pause: RateLimitPause = RateLimitPause(),
    private val sleep: (Long) -> Unit = Thread::sleep,
    /** False for plugin runtimes (LNReader, media, Nuvio, book files): they handle a check themselves. */
    private val solveChecks: Boolean = true,
) : Interceptor {

    /** The same gate and pause, but a check answer goes back to the caller untouched. */
    fun withoutChecks() = SourceResilienceInterceptor(coordinator, env, messages, pause, sleep, solveChecks = false)

    override fun intercept(chain: Interceptor.Chain): Response {
        val request = chain.request()
        val host = request.url.host
        val download = isDownload(request)
        val id = coordinator.newId()

        when (val answer = pause.request(host, download, env.clock())) {
            is GateAnswer.WaitUntil -> sleepUntil(answer.until)
            is GateAnswer.Fail -> throw rateLimited(answer)
            else -> Unit
        }
        if (solveChecks) coordinator.beforeRequest(host, id)

        var attempt = 1
        var retried = false
        while (true) {
            val response = chain.proceed(request)
            val status = response.code
            if (status < 400) return response
            val headers = response.headers.toMultimap().mapValues { it.value.joinToString(", ") }
            // Bodies are only looked at on these statuses and for HTML (or unknown) content, never for media
            val body = if (status in SNIFF_STATUSES && isHtmlOrUnknown(response.header("Content-Type"))) {
                runCatching { response.peekBody(SNIFF_BYTES).string() }.getOrDefault("")
            } else {
                ""
            }
            when (SourceResilience.classify(status, headers, body, env.nowSeconds())) {
                ResponseOutcome.Challenge -> {
                    if (!solveChecks) return response
                    response.close()
                    // A segment or range request never opens a visible check: it fails with the classified error
                    if (isStreaming(request)) {
                        throw ChallengeDismissedException(
                            messages.challengeDismissed(host),
                            CloudflareBypassException(),
                        )
                    }
                    coordinator.onChallenge(
                        host,
                        id,
                        checkUrl(request),
                        request.header("User-Agent"),
                        request.headers.toMultimap().mapValues { it.value.last() },
                        retried,
                    )
                    retried = true
                }
                ResponseOutcome.Blocked -> {
                    response.close()
                    throw SourceBlockedException(messages.blocked(host))
                }
                is ResponseOutcome.RateLimited -> {
                    val answer = pause.response(host, download, attempt, status, headers, env.clock(), env.nowSeconds())
                    if (answer is GateAnswer.RetryAt) {
                        response.close()
                        sleepUntil(answer.at)
                        attempt++
                    } else {
                        response.close()
                        throw rateLimited(answer as? GateAnswer.Fail ?: GateAnswer.Fail(1))
                    }
                }
                else -> return response
            }
        }
    }

    private fun sleepUntil(at: Double) {
        val ms = ((at - env.clock()) * 1000).toLong()
        if (ms > 0) sleep(ms)
    }

    private fun rateLimited(answer: GateAnswer): SourceRateLimitedException {
        val seconds = (answer as? GateAnswer.Fail)?.seconds ?: ResilienceTimings.DEFAULT_RETRY_AFTER_SECONDS
        return SourceRateLimitedException(seconds, messages.rateLimited(seconds))
    }

    /** A WebView can only load GET and the clearance covers the site, so another method is checked on the root. */
    private fun checkUrl(request: Request): String =
        if (request.method == "GET") {
            request.url.toString()
        } else {
            request.url.newBuilder().encodedPath("/").query(null).fragment(null).build().toString()
        }

    private fun isHtmlOrUnknown(contentType: String?) =
        contentType == null || contentType.contains("html", ignoreCase = true)

    private fun isStreaming(request: Request): Boolean {
        if (request.header("Range") != null) return true
        val accept = request.header("Accept").orEmpty()
        if (accept.startsWith("video/") || accept.startsWith("audio/")) return true
        return request.url.pathSegments.lastOrNull().orEmpty().substringAfterLast('.', "").lowercase() in
            STREAMING_EXTENSIONS
    }

    private fun isDownload(request: Request): Boolean {
        if (request.tag(DownloadRequest::class.java) != null) return true
        val last = request.url.pathSegments.lastOrNull().orEmpty().substringAfterLast('.', "").lowercase()
        return last in DOWNLOAD_EXTENSIONS
    }

    private companion object {
        const val SNIFF_BYTES = 2048L
        val SNIFF_STATUSES = setOf(403, 429, 503)
        val STREAMING_EXTENSIONS = setOf("ts", "m4s", "mp4", "mkv", "webm", "m4a", "mp3", "aac", "m3u8", "mpd")
        val DOWNLOAD_EXTENSIONS = setOf(
            "jpg", "jpeg", "png", "webp", "gif", "avif", "cbz", "zip", "epub", "pdf", "mp4", "mkv", "m4s", "ts",
        )
    }
}
