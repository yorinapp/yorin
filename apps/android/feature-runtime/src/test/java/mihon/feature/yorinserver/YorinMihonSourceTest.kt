package mihon.feature.yorinserver

import io.kotest.matchers.shouldBe
import kotlinx.coroutines.test.runTest
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import okhttp3.OkHttpClient
import okhttp3.Request
import org.junit.jupiter.api.Test
import java.util.Base64

class YorinMihonSourceTest {

    @Test
    fun `an image is fetched by the host so the extension's headers apply`() = runTest {
        val calls = mutableListOf<Pair<String, JsonObject>>()
        val source = YorinMihonSource(
            1L,
            "Studio Mac",
            YorinMihonSourceRecord(id = "42", name = "Example", lang = "en"),
            { method, args ->
                calls += method to args
                buildJsonObject {
                    put("imageUrl", "https://example.org/p.png")
                    put("contentType", "image/png")
                    put("data", Base64.getEncoder().encodeToString("png-bytes".toByteArray()))
                }
            },
            OkHttpClient(),
        )
        val response = source.client.newCall(Request.Builder().url("https://example.org/p.png").build()).execute()
        response.use {
            it.code shouldBe 200
            it.header("Content-Type") shouldBe "image/png"
            it.body.string() shouldBe "png-bytes"
        }
        calls.single().first shouldBe "image"
        val page = calls.single().second["page"]!!.jsonObject
        page["imageUrl"]!!.jsonPrimitive.content shouldBe "https://example.org/p.png"
    }
}
