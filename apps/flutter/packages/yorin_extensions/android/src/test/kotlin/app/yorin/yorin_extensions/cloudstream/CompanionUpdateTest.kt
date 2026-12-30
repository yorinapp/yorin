package app.yorin.yorin_extensions.cloudstream

import app.yorin.yorin_extensions.host.InstallStatusNotes
import io.kotest.matchers.shouldBe
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.io.TempDir
import java.io.File

class CompanionUpdateTest {

    @TempDir
    lateinit var dir: File

    private class Device(var code: Long?, var failure: String? = null, var canInstall: Boolean = true) {
        var clock = 0L
        val downloads = mutableListOf<String>()
        var handedOver = 0
    }

    private fun installer(
        device: Device,
        installedKeys: Set<String>? = setOf("aa"),
        appliesUpdate: Boolean = true,
    ) = CompanionInstaller(
        download = { url, into ->
            device.downloads += url
            into.writeText("apk")
        },
        archiveSigners = { listOf("AA") },
        ownSigners = { setOf("aa") },
        handToSystem = { _, _ ->
            device.handedOver++
            if (appliesUpdate) device.code = 5
        },
        isInstalled = { device.code != null },
        versionCode = { device.code },
        installedSigners = { installedKeys },
        recordedFailure = { device.failure.also { device.failure = null } },
        canInstall = { device.canInstall },
        pause = { device.clock += it },
        now = { device.clock },
        waitMillis = 10_000,
        pollMillis = 500,
    )

    @Test
    fun `an installed add-on below the required code is downloaded and installed again`() {
        val device = Device(code = 1)
        installer(device).install(false, dir, requiredVersionCode = 2) { } shouldBe InstallOutcome(true)
        device.downloads.size shouldBe 1
        device.handedOver shouldBe 1
    }

    @Test
    fun `an add-on that meets the required code is left alone`() {
        val device = Device(code = 2)
        installer(device).install(false, dir, requiredVersionCode = 2) { } shouldBe InstallOutcome(true)
        device.downloads shouldBe emptyList()
    }

    @Test
    fun `an update that never takes effect times out as a failure`() {
        val device = Device(code = 1)
        installer(device, appliesUpdate = false).install(false, dir, requiredVersionCode = 2) { } shouldBe
            InstallOutcome(false, "timeout")
    }

    @Test
    fun `an add-on signed with another key fails at once without a download`() {
        val device = Device(code = 1)
        installer(device, installedKeys = setOf("bb")).install(false, dir, requiredVersionCode = 2) { } shouldBe
            InstallOutcome(false, "conflict")
        device.downloads shouldBe emptyList()
    }

    @Test
    fun `what Android's installer reports ends the wait with that reason`() {
        val device = Device(code = null)
        device.failure = null
        val installer = CompanionInstaller(
            download = { _, into -> into.writeText("apk") },
            archiveSigners = { listOf("AA") },
            ownSigners = { setOf("aa") },
            handToSystem = { _, _ -> device.failure = "blocked" },
            isInstalled = { false },
            recordedFailure = { device.failure },
            pause = { device.clock += it },
            now = { device.clock },
            waitMillis = 10_000,
        )
        installer.install(false, dir) { } shouldBe InstallOutcome(false, "blocked")
    }

    @Test
    fun `a timeout while Android blocks installs from Yorin says blocked`() {
        val device = Device(code = null, canInstall = false)
        val installer = CompanionInstaller(
            download = { _, into -> into.writeText("apk") },
            archiveSigners = { listOf("AA") },
            ownSigners = { setOf("aa") },
            handToSystem = { _, _ -> },
            isInstalled = { false },
            canInstall = { false },
            pause = { device.clock += it },
            now = { device.clock },
            waitMillis = 10_000,
        )
        installer.install(false, dir) { } shouldBe InstallOutcome(false, "blocked")
    }

    @Test
    fun `installer statuses read as reasons`() {
        InstallStatusNotes.codeOf(2, null) shouldBe "blocked"
        InstallStatusNotes.codeOf(5, null) shouldBe "conflict"
        InstallStatusNotes.codeOf(7, null) shouldBe "conflict"
        InstallStatusNotes.codeOf(1, "INSTALL_FAILED_UPDATE_INCOMPATIBLE: x") shouldBe "conflict"
        InstallStatusNotes.codeOf(3, null) shouldBe "cancelled"
        InstallStatusNotes.codeOf(1, "boom") shouldBe "install"
    }
}
