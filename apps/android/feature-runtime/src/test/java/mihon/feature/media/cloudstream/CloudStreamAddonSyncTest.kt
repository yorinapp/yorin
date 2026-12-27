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
    fun `the published add-ons against the release key, with the real digests`() {
        val releaseKey = "b6584c67cf96a6b794b9bf52ba297c5b0b6376a2bdd0924157ed5fe067d0e2ab"
        val nightlyAddonKey = "e54d65e40da3be0f3427be306363b13b121a3bae8eb08455082c5b39a88f46b3"
        val own = setOf(releaseKey)
        // v0.1.10 and v0.1.11 carry the release key
        CompanionSigning.verdict(listOf(releaseKey), own) shouldBe CompanionSigning.Verdict.ACCEPTED
        // the 2026-12-16 nightly add-on carries another key: refused, and reported as a key mismatch
        CompanionSigning.verdict(listOf(nightlyAddonKey), own) shouldBe CompanionSigning.Verdict.MISMATCH
        CompanionSigning.failure(CompanionSigning.Verdict.MISMATCH) shouldBe CompanionFailure.SIGNATURE
        // a rotation lineage that still lists the release key is accepted
        CompanionSigning.verdict(listOf(releaseKey, nightlyAddonKey), own) shouldBe CompanionSigning.Verdict.ACCEPTED
        // nothing readable is a different failure than a wrong key
        CompanionSigning.verdict(emptyList(), own) shouldBe CompanionSigning.Verdict.UNREADABLE
        CompanionSigning.failure(CompanionSigning.Verdict.UNREADABLE) shouldBe CompanionFailure.UNREADABLE
        CompanionSigning.verdict(listOf(releaseKey), emptySet()) shouldBe CompanionSigning.Verdict.NO_OWN_KEYS
        CompanionSigning.failure(CompanionSigning.Verdict.NO_OWN_KEYS) shouldBe CompanionFailure.OTHER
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
