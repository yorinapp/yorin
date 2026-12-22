package mihon.feature.yorinserver

import mihon.feature.media.core.MediaHttp
import mihon.feature.media.core.MediaHttpResponse
import java.io.IOException

/** A server on the other end: answers by `METHOD url`, records every request, and can be switched off. */
class FakeYorinHttp : MediaHttp {
    class Request(val method: String, val url: String, val body: String?)

    val requests = mutableListOf<Request>()
    private val answers = LinkedHashMap<String, MediaHttpResponse>()
    var down = false

    fun on(method: String, url: String, status: Int = 200, body: String = "") {
        answers["$method $url"] = MediaHttpResponse(status, body)
    }

    private fun answer(method: String, url: String, body: String?): MediaHttpResponse {
        requests += Request(method, url, body)
        if (down) throw IOException("no route")
        return answers["$method $url"] ?: MediaHttpResponse(404, """{"error":"not found"}""")
    }

    override suspend fun get(url: String, headers: Map<String, String>) = answer("GET", url, null)

    override suspend fun postJson(url: String, body: String, headers: Map<String, String>) = answer("POST", url, body)

    override suspend fun delete(url: String, headers: Map<String, String>) = answer("DELETE", url, null)
}
