package eu.kanade.tachiyomi.network

import io.kotest.matchers.shouldBe
import kotlinx.coroutines.runBlocking
import okhttp3.CacheControl
import okhttp3.Headers
import okhttp3.OkHttpClient
import okhttp3.Protocol
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody
import org.junit.jupiter.api.Test
import java.lang.reflect.Modifier

/** Extensions link to these by name and JVM descriptor, so a rename or a changed default breaks installed extensions. */
class RequestsApiTest {

    /** What a lib-16 extension does: the call below compiles to `RequestsKt.get$default`. */
    private class FakeExtension(private val client: OkHttpClient) {
        suspend fun fetch(): String = client.get("https://example.test/a").body.string()
        suspend fun send(): String = client.post("https://example.test/b").body.string()
    }

    private fun clientAnswering(body: String) = OkHttpClient.Builder()
        .addInterceptor { chain ->
            Response.Builder()
                .request(chain.request())
                .protocol(Protocol.HTTP_1_1)
                .code(200)
                .message("OK")
                .body(body.toResponseBody())
                .build()
        }
        .build()

    @Test
    fun `get with defaults exposes the descriptor extensions are compiled against`() {
        val method = Class.forName("eu.kanade.tachiyomi.network.RequestsKt").declaredMethods.single {
            it.name == "get\$default" && it.parameterTypes.first() == OkHttpClient::class.java &&
                it.parameterTypes[1] == String::class.java
        }
        Modifier.isStatic(method.modifiers) shouldBe true
        method.parameterTypes.toList() shouldBe listOf(
            OkHttpClient::class.java,
            String::class.java,
            Headers::class.java,
            CacheControl::class.java,
            kotlin.coroutines.Continuation::class.java,
            Int::class.javaPrimitiveType,
            Any::class.java,
        )
        method.returnType shouldBe Any::class.java
    }

    @Test
    fun `post and the HttpUrl get overload exist too`() {
        val names = Class.forName("eu.kanade.tachiyomi.network.RequestsKt").declaredMethods.map { it.name }
        names.contains("post\$default") shouldBe true
        names.count { it == "get\$default" } shouldBe 2
    }

    @Test
    fun `a fake extension can call them`(): Unit = runBlocking {
        val extension = FakeExtension(clientAnswering("ok"))
        extension.fetch() shouldBe "ok"
        extension.send() shouldBe "ok"
    }
}
