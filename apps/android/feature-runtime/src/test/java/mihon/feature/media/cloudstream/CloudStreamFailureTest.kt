package mihon.feature.media.cloudstream

import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Test
import tachiyomi.i18n.MR
import java.io.IOException

class CloudStreamFailureTest {

    @Test
    fun `each failure has its own message and the right button`() {
        assertEquals(MR.strings.cs_install_failed, failureText(CompanionFailure.NETWORK).message)
        assertEquals(MR.strings.cs_install_failed_signature, failureText(CompanionFailure.SIGNATURE).message)
        assertEquals(FailureAction.NONE, failureText(CompanionFailure.SIGNATURE).action)
        assertEquals(MR.strings.cs_install_failed_unreadable, failureText(CompanionFailure.UNREADABLE).message)
        assertEquals(MR.strings.cs_install_failed_cancelled, failureText(CompanionFailure.CANCELLED).message)
        failureText(CompanionFailure.INSTALL_BLOCKED).let {
            assertEquals(MR.strings.cs_install_failed_blocked, it.message)
            assertEquals(FailureAction.OPEN_INSTALL_SETTINGS, it.action)
        }
        failureText(CompanionFailure.OLD_ADDON_CONFLICT).let {
            assertEquals(MR.strings.cs_install_failed_conflict, it.message)
            assertEquals(FailureAction.OPEN_ADDON_REMOVAL, it.action)
        }
    }

    @Test
    fun `exceptions map to network, signature or other`() {
        assertEquals(CompanionFailure.NETWORK, failureOf(IOException("timeout")))
        assertEquals(CompanionFailure.SIGNATURE, failureOf(CompanionFailureException(CompanionFailure.SIGNATURE, "x")))
        assertEquals(CompanionFailure.OTHER, failureOf(IllegalStateException()))
    }

    @Test
    fun `installer statuses map to blocked and conflict`() {
        assertEquals(CompanionFailure.INSTALL_BLOCKED, failureOfInstallerStatus(2, null))
        assertEquals(CompanionFailure.OLD_ADDON_CONFLICT, failureOfInstallerStatus(5, null))
        assertEquals(
            CompanionFailure.OLD_ADDON_CONFLICT,
            failureOfInstallerStatus(1, "INSTALL_FAILED_UPDATE_INCOMPATIBLE: Package signatures do not match"),
        )
        assertNull(failureOfInstallerStatus(1, "INSTALL_FAILED_INSUFFICIENT_STORAGE"))
    }

    @Test
    fun `a closed installer is cancelled unless installs are blocked`() {
        assertEquals(CompanionFailure.CANCELLED, resolveFailure(null, closedByUser = true, canInstall = true))
        assertEquals(CompanionFailure.INSTALL_BLOCKED, resolveFailure(null, closedByUser = true, canInstall = false))
        assertEquals(CompanionFailure.OTHER, resolveFailure(null, closedByUser = false, canInstall = false))
        assertEquals(
            CompanionFailure.SIGNATURE,
            resolveFailure(CompanionFailure.SIGNATURE, closedByUser = false, canInstall = false),
        )
    }

    @Test
    fun `an add-on signed with another key conflicts before any download`() {
        val own = setOf("own")
        assertEquals(true, isForeignAddon(setOf("old"), own))
        assertEquals(false, isForeignAddon(setOf("old", "own"), own))
        assertEquals(false, isForeignAddon(null, own))
        assertEquals(false, isForeignAddon(emptySet(), own))
    }

    @Test
    fun `a run that ends busy settles as failed, never stays busy`() {
        assertEquals(CompanionFailure.CANCELLED, failureOfStuckInstall(CompanionInstall.DOWNLOADING, cancelled = true))
        assertEquals(CompanionFailure.OTHER, failureOfStuckInstall(CompanionInstall.INSTALLING, cancelled = false))
        assertNull(failureOfStuckInstall(CompanionInstall.FAILED, cancelled = true))
        assertNull(failureOfStuckInstall(CompanionInstall.IDLE, cancelled = false))
    }
}
