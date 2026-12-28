package tachiyomi.data.manga

import io.kotest.matchers.shouldBe
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import org.junit.jupiter.api.Test

class MangaMemoRefreshTest {
    private val none = JsonObject(emptyMap())
    private fun memo(vararg pairs: Pair<String, String>) = JsonObject(
        pairs.associate {
            it.first to
                JsonPrimitive(it.second)
        },
    )

    @Test
    fun `an entry without a memo takes the one the source reports`() {
        MangaMemoRefresh.merge(none, memo("slug" to "a")) shouldBe memo("slug" to "a")
    }

    @Test
    fun `a changed value is replaced`() {
        MangaMemoRefresh.merge(memo("slug" to "a"), memo("slug" to "b")) shouldBe memo("slug" to "b")
    }

    @Test
    fun `a smaller listing memo keeps what the details gave`() {
        MangaMemoRefresh.merge(memo("slug" to "a", "id" to "1"), memo("slug" to "b")) shouldBe
            memo("slug" to "b", "id" to "1")
    }

    @Test
    fun `an empty report changes nothing`() {
        MangaMemoRefresh.merge(memo("slug" to "a"), none) shouldBe memo("slug" to "a")
    }
}
