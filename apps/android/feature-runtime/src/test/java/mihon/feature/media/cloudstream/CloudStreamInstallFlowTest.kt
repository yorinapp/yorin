package mihon.feature.media.cloudstream

import eu.kanade.tachiyomi.extension.model.InstallStep
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.runTest
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Test

@OptIn(ExperimentalCoroutinesApi::class)
class CloudStreamInstallFlowTest {

    @Test
    fun `installer steps map to what the add-on shows`() {
        assertEquals(CompanionInstall.DOWNLOADING, companionStage(InstallStep.Pending))
        assertEquals(CompanionInstall.DOWNLOADING, companionStage(InstallStep.Downloading))
        assertEquals(CompanionInstall.INSTALLING, companionStage(InstallStep.Installing))
        assertNull(companionStage(InstallStep.Error))
        assertNull(companionStage(InstallStep.Installed))
        assertNull(companionStage(InstallStep.Idle))
    }

    @Test
    fun `a failed install ends the run instead of waiting forever`() = runTest {
        val flow = MutableStateFlow<InstallStep>(InstallStep.Pending)
        val stages = mutableListOf<CompanionInstall>()
        launch { flow.value = InstallStep.Error }
        assertEquals(InstallStep.Error, flow.awaitCompanionInstall(1_000) { stages += it })
    }

    @Test
    fun `a cancelled install ends the run`() = runTest {
        val flow = MutableStateFlow<InstallStep>(InstallStep.Installing)
        launch { flow.value = InstallStep.Idle }
        assertEquals(InstallStep.Idle, flow.awaitCompanionInstall(1_000) {})
    }

    @Test
    fun `a stalled download times out as an error`() = runTest {
        val flow = MutableStateFlow<InstallStep>(InstallStep.Downloading)
        val stages = mutableListOf<CompanionInstall>()
        assertEquals(InstallStep.Error, flow.awaitCompanionInstall(1_000) { stages += it })
        assertEquals(listOf(CompanionInstall.DOWNLOADING), stages)
    }

    @Test
    fun `confirming in the system installer has no time limit`() = runTest {
        val flow = MutableStateFlow<InstallStep>(InstallStep.Downloading)
        val stages = mutableListOf<CompanionInstall>()
        launch {
            flow.value = InstallStep.Installing
            kotlinx.coroutines.delay(10 * 60 * 1000L)
            flow.value = InstallStep.Installed
        }
        assertEquals(InstallStep.Installed, flow.awaitCompanionInstall(1_000) { stages += it })
        assertEquals(CompanionInstall.INSTALLING, stages.last())
    }

    @Test
    fun `the size reads in megabytes`() {
        assertEquals("19.8 MB", addonSizeLabel(19_792_575))
        assertEquals("512 KB", addonSizeLabel(512_000))
        assertNull(addonSizeLabel(null))
        assertNull(addonSizeLabel(0))
    }
}
