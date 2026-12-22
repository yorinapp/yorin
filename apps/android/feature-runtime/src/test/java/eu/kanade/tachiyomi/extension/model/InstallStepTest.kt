package eu.kanade.tachiyomi.extension.model

import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.emptyFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.runTest
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Test

class InstallStepTest {

    @Test
    fun `waiting stops at the first final step of a flow that never completes`() = runTest {
        val flow = MutableStateFlow<InstallStep>(InstallStep.Pending)
        launch {
            flow.value = InstallStep.Downloading
            flow.value = InstallStep.Installed
        }
        assertEquals(InstallStep.Installed, flow.awaitFinished())
    }

    @Test
    fun `an error is a final step`() = runTest {
        assertEquals(InstallStep.Error, MutableStateFlow<InstallStep>(InstallStep.Error).awaitFinished())
    }

    @Test
    fun `nothing to update is idle`() = runTest {
        assertEquals(InstallStep.Idle, emptyFlow<InstallStep>().awaitFinished())
    }
}
