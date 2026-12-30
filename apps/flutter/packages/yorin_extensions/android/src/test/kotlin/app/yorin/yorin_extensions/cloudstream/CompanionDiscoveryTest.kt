package app.yorin.yorin_extensions.cloudstream

import io.kotest.matchers.shouldBe
import org.junit.jupiter.api.Test

class CompanionDiscoveryTest {

    private class Packages(val installed: Map<String, String>) : CompanionPackages {
        override fun versionName(pkg: String) = installed[pkg]
    }

    private val shake = Handshake(port = 4242, token = "t0ken", apiVersion = 1, versionName = "1.0.1")

    @Test
    fun `the package and handshake address follow Yorin and Nightly`() {
        CloudStreamContract.packageName(false) shouldBe "app.yorin.cloudstream"
        CloudStreamContract.packageName(true) shouldBe "app.yorin.cloudstream.nightly"
        CloudStreamContract.handshakeUri(false) shouldBe "content://app.yorin.cloudstream.bridge/handshake"
        CloudStreamContract.handshakeUri(true) shouldBe "content://app.yorin.cloudstream.nightly.bridge/handshake"
        CloudStreamContract.PERMISSION shouldBe "app.yorin.cloudstream.permission.BRIDGE"
    }

    @Test
    fun `every application id of Yorin pairs with its add-on, the fdev development ids included`() {
        CloudStreamContract.isNightlyApp("app.yorin") shouldBe false
        CloudStreamContract.isNightlyApp("app.yorin.fdev") shouldBe false
        CloudStreamContract.isNightlyApp("app.yorin.friends.fdev") shouldBe false
        CloudStreamContract.isNightlyApp("app.yorin.nightly") shouldBe true
        CloudStreamContract.isNightlyApp("app.yorin.nightly.fdev") shouldBe true
    }

    @Test
    fun `a missing add-on is Missing and is not asked`() {
        var asked = false
        val discovery = CompanionDiscovery(Packages(emptyMap())) { asked = true; shake }
        discovery.handshake(false) shouldBe HandshakeResult.Missing
        discovery.installedVersion(false) shouldBe null
        asked shouldBe false
    }

    @Test
    fun `an installed add-on answers the handshake`() {
        val queried = mutableListOf<String>()
        val discovery = CompanionDiscovery(Packages(mapOf("app.yorin.cloudstream" to "1.0.1"))) { uri -> queried += uri; shake }
        discovery.installedVersion(false) shouldBe "1.0.1"
        discovery.handshake(false) shouldBe HandshakeResult.Connected(shake)
        queried shouldBe listOf("content://app.yorin.cloudstream.bridge/handshake")
        // The Nightly package is a different app
        discovery.handshake(true) shouldBe HandshakeResult.Missing
    }

    @Test
    fun `a build signed with another key is denied, not failed`() {
        val discovery = CompanionDiscovery(Packages(mapOf("app.yorin.cloudstream" to "1.0.1"))) { throw SecurityException("denied") }
        discovery.handshake(false) shouldBe HandshakeResult.Denied
    }

    @Test
    fun `no row or an error is a failure with a reason`() {
        val installed = Packages(mapOf("app.yorin.cloudstream" to "1.0.1"))
        CompanionDiscovery(installed) { null }.handshake(false) shouldBe HandshakeResult.Failed("the add-on gave no handshake")
        CompanionDiscovery(installed) { throw IllegalStateException("boom") }.handshake(false) shouldBe HandshakeResult.Failed("boom")
    }
}
