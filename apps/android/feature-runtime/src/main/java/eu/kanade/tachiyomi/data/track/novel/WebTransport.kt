package eu.kanade.tachiyomi.data.track.novel

import eu.kanade.tachiyomi.network.await
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import okhttp3.CookieJar
import okhttp3.OkHttpClient
import okhttp3.Request
import java.util.concurrent.TimeUnit

/** The status code and text of one answer. */
data class WebReply(val code: Int, val body: String)

/** Sends one request; tests answer from a script instead of the network. */
fun interface WebTransport {
    suspend fun send(request: Request): WebReply
}

/**
 * The real transport: [client] without the shared cookie jar (the login's own cookie or token is sent by hand),
 * short timeouts, and an answer read to the end (capped, so a wrong page can't fill memory).
 */
class OkHttpWebTransport(client: OkHttpClient) : WebTransport {
    private val client = client.newBuilder()
        .cookieJar(CookieJar.NO_COOKIES)
        .connectTimeout(15, TimeUnit.SECONDS)
        .readTimeout(20, TimeUnit.SECONDS)
        .callTimeout(40, TimeUnit.SECONDS)
        .build()

    override suspend fun send(request: Request): WebReply = withContext(Dispatchers.IO) {
        client.newCall(request).await().use { response ->
            val text = response.peekBody(MAX_BODY).string()
            WebReply(response.code, text)
        }
    }

    private companion object {
        const val MAX_BODY = 4L * 1024 * 1024
    }
}
