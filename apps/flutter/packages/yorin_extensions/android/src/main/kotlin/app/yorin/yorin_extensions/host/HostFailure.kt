package app.yorin.yorin_extensions.host

import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import okhttp3.Interceptor
import okhttp3.Response
import java.util.concurrent.ConcurrentLinkedDeque

/**
 * What the app's resilience rules (Dart `classify`) need from a failed HTTP answer: the status, the headers that tell a
 * bot check from a block or a rate limit, the start of the body and the host. Sent in the `details` of an `http` error.
 */
data class HostFailure(
    val status: Int,
    val host: String,
    val headers: Map<String, String>,
    val body: String,
) {
    fun toJson(): JsonObject = buildJsonObject {
        put("status", status)
        put("host", host)
        put("headers", buildJsonObject { headers.forEach { (k, v) -> put(k, v) } })
        put("body", body)
    }

    companion object {
        const val MAX_BODY_BYTES = 2048L
        private val HEADERS = listOf("server", "cf-mitigated", "retry-after", "content-type")

        /** Reads [response] without consuming its body (at most [MAX_BODY_BYTES] of it are peeked). */
        fun of(response: Response): HostFailure {
            val body = runCatching { response.peekBody(MAX_BODY_BYTES).string() }.getOrDefault("")
            return HostFailure(
                status = response.code,
                host = response.request.url.host,
                headers = HEADERS.mapNotNull { name -> response.header(name)?.let { name to it } }.toMap(),
                body = body,
            )
        }
    }
}

/** The latest failed answers, so an `HttpException(code)` thrown by an extension can be given its details. */
object HostFailures {
    private const val KEEP = 32
    private const val FRESH_MILLIS = 60_000L
    private val recent = ConcurrentLinkedDeque<Pair<Long, HostFailure>>()

    fun record(failure: HostFailure) {
        recent.addFirst(System.currentTimeMillis() to failure)
        while (recent.size > KEEP) recent.pollLast()
    }

    /** The newest recent failure with [status]. */
    fun latest(status: Int): HostFailure? {
        val now = System.currentTimeMillis()
        return recent.firstOrNull { (at, f) -> f.status == status && now - at <= FRESH_MILLIS }?.second
    }

    fun clear() = recent.clear()
}

/** Records every answer of status 400 and up for [HostFailures]; passes the answer on unchanged. */
class HostFailureInterceptor : Interceptor {
    override fun intercept(chain: Interceptor.Chain): Response {
        val response = chain.proceed(chain.request())
        if (response.code >= 400) HostFailures.record(HostFailure.of(response))
        return response
    }
}
