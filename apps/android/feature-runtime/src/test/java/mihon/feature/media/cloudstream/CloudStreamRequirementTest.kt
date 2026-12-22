package mihon.feature.media.cloudstream

import io.kotest.matchers.shouldBe
import org.junit.jupiter.api.Test

class CloudStreamRequirementTest {

    @Test
    fun `reads the add-on version code from the manifest`() {
        val body = """{"x":1,"addon":{"versionCode":5,"versionName":"1.0.4","url":"Yorin-CloudStream.apk"}}"""
        CloudStreamRequirement.parseManifest(body) shouldBe 5L
    }

    @Test
    fun `a manifest without the field or broken gives null`() {
        CloudStreamRequirement.parseManifest("""{"version":"1"}""") shouldBe null
        CloudStreamRequirement.parseManifest("""{"addon":{"versionName":"1"}}""") shouldBe null
        CloudStreamRequirement.parseManifest("""{"addon":{"versionCode":"x"}}""") shouldBe null
        CloudStreamRequirement.parseManifest("""{"addon":{"versionCode":0}}""") shouldBe null
        CloudStreamRequirement.parseManifest("""{"addon":3}""") shouldBe null
        CloudStreamRequirement.parseManifest("not json") shouldBe null
    }

    @Test
    fun `required is the larger of the minimum and the remote code`() {
        CloudStreamRequirement.required(false, null) shouldBe 2L
        CloudStreamRequirement.required(false, 1) shouldBe 2L
        CloudStreamRequirement.required(false, 7) shouldBe 7L
    }

    @Test
    fun `nightly uses only the minimum`() {
        CloudStreamRequirement.required(true, 9) shouldBe 2L
    }

    @Test
    fun `update is required only for an installed older add-on`() {
        CloudStreamRequirement.updateRequired(1, 2) shouldBe true
        CloudStreamRequirement.updateRequired(2, 2) shouldBe false
        CloudStreamRequirement.updateRequired(3, 2) shouldBe false
        CloudStreamRequirement.updateRequired(null, 2) shouldBe false
    }

    @Test
    fun `the manifest is fetched once per start and every six hours`() {
        val hour = 60 * 60 * 1000L
        CloudStreamRequirement.shouldFetch(10 * hour, 9 * hour, false) shouldBe true
        CloudStreamRequirement.shouldFetch(10 * hour, 9 * hour, true) shouldBe false
        CloudStreamRequirement.shouldFetch(16 * hour, 10 * hour, true) shouldBe true
        CloudStreamRequirement.shouldFetch(10 * hour, 0, true) shouldBe true
    }

    @Test
    fun `a failed update with the old add-on still installed is a failure`() {
        CloudStreamRequirement.installSucceeded(true, true, false, 1L, 2L) shouldBe false
        CloudStreamRequirement.installSucceeded(true, true, false, 2L, 2L) shouldBe true
        CloudStreamRequirement.installSucceeded(true, true, true, 1L, 2L) shouldBe true
    }

    @Test
    fun `a first install is done once the add-on is there`() {
        CloudStreamRequirement.installSucceeded(false, true, false, null, 2L) shouldBe true
        CloudStreamRequirement.installSucceeded(false, false, false, null, 2L) shouldBe false
    }
}
