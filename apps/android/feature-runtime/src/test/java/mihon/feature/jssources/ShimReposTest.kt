package mihon.feature.jssources

import io.kotest.matchers.shouldBe
import mihon.feature.sources.ShimFixtureSupport
import org.junit.jupiter.api.Test
import java.io.File

/** The repository files the Add sheet reads (Paperback, Mana, Suwatte), from the shared example repositories. */
class ShimReposTest {

    private fun file(path: String) = File(ShimFixtureSupport.fixtures, path).readText()

    @Test
    fun `a paperback repository lists its sources with their code next to the repository`() {
        val repo = ShimRepoReader.read(
            ShimFormat.PAPERBACK,
            "https://example.test/paperback/0.9/stable/versioning.json",
            file("paperback/v09/versioning.json"),
        )
        repo.name shouldBe "Example Paperback Repository"
        val entry = repo.entries.single()
        entry.id shouldBe "ExampleExtension"
        entry.codeUrl shouldBe "https://example.test/paperback/0.9/stable/ExampleExtension/index.js"
        entry.lang shouldBe "en"
        entry.nsfw shouldBe false
        entry.unsupported shouldBe null
        entry.pkg.startsWith("paperback.") shouldBe true
        ShimFormat.ofPkg(entry.pkg) shouldBe ShimFormat.PAPERBACK
    }

    @Test
    fun `a mana tracker and a suwatte tracker are listed but never installed`() {
        val mana = ShimRepoReader.read(
            ShimFormat.MANA,
            "https://example.test/mana/sources.json",
            file("mana/sources.json"),
        )
        mana.entries.map { it.unsupported != null } shouldBe listOf(false, true)
        mana.entries.first().codeUrl shouldBe "https://example.test/mana/sources/Example%20Mana.mana"
        val suwatte = ShimRepoReader.read(
            ShimFormat.SUWATTE,
            "https://example.test/suwatte/runners.json",
            file("suwatte/runners.json"),
        )
        suwatte.entries.map { it.unsupported != null } shouldBe listOf(false, true)
        suwatte.entries.first().codeUrl shouldBe "https://example.test/suwatte/runners/example.stt"
        suwatte.name shouldBe "Example Runners"
    }

    @Test
    fun `a folder is a repository file's address without the file`() {
        ShimRepoReader.folder("https://example.test/repo/versioning.json") shouldBe "https://example.test/repo"
        ShimRepoReader.folder("https://example.test/repo/") shouldBe "https://example.test/repo"
    }
}

class ShimVersionsTest {
    @Test
    fun `versions compare by number`() {
        ShimVersions.isNewer("1.10.0", "1.9.0") shouldBe true
        ShimVersions.isNewer("1.3", "1.3.0") shouldBe false
        ShimVersions.isNewer("0.4.0", "0.4.1") shouldBe false
        ShimVersions.isNewer("2", "1.9.9") shouldBe true
    }
}
