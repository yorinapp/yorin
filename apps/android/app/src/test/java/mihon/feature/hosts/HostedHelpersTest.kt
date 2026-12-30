package mihon.feature.hosts

import eu.kanade.tachiyomi.data.backup.MangaRepoBackup
import io.kotest.matchers.shouldBe
import org.junit.jupiter.api.Test
import java.io.File
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream

class HostedHelpersTest {

    private fun zip(vararg names: String): File {
        val file = File.createTempFile("hosted", ".jar").apply { deleteOnExit() }
        ZipOutputStream(file.outputStream()).use { out ->
            names.forEach {
                out.putNextEntry(ZipEntry(it))
                out.write(byteArrayOf(1))
                out.closeEntry()
            }
        }
        return file
    }

    @Test
    fun `a file with classes dex loads, a plain class JAR is refused in words naming what works`() {
        HostFiles.kind(zip("classes.dex", "META-INF/MANIFEST.MF")) shouldBe HostFileKind.DEX
        HostFiles.kind(zip("a/B.class")) shouldBe HostFileKind.PLAIN_CLASSES
        HostFiles.kind(zip("readme.txt")) shouldBe HostFileKind.NONE
        HostFiles.refusal(HostFileKind.PLAIN_CLASSES).contains("classes.dex") shouldBe true
    }

    @Test
    fun `Shosetsu libraries are the require calls of a script`() {
        ShosetsuRequires.names("local a = require(\"one\")\nlocal b = require 'two'\nrequire(\"one\")") shouldBe
            listOf("one", "two")
        ShosetsuVersions.isNewer("1.2.0", "1.1.9") shouldBe true
        ShosetsuVersions.isNewer("1.2", "1.2.0") shouldBe false
    }

    @Test
    fun `an IReader index lists its extensions next to the index`() {
        val body = """[
          {"name":"IReader: Example","pkg":"app.example.one","apk":"one.apk","lang":"en","version":"1.0","code":3,"nsfw":0},
          {"name":"Tachiyomi: Other","pkg":"app.example.two","apk":"two.apk","lang":"en","version":"1","code":1,"nsfw":0},
          {"name":"Example Jar","pkg":"app.example.three","jar":"three.jar","lang":"fr","version":"2","code":4,"nsfw":1}
        ]"""
        val entries = IReaderIndex.parse("https://example.test/repo/index.min.json", body)
        entries.map { it.pkg } shouldBe listOf("app.example.one", "app.example.three")
        entries[0].name shouldBe "Example"
        entries[0].fileUrl shouldBe "https://example.test/repo/apk/one.apk"
        entries[1].fileUrl shouldBe "https://example.test/repo/jar/three.jar"
        entries[1].nsfw shouldBe true
        IReaderIndex.sourceClasses("app.example.one", ".One; app.other.Two ") shouldBe
            listOf("app.example.one.One", "app.other.Two")
    }

    @Test
    fun `backups carry the three formats' repositories and files as manga repos`() {
        MangaRepoBackup.RUNS.containsAll(listOf("kotatsu", "shosetsu", "ireader")) shouldBe true
    }
}

class HeadlessJsTest {
    @Test
    fun `a WebView result is unwrapped to text`() {
        HeadlessJs.unwrap("\"abc\\n\"") shouldBe "abc\n"
        HeadlessJs.unwrap("42") shouldBe "42"
        HeadlessJs.unwrap("null") shouldBe null
        HeadlessJs.unwrap(null) shouldBe null
        HeadlessJs.unwrap("{\"a\":1}") shouldBe "{\"a\":1}"
    }
}

class IReaderPreferenceRowsTest {
    @Test
    fun `stored preferences become typed setting rows`() {
        val prefs = FakePrefs(mapOf("login" to "x", "flag" to true, "count" to 3))
        IReaderSettings.defs(prefs).map { it.key to it.type } shouldBe
            listOf("count" to "number", "flag" to "bool", "login" to "text")
        IReaderSettings.write(prefs, "count", kotlinx.serialization.json.JsonPrimitive(7))
        prefs.all["count"] shouldBe 7
        IReaderSettings.write(prefs, "login", null)
        prefs.all.containsKey("login") shouldBe false
    }
}
