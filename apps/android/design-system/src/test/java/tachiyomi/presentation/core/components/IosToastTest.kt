package tachiyomi.presentation.core.components

import androidx.compose.material3.SnackbarDuration
import io.kotest.matchers.longs.shouldBeGreaterThan
import io.kotest.matchers.shouldBe
import org.junit.jupiter.api.Test

class IosToastTest {

    @Test
    fun `an indefinite toast stays until dismissed`() {
        toastMillis(SnackbarDuration.Indefinite, hasAction = true) shouldBe null
    }

    @Test
    fun `a toast with an action stays longer than a plain one`() {
        for (duration in listOf(SnackbarDuration.Short, SnackbarDuration.Long)) {
            toastMillis(duration, hasAction = true)!! shouldBeGreaterThan toastMillis(duration, hasAction = false)!!
        }
    }

    @Test
    fun `a long toast outlasts a short one`() {
        toastMillis(SnackbarDuration.Long, hasAction = true)!! shouldBeGreaterThan
            toastMillis(SnackbarDuration.Short, hasAction = true)!!
    }
}
