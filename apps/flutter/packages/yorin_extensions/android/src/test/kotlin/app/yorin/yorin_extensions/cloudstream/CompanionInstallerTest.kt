package app.yorin.yorin_extensions.cloudstream

import io.kotest.matchers.shouldBe
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.io.TempDir
import java.io.File

class CompanionInstallerTest {

    @TempDir
    lateinit var dir: File

    private class Device(var installed: Boolean = false, val appearsAfterPolls: Int = 2) {
        val stages = mutableListOf<InstallStage>()
        val downloads = mutableListOf<String>()
        val handedOver = mutableListOf<String>()
        var polls = 0
        var clock = 0L
    }

    private fun installer(
        device: Device,
        signers: List<String>? = listOf("AA"),
        own: Set<String> = setOf("aa"),
        failDownload: Boolean = false,
        failInstall: Boolean = false,
        appears: Boolean = true,
    ) = CompanionInstaller(
        download = { url, into ->
            if (failDownload) throw java.io.IOException("offline")
            device.downloads += url
            into.writeText("apk")
        },
        archiveSigners = { signers },
        ownSigners = { own },
        handToSystem = { apk, pkg ->
            if (failInstall) throw IllegalStateException("no installer")
            apk.exists() shouldBe true
            device.handedOver += pkg
        },
        isInstalled = {
            if (device.handedOver.isNotEmpty() && appears && ++device.polls > device.appearsAfterPolls) device.installed = true
            device.installed
        },
        pause = { device.clock += it },
        now = { device.clock },
        waitMillis = 10_000,
        pollMillis = 500,
    )

    @Test
    fun `downloads, checks the key, hands it to Android and waits until it appears`() {
        val device = Device()
        val outcome = installer(device).install(false, dir) { device.stages += it }
        outcome shouldBe InstallOutcome(true)
        device.downloads shouldBe listOf("https://github.com/yorinapp/yorin-server/releases/latest/download/Yorin-CloudStream.apk")
        device.handedOver shouldBe listOf("app.yorin.cloudstream")
        device.stages shouldBe listOf(InstallStage.DOWNLOADING, InstallStage.INSTALLING)
        File(dir, "app.yorin.cloudstream.apk").exists() shouldBe false
    }

    @Test
    fun `the Nightly app installs the Nightly add-on`() {
        val device = Device()
        installer(device).install(true, dir) { }
        device.downloads.single().endsWith("Yorin-CloudStream-Nightly.apk") shouldBe true
        device.handedOver shouldBe listOf("app.yorin.cloudstream.nightly")
    }

    @Test
    fun `an add-on that is already there is not downloaded again`() {
        val device = Device(installed = true)
        installer(device).install(false, dir) { device.stages += it } shouldBe InstallOutcome(true)
        device.downloads shouldBe emptyList()
        device.stages shouldBe emptyList()
    }

    @Test
    fun `an APK signed with another key is refused before Android sees it`() {
        val device = Device()
        installer(device, signers = listOf("BB")).install(false, dir) { device.stages += it } shouldBe InstallOutcome(false, "untrusted")
        device.handedOver shouldBe emptyList()
        device.stages shouldBe listOf(InstallStage.DOWNLOADING)
    }

    @Test
    fun `an unreadable APK, a failed download and a failed hand over each say so`() {
        installer(Device(), signers = null).install(false, dir) { } shouldBe InstallOutcome(false, "malformed")
        installer(Device(), failDownload = true).install(false, dir) { } shouldBe InstallOutcome(false, "download")
        installer(Device(), failInstall = true).install(false, dir) { } shouldBe InstallOutcome(false, "install")
    }

    @Test
    fun `an install the user never confirms times out`() {
        val device = Device()
        installer(device, appears = false).install(false, dir) { } shouldBe InstallOutcome(false, "timeout")
    }

    @Test
    fun `an own key list that is empty accepts nothing`() {
        CompanionSigning.accepts(listOf("aa"), emptySet()) shouldBe false
        CompanionSigning.accepts(null, setOf("aa")) shouldBe false
        CompanionSigning.accepts(listOf("AA"), setOf("aa")) shouldBe true
    }
}
