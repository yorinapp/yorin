package eu.kanade.presentation.player

import androidx.compose.ui.text.font.FontStyle
import io.kotest.matchers.shouldBe
import org.junit.jupiter.api.Test

class StyledSubtitleTest {
    @Test
    fun `text between tags stays one run so joining scripts shape`() {
        val text = styled("<i>رجل عجوز</i> من الحالة!")
        text.text shouldBe "رجل عجوز من الحالة!"
        text.spanStyles.size shouldBe 1
        val span = text.spanStyles.single()
        span.start shouldBe 0
        span.end shouldBe "رجل عجوز".length
        span.item.fontStyle shouldBe FontStyle.Italic
    }

    @Test
    fun `plain text has no spans`() {
        styled("مرحبا بالعالم").spanStyles.size shouldBe 0
    }
}
