package yorin.core.translation

import kotlinx.coroutines.runBlocking
import okhttp3.OkHttpClient
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test

/** A local chat model as the on-device engine, with a fake model; mirrors `yorin-translator/tests/chat_device.rs`. */
class TranslationChatDeviceTest {
    private class Fake(vararg replies: String) : LocalLlm {
        private val queue = replies.toMutableList()
        val seen = ArrayList<List<ChatTurn>>()

        override suspend fun complete(model: DeviceModel, turns: List<ChatTurn>, maxTokens: Int): String {
            seen += turns
            return if (queue.size > 1) queue.removeAt(0) else queue[0]
        }
    }

    private fun run(fake: LocalLlm, texts: List<String>, model: String = "gemma-3-1b") = runBlocking {
        TranslationEngine(OkHttpClient(), local = fake).translate(
            texts,
            TranslationConfig("device", "en", "sr-Latn", deviceModel = model),
            TranslationContentKind.MANGA,
        )
    }

    @Test
    fun `every line is its own plain request`() {
        val fake = Fake("Dobro jutro.", "Kako si?")
        val r = run(fake, listOf("Good morning.", "How are you?"))
        assertNull(r.failure)
        assertEquals(listOf<String?>("Dobro jutro.", "Kako si?"), r.texts)
        assertEquals(2, fake.seen.size)
        assertEquals(
            listOf(
                ChatTurn(
                    "system",
                    "You translate comic dialogue from English to Serbian (Latin script). " +
                        "Reply with the translation only.",
                ),
                ChatTurn("user", "Good morning."),
            ),
            fake.seen[0],
        )
        assertEquals("How are you?", fake.seen[1][1].text)
    }

    @Test
    fun `lines without letters are not sent`() {
        val fake = Fake("Čekaj!")
        val r = run(fake, listOf("...", "Wait!", "?!"))
        assertEquals(listOf<String?>("...", "Čekaj!", "?!"), r.texts)
        assertEquals(1, fake.seen.size)
    }

    @Test
    fun `a failed line is asked again with examples`() {
        val fake = Fake("Where are you going now?", "Kuda sada ideš?")
        val r = run(fake, listOf("Where are you going now?"))
        assertEquals(listOf<String?>("Kuda sada ideš?"), r.texts)
        assertEquals(2, fake.seen.size)
        assertEquals(2, fake.seen[0].size)
        assertEquals(8, fake.seen[1].size)
        assertTrue(fake.seen[1][0].text.endsWith("Write in the Latin alphabet only, never in Cyrillic."))
        assertEquals(ChatTurn("user", "Where are you going?"), fake.seen[1][1])
    }

    @Test
    fun `a line that fails twice stays as it was and the batch goes on`() {
        val fake = Fake("Sure! Here you go.", "", "Čekaj!")
        val r = run(fake, listOf("How could you?!", "Wait!"))
        assertNull(r.failure)
        assertEquals(listOf<String?>("How could you?!", "Čekaj!"), r.texts)
    }

    @Test
    fun `a Cyrillic answer is the last resort in Latin`() {
        val fake = Fake("Чекај!")
        val r = run(fake, listOf("Wait!"))
        assertEquals(listOf<String?>("Čekaj!"), r.texts)
        assertEquals(2, fake.seen.size)
    }

    @Test
    fun `a chat error fails the batch`() {
        val broken = object : LocalLlm {
            override suspend fun complete(model: DeviceModel, turns: List<ChatTurn>, maxTokens: Int): String =
                throw IllegalStateException("The model failed")
        }
        val r = run(broken, listOf("Hello there"))
        assertEquals(listOf<String?>(null), r.texts)
        assertEquals(TranslationFailure.Kind.DEVICE, r.failure!!.kind)
    }

    @Test
    fun `no model or a removed model uses the system engine`() {
        val fake = Fake("")
        assertEquals(TranslationFailure.Kind.DEVICE, run(fake, listOf("Hello"), model = "").failure!!.kind)
        assertEquals(TranslationFailure.Kind.DEVICE, run(fake, listOf("Hello"), model = "gemma-3-270m").failure!!.kind)
        assertTrue(fake.seen.isEmpty())
    }
}
