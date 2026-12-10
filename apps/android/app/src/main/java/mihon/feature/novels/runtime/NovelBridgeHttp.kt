package mihon.feature.novels.runtime

import kotlinx.serialization.Serializable
import mihon.feature.media.runtime.MediaBridgeHttp
import mihon.feature.media.runtime.MediaBridgeRequest
import okhttp3.HttpUrl
import okhttp3.OkHttpClient

/** `__novelHost.http`'s request (shared/novel-runtime/README.md, Host contract). */
@Serializable
data class NovelHttpRequest(
    val url: String,
    val method: String = "GET",
    val headers: Map<String, String> = emptyMap(),
    val body: String? = null,
    val bodyBase64: String? = null,
    val encoding: String? = null,
)

@Serializable
data class NovelHttpResponse(
    val status: Int,
    val url: String,
    val headers: Map<String, String>,
    val bodyBase64: String,
)

/**
 * The HTTP half of the host, on the media bridge's client: the app's cookie jar (so a challenge solved in the WebView
 * counts), cache, DNS-over-HTTPS, the private-address guard and the body cap. Every status is a response; the
 * runtime decodes the body (`encoding` included) from [NovelHttpResponse.bodyBase64].
 */
internal class NovelBridgeHttp(base: OkHttpClient) {
    private val http = MediaBridgeHttp(base)

    suspend fun send(request: NovelHttpRequest, extraHeaders: (HttpUrl) -> Map<String, String>): NovelHttpResponse {
        val response = http.send(
            MediaBridgeRequest(
                url = request.url,
                method = request.method,
                headers = request.headers,
                body = request.body,
                bodyBase64 = request.bodyBase64,
                responseType = "base64",
            ),
            extraHeaders,
        )
        return NovelHttpResponse(response.status, response.url, response.headers, response.body)
    }
}
