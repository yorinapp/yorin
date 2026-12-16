package mihon.feature.media.cloudstream

import io.kotest.matchers.shouldBe
import kotlinx.coroutines.runBlocking
import org.junit.jupiter.api.Test

class CloudStreamLinksTest {

    private val repoUrl = "https://r.example.test/x/repo.json"
    private val repo = """{"name":"Example Streams","pluginLists":["plugins.json"]}"""
    private val cs3List =
        """[{"internalName":"A","url":"https://r.example.test/A.cs3"},{"url":"https://r.example.test/B.cs3"}]"""
    private val skyList = """[{"packageName":"a.b.c","url":"https://r.example.test/A.sky"}]"""

    private fun fetch(files: Map<String, String>): suspend (String) -> String? = { files[it] }

    @Test
    fun `the cloudstreamrepo scheme is an https address`() {
        CloudStreamLinks.isCloudStreamLink(" CloudStreamRepo://r.example.test/repo.json") shouldBe true
        CloudStreamLinks.isCloudStreamLink("https://r.example.test/repo.json") shouldBe false
        CloudStreamLinks.httpUrl("cloudstreamrepo://r.example.test/x/repo.json") shouldBe
            "https://r.example.test/x/repo.json"
        CloudStreamLinks.httpUrl("https://r.example.test/repo.json") shouldBe "https://r.example.test/repo.json"
        CloudStreamLinks.httpUrl("cloudstreamrepo://") shouldBe null
        CloudStreamLinks.httpUrl("not a link") shouldBe null
    }

    @Test
    fun `a repository of cs3 extensions is a CloudStream repository`() = runBlocking<Unit> {
        val files = mapOf(repoUrl to repo, "https://r.example.test/x/plugins.json" to cs3List)
        CloudStreamLinks.read(repoUrl, fetch(files)) shouldBe
            CloudStreamRepoInfo(repoUrl, "Example Streams", 2)
        CloudStreamLinks.read("cloudstreamrepo://r.example.test/x/repo.json", fetch(files)) shouldBe
            CloudStreamRepoInfo(repoUrl, "Example Streams", 2)
    }

    @Test
    fun `a plugin list on its own counts too`() = runBlocking<Unit> {
        val url = "https://r.example.test/plugins.json"
        CloudStreamLinks.read(url, fetch(mapOf(url to cs3List))) shouldBe CloudStreamRepoInfo(url, "r.example.test", 2)
    }

    @Test
    fun `SkyStream and Nuvio repositories are not CloudStream ones`() = runBlocking<Unit> {
        val files = mapOf(repoUrl to repo, "https://r.example.test/x/plugins.json" to skyList)
        CloudStreamLinks.read(repoUrl, fetch(files)) shouldBe null
        val nuvio = "https://r.example.test/manifest.json"
        CloudStreamLinks.read(nuvio, fetch(mapOf(nuvio to """{"scrapers":[]}"""))) shouldBe null
        CloudStreamLinks.read("https://r.example.test/missing.json", fetch(emptyMap())) shouldBe null
    }

    @Test
    fun `a list that can't be read is skipped and the others still count`() = runBlocking<Unit> {
        val body = """{"name":"R","pluginLists":["a.json","b.json"]}"""
        val files = mapOf(repoUrl to body, "https://r.example.test/x/b.json" to cs3List)
        CloudStreamLinks.read(repoUrl, fetch(files)) shouldBe CloudStreamRepoInfo(repoUrl, "R", 2)
    }
}
