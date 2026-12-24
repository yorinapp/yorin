package yorin.core.translation

import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import yorin.core.translation.TranslationSmall.Reject
import yorin.core.translation.TranslationSmall.Validation

/** The per-line rule for small local models; mirrors the tests of `yorin-translate/small.rs`. */
class TranslationSmallTest {
    private fun ok(i: String, o: String, t: String): String =
        (TranslationSmall.validate(i, o, "en", t) as Validation.Ok).text

    private fun bad(i: String, o: String, t: String): Reject =
        (TranslationSmall.validate(i, o, "en", t) as Validation.Rejected).reason

    @Test
    fun `a translation passes and is cleaned`() {
        assertEquals("Čekaj!", ok("Wait!", "Čekaj!", "sr-Latn"))
        assertEquals("Šta?", ok("Huh?", "“Šta?”", "sr-Latn"))
        assertEquals("Što?", ok("Huh?", "Translation: \"Što?\"", "hr"))
        assertEquals("Idemo kući.", ok("Let's go home.", "Idemo kući.\n\n(Note: informal)", "hr"))
    }

    @Test
    fun `names sounds and dots may stay`() {
        assertEquals("...", ok("...", "...", "hr"))
        assertEquals("Sakura!", ok("Sakura!", "Sakura!", "hr"))
        assertEquals("Haaaah!!", ok("Haaaah!!", "Haaaah!!", "sr-Latn"))
    }

    @Test
    fun `copies and English answers fail`() {
        assertEquals(Reject.IDENTICAL, bad("Where are you going now?", "Where are you going now?", "hr"))
        assertEquals(Reject.IDENTICAL, bad("Stop!", "Stop!", "hr"))
        assertEquals(Reject.SOURCE_LANGUAGE, bad("Let's go home.", "Let's go to the home now", "hr"))
        assertEquals(Reject.EMPTY, bad("Wait!", "", "hr"))
        assertEquals(Reject.EMPTY, bad("Wait!", "  \n", "hr"))
    }

    @Test
    fun `Cyrillic for a Latin target fails but a Cyrillic target wants it`() {
        assertEquals(Reject.WRONG_SCRIPT, bad("Wait!", "Чекај!", "sr-Latn"))
        assertEquals(Reject.WRONG_SCRIPT, bad("Wait!", "Čekaј!", "hr"))
        assertEquals("Чекај!", ok("Wait!", "Чекај!", "sr"))
        assertEquals("Подожди, Sakura!", ok("Wait for me, Sakura!", "Подожди, Sakura!", "ru"))
        assertEquals(Reject.WRONG_SCRIPT, bad("Wait!", "Wait!", "ru"))
        assertEquals(Reject.WRONG_SCRIPT, bad("Wait!", "待って", "hr"))
    }

    @Test
    fun `too long and lost placeholders fail`() {
        assertEquals(Reject.TOO_LONG, bad("Yes.", "da ".repeat(60), "hr"))
        assertEquals(Reject.PLACEHOLDERS, bad("Hello ⟦1⟧!", "Zdravo!", "hr"))
        assertEquals("Zdravo ⟦1⟧!", ok("Hello ⟦1⟧!", "Zdravo ⟦1⟧!", "hr"))
    }

    @Test
    fun prompts() {
        assertEquals(
            "You translate comic dialogue from English to Serbian (Latin script). Reply with the translation only.",
            TranslationSmall.lineSystem("en", "sr-Latn"),
        )
        assertTrue(
            TranslationSmall.retrySystem("en", "hr").endsWith("Write in the Latin alphabet only, never in Cyrillic."),
        )
        assertTrue(!TranslationSmall.retrySystem("en", "ru").contains("Latin alphabet"))
        assertTrue(TranslationSmall.lineSystem("en", "hr", noThink = true).endsWith(" /no_think"))
        val t = TranslationSmall.turns(2, "en", "hr", "Wait!")
        assertEquals(8, t.size)
        assertEquals(ChatTurn("user", "Wait!"), t[7])
        assertEquals(2, TranslationSmall.turns(1, "en", "hr", "Wait!").size)
        assertEquals(2, TranslationSmall.turns(2, "en", "ru", "Wait!").size)
        assertEquals(37, TranslationSmall.maxTokens("Wait!"))
        assertTrue(
            TranslationSmall.needsModel("Huh?") && !TranslationSmall.needsModel("...") &&
                !TranslationSmall.needsModel("99"),
        )
    }
}
