package eu.kanade.tachiyomi.network.resilience

import java.time.ZoneOffset
import java.time.ZonedDateTime
import java.time.format.DateTimeFormatter
import java.util.Locale
import kotlin.math.ceil

/** The numbers of `contracts/fixtures/sources/resilience/timings.json`. */
object ResilienceTimings {
    const val HIDDEN_ATTEMPT_SECONDS = 10.0
    const val DISMISS_COOLDOWN_SECONDS = 300.0
    const val DEFAULT_RETRY_AFTER_SECONDS = 30
    const val MIN_RETRY_AFTER_SECONDS = 1
    const val MAX_RETRY_AFTER_SECONDS = 300
    const val DOWNLOAD_RETRIES_AFTER_PAUSE = 1
    const val BODY_SNIFF_BYTES = 16384
}

/** What an HTTP answer means for a source (`classify` in the shared rules). */
sealed interface ResponseOutcome {
    data object Ok : ResponseOutcome
    data object Challenge : ResponseOutcome
    data object Blocked : ResponseOutcome
    data class RateLimited(val retryAfterSeconds: Int) : ResponseOutcome
    data class HttpError(val status: Int) : ResponseOutcome
}

object SourceResilience {

    private val checkMarks = listOf("just a moment", "cf-chl", "challenge-platform", "turnstile")
    private val blockMarks = listOf(
        "sorry, you have been blocked",
        "you are unable to access",
        "cf-error-details",
        "error code: 1020",
        "access denied | ",
    )
    private val challengeStatuses = setOf(403, 429, 503)
    private val httpDate = Regex("^[A-Za-z]{3}, \\d{2} [A-Za-z]{3} \\d{4} \\d{2}:\\d{2}:\\d{2} GMT$")

    /**
     * [headers] may use any case for names; [body] is the start of the body (more than the sniff size is cut);
     * [nowSeconds] is Unix seconds, the clock for an HTTP-date `Retry-After`.
     */
    fun classify(status: Int, headers: Map<String, String>, body: String, nowSeconds: Long): ResponseOutcome {
        if (status in 100..399) return ResponseOutcome.Ok
        // Cloudflare's origin errors (520 to 527): the site is down. Their pages carry `cf-error-details` like a refusal.
        if (status in 520..527) return ResponseOutcome.HttpError(status)
        val lower = headers.entries.associate { it.key.lowercase(Locale.ROOT) to it.value.trim() }
        val head = body.take(ResilienceTimings.BODY_SNIFF_BYTES).lowercase(Locale.ROOT)
        val check = checkMarks.any { it in head }
        val blockPage = !check && blockMarks.any { it in head }
        if (status in challengeStatuses && lower["cf-mitigated"]?.lowercase(Locale.ROOT) == "challenge") {
            return ResponseOutcome.Challenge
        }
        if (blockPage) return ResponseOutcome.Blocked
        if (status in challengeStatuses && check) return ResponseOutcome.Challenge
        if ((status == 403 || status == 503) &&
            lower["server"]?.lowercase(Locale.ROOT)?.contains("cloudflare") == true &&
            lower["content-type"]?.lowercase(Locale.ROOT)?.contains("text/html") == true
        ) {
            return ResponseOutcome.Challenge
        }
        val retryAfter = lower["retry-after"]
        if (status == 429 || (status == 503 && retryAfter != null)) {
            return ResponseOutcome.RateLimited(retryAfterSeconds(retryAfter, nowSeconds))
        }
        return ResponseOutcome.HttpError(status)
    }

    /** Digits are seconds, an IMF-fixdate is the seconds from now (rounded up); else 30; clamped to 1..300. */
    fun retryAfterSeconds(value: String?, nowSeconds: Long): Int {
        var seconds = ResilienceTimings.DEFAULT_RETRY_AFTER_SECONDS.toLong()
        val v = value?.trim()
        if (v != null) {
            if (v.isNotEmpty() && v.all { it in '0'..'9' }) {
                seconds = v.toLongOrNull() ?: ResilienceTimings.MAX_RETRY_AFTER_SECONDS.toLong()
            } else if (httpDate.matches(v)) {
                runCatching {
                    val at = ZonedDateTime.parse(v, DateTimeFormatter.RFC_1123_DATE_TIME.withZone(ZoneOffset.UTC))
                    seconds = ceil((at.toEpochSecond() - nowSeconds).toDouble()).toLong()
                }
            }
        }
        return seconds.coerceIn(
            ResilienceTimings.MIN_RETRY_AFTER_SECONDS.toLong(),
            ResilienceTimings.MAX_RETRY_AFTER_SECONDS.toLong(),
        ).toInt()
    }

    /** A cookie as the WebView holds it; [expires] is Unix seconds, null for a session cookie. */
    class ClearanceCookie(val name: String, val value: String, val domain: String, val expires: Long? = null)

    /** True when a new, live `cf_clearance` covers [host] (`challengeSolved`). */
    fun challengeSolved(cookies: List<ClearanceCookie>, host: String, before: String?, nowSeconds: Long): Boolean {
        val h = host.lowercase(Locale.ROOT)
        return cookies.any { c ->
            if (c.name != "cf_clearance" || c.value.isEmpty() || c.value == before) return@any false
            if (c.expires != null && c.expires <= nowSeconds) return@any false
            val d = c.domain.lowercase(Locale.ROOT).removePrefix(".")
            h == d || h.endsWith(".$d")
        }
    }

    enum class ListAction { Retry, OpenInWebView }

    enum class ListKind { Results, EmptyFirstPage, Empty, EndOfList }

    /** [hintKey] is `source.empty.checkInWebView` when the first page of a source with a site is empty. */
    data class ListState(val kind: ListKind, val actions: List<ListAction>, val hintKey: String? = null)

    /** `listState` for a browse, search or latest load that did not throw. */
    fun listState(page: Int, itemCount: Int, hasSite: Boolean): ListState = when {
        itemCount > 0 -> ListState(ListKind.Results, emptyList())
        page > 1 -> ListState(ListKind.EndOfList, emptyList())
        hasSite -> ListState(
            ListKind.EmptyFirstPage,
            listOf(ListAction.Retry, ListAction.OpenInWebView),
            "source.empty.checkInWebView",
        )
        else -> ListState(ListKind.Empty, listOf(ListAction.Retry))
    }
}
