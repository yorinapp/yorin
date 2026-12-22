package mihon.feature.media.cloudstream

import io.kotest.matchers.shouldBe
import org.junit.jupiter.api.Test

class CloudStreamAddonSyncTest {

    private fun addon(name: String) = CloudStreamAddon(name, name, "http://127.0.0.1:1/t/x/$name/manifest.json")

    @Test
    fun `new extensions are added and gone ones removed`() {
        val plan = CloudStreamAddonSync.plan(
            companion = listOf(addon("A"), addon("B")),
            existing = listOf(CloudStreamAddonSync.key("B"), CloudStreamAddonSync.key("C")),
        )
        plan.add.map { it.internalName } shouldBe listOf("A")
        plan.keep.map { it.internalName } shouldBe listOf("B")
        plan.remove shouldBe listOf(CloudStreamAddonSync.key("C"))
    }

    @Test
    fun `rows that aren't managed are never touched`() {
        val plan = CloudStreamAddonSync.plan(
            companion = emptyList(),
            existing = listOf("https://v3-cinemeta.strem.io/manifest.json", "stremio-secret://h/1"),
        )
        plan.isEmpty shouldBe true
    }

    @Test
    fun `an add-on that is in step needs nothing`() {
        val plan = CloudStreamAddonSync.plan(listOf(addon("A")), listOf(CloudStreamAddonSync.key("A")))
        plan.isEmpty shouldBe true
        plan.keep.size shouldBe 1
    }

    @Test
    fun `duplicates from the companion count once`() {
        CloudStreamAddonSync.plan(listOf(addon("A"), addon("A")), emptyList()).add.size shouldBe 1
    }

    @Test
    fun `the key marks managed rows and gives the name back`() {
        CloudStreamAddonSync.key("A") shouldBe "cloudstream-addon://A"
        CloudStreamAddonSync.isManaged("cloudstream-addon://A") shouldBe true
        CloudStreamAddonSync.isManaged("https://x.test/manifest.json") shouldBe false
        CloudStreamAddonSync.internalName("cloudstream-addon://A") shouldBe "A"
    }

    @Test
    fun `the APK must carry one of Yorin's own certificates`() {
        val own = setOf("AA11", "bb22")
        CompanionSigning.accepts(listOf("aa11"), own) shouldBe true
        CompanionSigning.accepts(listOf("cc33", "BB22"), own) shouldBe true
        CompanionSigning.accepts(listOf("cc33"), own) shouldBe false
        CompanionSigning.accepts(emptyList(), own) shouldBe false
        CompanionSigning.accepts(null, own) shouldBe false
        CompanionSigning.accepts(listOf("aa11"), emptySet()) shouldBe false
    }

    @Test
    fun `extensions installed here but not in a wiped companion are installed again`() {
        fun ext(name: String, installed: Int?) = CloudStreamExtension(name, version = 2, installedVersion = installed)
        val saved = listOf(
            CloudStreamRepo(
                "https://r.example.test/a.json",
                extensions = listOf(ext("A", 2), ext("B", null), ext("C", 1)),
            ),
            CloudStreamRepo("https://r.example.test/gone.json", extensions = listOf(ext("D", 1))),
        )
        val remote = listOf(
            CloudStreamRepo(
                "https://r.example.test/a.json",
                extensions = listOf(ext("A", null), ext("B", null), ext("C", 2)),
            ),
        )
        CloudStreamAddonSync.toReinstall(saved, remote) shouldBe listOf("https://r.example.test/a.json" to "A")
    }
}
