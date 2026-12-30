package app.yorin.yorin_extensions.host

import io.kotest.matchers.shouldBe
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonObject
import okhttp3.Protocol
import okhttp3.Request
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody
import org.junit.jupiter.api.Test
import java.util.Base64

/**
 * The rules ported from native: field 105's restore (PreferenceRestorer), the account's `source:<id>` settings
 * (AndroidSetupDevice), the update route (ExtensionInstaller.installApk) and the JS source's request (JsHttp.kt).
 */
class SourcePreferencesAndHttpTest {

    private fun items(text: String) = Json.parseToJsonElement(text).let { (it as kotlinx.serialization.json.JsonArray).map { e -> e.jsonObject } }

    private fun obj(text: String): JsonObject = Json.parseToJsonElement(text).jsonObject

    @Test
    fun `a restored value is written over nothing or over its own type, never over another type`() {
        val existing = mapOf<String, Any?>("lang" to "en", "quality" to 3, "flag" to true, "tags" to setOf("a"))
        val writes = SourcePreferenceFiles.restoreWrites(
            existing,
            items(
                """[
                {"key":"lang","type":"string","value":"es"},
                {"key":"quality","type":"string","value":"high"},
                {"key":"quality2","type":"int","value":7},
                {"key":"flag","type":"boolean","value":false},
                {"key":"flag","type":"int","value":1},
                {"key":"tags","type":"stringSet","value":["b","c"]},
                {"key":"ratio","type":"float","value":1.5},
                {"key":"stamp","type":"long","value":9000000000}
                ]""",
            ),
        )
        writes shouldBe listOf(
            SourcePreferenceWrite.Text("lang", "es"),
            SourcePreferenceWrite.Int("quality2", 7),
            SourcePreferenceWrite.Bool("flag", false),
            SourcePreferenceWrite.Strings("tags", setOf("b", "c")),
            SourcePreferenceWrite.Float("ratio", 1.5f),
            SourcePreferenceWrite.Long("stamp", 9_000_000_000),
        )
    }

    @Test
    fun `the account's settings keep a stored number's type and leave secrets out`() {
        val existing = mapOf<String, Any?>("ratio" to 1f, "stamp" to 5L)
        val writes = SourcePreferenceFiles.settingWrites(
            existing,
            obj("""{"ratio":2,"stamp":6,"count":3,"huge":9000000000,"password":"x","sessionId":"y","name":"n","on":true,"tags":["z"],"gone":null}"""),
        )
        writes shouldBe listOf(
            SourcePreferenceWrite.Float("ratio", 2f),
            SourcePreferenceWrite.Long("stamp", 6),
            SourcePreferenceWrite.Int("count", 3),
            SourcePreferenceWrite.Long("huge", 9_000_000_000),
            SourcePreferenceWrite.Text("name", "n"),
            SourcePreferenceWrite.Bool("on", true),
            SourcePreferenceWrite.Strings("tags", setOf("z")),
            SourcePreferenceWrite.Remove("gone"),
        )
        SourcePreferenceFiles.readable(mapOf("token" to "t", "a" to 1, "b" to setOf("y", "x"))).toString() shouldBe
            """{"a":1,"b":["x","y"]}"""
    }

    @Test
    fun `only an update of an extension installed as its own app goes through Android's installer`() {
        InstallRoutes.of(installedAsSharedApp = true) shouldBe InstallRoute.SYSTEM_INSTALLER
        InstallRoutes.of(installedAsSharedApp = false) shouldBe InstallRoute.PRIVATE_COPY
    }

    @Test
    fun `a new install follows the installer preference, an update of a private copy stays private`() {
        InstallRoutes.of(false, false, InstallerChoice.PACKAGE_INSTALLER) shouldBe InstallRoute.SYSTEM_INSTALLER
        InstallRoutes.of(false, false, InstallerChoice.LEGACY) shouldBe InstallRoute.SYSTEM_INSTALLER
        InstallRoutes.of(false, false, InstallerChoice.PRIVATE) shouldBe InstallRoute.PRIVATE_COPY
        InstallRoutes.of(false, true, InstallerChoice.PACKAGE_INSTALLER) shouldBe InstallRoute.PRIVATE_COPY
        InstallRoutes.of(true, true, InstallerChoice.PRIVATE) shouldBe InstallRoute.SYSTEM_INSTALLER
    }

    @Test
    fun `the installer choice is private when absent, and MIUI uses Legacy instead of PackageInstaller`() {
        InstallerChoice.of(null, false) shouldBe InstallerChoice.PRIVATE
        InstallerChoice.of("packageInstaller", false) shouldBe InstallerChoice.PACKAGE_INSTALLER
        InstallerChoice.of("packageInstaller", true) shouldBe InstallerChoice.LEGACY
        InstallerChoice.of("private", true) shouldBe InstallerChoice.PRIVATE
    }

    @Test
    fun `an extension's failure on a thread of its own is told apart from the app's`() {
        ExtensionCrashGuard.isFromExtension(NoClassDefFoundError("okhttp3/brotli/BrotliInterceptor")) shouldBe true
        ExtensionCrashGuard.isFromExtension(IllegalStateException("outer", NoClassDefFoundError("x"))) shouldBe true
        ExtensionCrashGuard.isFromExtension(IllegalStateException("plain")) shouldBe false
    }

    @Test
    fun `a JS request keeps header names, the body and the method`() {
        val body = Base64.getEncoder().encodeToString("a=1".toByteArray())
        val request = HostHttp.buildRequest(
            obj("""{"url":"https://mangafire.to/ajax?x=1","method":"post","headers":{"X-Requested-With":"XMLHttpRequest","Content-Type":"application/x-www-form-urlencoded"},"bodyBase64":"$body"}"""),
        )
        request.method shouldBe "POST"
        request.url.toString() shouldBe "https://mangafire.to/ajax?x=1"
        request.headers.names().contains("X-Requested-With") shouldBe true
        request.header("content-type") shouldBe "application/x-www-form-urlencoded"
        val buffer = okio.Buffer().also { request.body!!.writeTo(it) }
        buffer.readUtf8() shouldBe "a=1"
        HostHttp.buildRequest(obj("""{"url":"https://a.example/","method":"POST"}""")).body!!.contentLength() shouldBe 0
        HostHttp.buildRequest(obj("""{"url":"https://a.example/"}""")).body shouldBe null
    }

    @Test
    fun `a JS answer carries the status, the final address and lower case headers`() {
        val response = Response.Builder()
            .request(Request.Builder().url("https://mangafire.to/final").build())
            .protocol(Protocol.HTTP_1_1)
            .code(404)
            .message("Not Found")
            .header("Content-Type", "text/html")
            .addHeader("Set-Cookie", "a=1")
            .addHeader("Set-Cookie", "b=2")
            .body("nope".toResponseBody())
            .build()
        val json = HostHttp.encode(response)
        json.toString() shouldBe
            """{"status":404,"url":"https://mangafire.to/final","headers":{"content-type":"text/html","set-cookie":"a=1"},"bodyBase64":"bm9wZQ=="}"""
    }
}
