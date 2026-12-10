package mihon.feature.novels.runtime

import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.runBlocking
import mihon.feature.media.runtime.MediaBlockedAddressException
import okhttp3.Headers
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.Interceptor
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Protocol
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody
import org.junit.jupiter.api.Test
import org.junit.jupiter.params.ParameterizedTest
import org.junit.jupiter.params.provider.ValueSource
import java.net.InetAddress
import java.net.UnknownHostException

/** Plugin traffic never reaches the device or the local network (the media bridge's guard, reused). */
class NovelGuardedHttpTest {

    private val reached = mutableListOf<String>()

    private val answering = OkHttpClient.Builder()
        .addInterceptor(
            Interceptor { chain ->
                reached += chain.request().url.toString()
                Response.Builder().request(chain.request()).protocol(Protocol.HTTP_1_1).code(200).message("ok")
                    .body("ok".toResponseBody("text/plain".toMediaType())).build()
            },
        )
        .build()

    @ParameterizedTest
    @ValueSource(
        strings = [
            "http://127.0.0.1/", "http://192.168.1.2/", "http://foo.local/", "http://localhost:8080/",
            "http://[::1]/", "http://10.0.0.5/x", "http://169.254.169.254/latest", "http://[::ffff:192.168.0.1]/",
        ],
    )
    fun `plugin requests to local and private addresses are refused`(url: String) {
        val http = NovelBridgeHttp(answering)

        shouldThrow<MediaBlockedAddressException> {
            runBlocking { http.send(NovelHttpRequest(url)) { emptyMap() } }
        }
        reached shouldBe emptyList()
    }

    @Test
    fun `a public name is fetched`() {
        runBlocking { NovelBridgeHttp(answering).send(NovelHttpRequest("https://novels.example/x")) { emptyMap() } }
            .status shouldBe 200
    }

    @Test
    fun `a redirect into the local network is refused at its hop`() {
        val redirecting = OkHttpClient.Builder()
            .addInterceptor(
                Interceptor { chain ->
                    reached += chain.request().url.toString()
                    Response.Builder().request(chain.request()).protocol(Protocol.HTTP_1_1).code(302).message("moved")
                        .header("Location", "http://192.168.1.2/secret")
                        .body("".toResponseBody(null)).build()
                },
            )
            .build()

        shouldThrow<MediaBlockedAddressException> {
            runBlocking {
                NovelGuardedHttp.get(NovelGuardedHttp.client(redirecting), "https://novels.example/a".toHttpUrl(), 5) {
                        _,
                        _,
                    ->
                    Headers.Builder().build()
                }
            }
        }
        reached shouldBe listOf("https://novels.example/a")
    }

    @Test
    fun `a name that resolves to a private address is refused by the dns guard`() {
        val client = OkHttpClient.Builder()
            .dns { listOf(InetAddress.getByAddress(byteArrayOf(10, 0, 0, 7))) }
            .build()

        shouldThrow<UnknownHostException> {
            NovelGuardedHttp.client(client).dns.lookup("novels.example")
        }
    }
}
