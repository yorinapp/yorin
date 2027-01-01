package eu.kanade.tachiyomi.data.updater

import io.kotest.matchers.shouldBe
import org.junit.jupiter.api.Test
import tachiyomi.data.release.GitHubAsset
import tachiyomi.data.release.GithubRelease

class NightlyReleaseTest {

    @Test
    fun `derives the versionCode from the nightly version`() {
        NightlyRelease.versionCode("0.22.13-nightly.20261209") shouldBe 26120901
        NightlyRelease.versionCode("0.22.13-nightly.20261209.2") shouldBe 26120902
        NightlyRelease.versionCode("0.22.13") shouldBe null
        NightlyRelease.versionCode("0.22.13-nightly.2026120") shouldBe null
    }

    @Test
    fun `reads the version from the universal APK name only`() {
        NightlyRelease.versionName("YorinNightly-0.23.0-nightly.20261210-universal.apk") shouldBe
            "0.23.0-nightly.20261210"
        NightlyRelease.versionName("YorinNightly-0.23.0-nightly.20261210-arm64.apk") shouldBe null
        NightlyRelease.versionName("Yorin-arm64.apk") shouldBe null
    }

    @Test
    fun `picks the newest published nightly newer than the installed one`() {
        val releases = listOf(
            release("nightly-20261211", "0.23.0-nightly.20261211", draft = true),
            release("nightly-20261210-2", "0.23.0-nightly.20261210.2"),
            release("nightly-20261210", "0.23.0-nightly.20261210"),
            release("nightly-20261209", "0.22.13-nightly.20261209"),
        )

        NightlyRelease.pick(releases, 26120901)?.first?.version shouldBe "nightly-20261210-2"
        NightlyRelease.pick(releases, 26120901)?.third shouldBe "0.23.0-nightly.20261210.2"
        NightlyRelease.pick(releases, 26121002) shouldBe null
    }

    private fun release(tag: String, version: String, draft: Boolean = false): GithubRelease {
        val names = listOf("YorinNightly-$version-universal.apk", "YorinNightly-$version-arm64.apk")
        return GithubRelease(
            version = tag,
            info = "",
            releaseLink = "",
            assets = names.map { GitHubAsset(it, "https://example.com/$it") },
            draft = draft,
        )
    }
}
