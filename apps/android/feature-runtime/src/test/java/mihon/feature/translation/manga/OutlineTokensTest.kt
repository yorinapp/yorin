package mihon.feature.translation.manga

import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Test

class OutlineTokensTest {
    @Test
    fun `strokes glued to the first word are dropped at an end that touches the outline`() {
        assertEquals("ITOLD YOU TO STAY AWAY", OutlineTokens.clean("/ITOLD YOU TO STAY AWAY", true, false))
        assertEquals("GO LAST NIGHT?", OutlineTokens.clean("\\GO LAST NIGHT?", true, false))
        assertEquals("WHERE DID YOU", OutlineTokens.clean("WHERE DID YOU |", false, true))
    }

    @Test
    fun `a lone 1 or l or I next to the outline is dropped`() {
        assertEquals("TOLD YOU", OutlineTokens.clean("/ 1 TOLD YOU", true, false))
        assertEquals("TOLD YOU", OutlineTokens.clean("/1TOLD YOU", true, false))
        assertEquals("TOLD YOU", OutlineTokens.clean("l TOLD YOU", true, false))
        assertEquals("TOLD YOU", OutlineTokens.clean("TOLD YOU I", false, true))
    }

    @Test
    fun `text that does not touch the outline is left alone`() {
        assertEquals("/ITOLD YOU", OutlineTokens.clean("/ITOLD YOU", false, false))
        assertEquals("I WAS JUST", OutlineTokens.clean("I WAS JUST", false, false))
    }

    @Test
    fun `a single word is never emptied by the lone letter rule`() {
        assertEquals("I", OutlineTokens.clean("I", true, true))
    }
}
