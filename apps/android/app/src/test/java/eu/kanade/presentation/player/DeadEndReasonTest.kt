package eu.kanade.presentation.player

import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Test
import tachiyomi.i18n.MR

class DeadEndReasonTest {
    @Test
    fun `parsing errors read as an unsupported format`() {
        assertEquals(
            MR.strings.player_error_format,
            DeadEndReason.describe("ERROR_CODE_PARSING_CONTAINER_UNSUPPORTED"),
        )
    }

    @Test
    fun `http statuses read as a refusal`() {
        assertEquals(MR.strings.player_error_refused, DeadEndReason.describe("HTTP 403"))
    }

    @Test
    fun `an HTML answer has its own sentence`() {
        assertEquals(MR.strings.player_error_not_video, DeadEndReason.describe("NOT_A_VIDEO"))
    }

    @Test
    fun `an unknown failure has none`() {
        assertNull(DeadEndReason.describe("Timed out"))
    }
}
