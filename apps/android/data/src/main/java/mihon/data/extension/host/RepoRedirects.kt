package mihon.data.extension.host

import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import java.io.IOException

/**
 * Redirects on repository fetches (indexes, extension lists) and APK downloads: up to [MAX_REDIRECTS], the Location
 * resolved against the answering address, never from https to http. Pure, so the shared extension host and Android
 * follow them the same way; golden cases in `contracts/fixtures/extension-host/redirects.json`. Not for an
 * extension's own requests, which keep OkHttp's rules.
 */
object RepoRedirects {

    const val MAX_REDIRECTS = 5

    private val REDIRECTS = setOf(301, 302, 303, 307, 308)

    sealed interface Next {
        /** [status] is the answer. */
        data object Done : Next

        data class Follow(val url: String) : Next

        /** `tooManyRedirects`, `insecureRedirect` or `badRedirect`. */
        data class Refuse(val code: String) : Next
    }

    /** What to do with a [status] answer of [from]; [hop] is this redirect's number, 1 for the first. */
    fun next(from: String, status: Int, location: String?, hop: Int): Next {
        if (status !in REDIRECTS) return Next.Done
        val base = from.toHttpUrlOrNull() ?: return Next.Refuse(BAD_REDIRECT)
        val target = location?.trim()?.takeIf { it.isNotEmpty() }?.let { base.resolve(it) }
            ?: return Next.Refuse(BAD_REDIRECT)
        if (hop > MAX_REDIRECTS) return Next.Refuse(TOO_MANY_REDIRECTS)
        if (base.isHttps && !target.isHttps) return Next.Refuse(INSECURE_REDIRECT)
        return Next.Follow(target.toString())
    }

    /** One answer: [body] is read for 2xx only. */
    class Answer(val status: Int, val location: String?, val body: ByteArray)

    /** A fetch that failed by these rules or by its status; [code] as in `repo-resolve.json`. */
    class FetchException(val code: String, message: String) : IOException(message)

    /**
     * The body of [url], following redirects by these rules with [get] (one request, no redirects of its own).
     * Throws [FetchException] for a refused redirect or a status outside 200-299.
     */
    suspend fun fetch(url: String, get: suspend (String) -> Answer): ByteArray {
        var address = url
        var hop = 1
        while (true) {
            val answer = get(address)
            when (val next = next(address, answer.status, answer.location, hop)) {
                is Next.Follow -> address = next.url
                is Next.Refuse -> throw FetchException(next.code, "${next.code} at $address")
                Next.Done -> {
                    if (answer.status !in 200..299) throw FetchException(HTTP, "HTTP ${answer.status} for $address")
                    return answer.body
                }
            }
            hop++
        }
    }

    const val TOO_MANY_REDIRECTS = "tooManyRedirects"
    const val INSECURE_REDIRECT = "insecureRedirect"
    const val BAD_REDIRECT = "badRedirect"
    const val HTTP = "http"
}
