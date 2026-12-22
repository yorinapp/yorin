package mihon.feature.novels.ui

import io.kotest.matchers.shouldBe
import mihon.feature.novels.runtime.NovelRuntimeException
import org.junit.jupiter.api.Test
import java.io.IOException

class NovelSearchOrderTest {

    private data class Row(val name: String, val kind: SearchRowKind, val arrived: Long)

    @Test
    fun `kinds follow the answer`() {
        NovelSearchOrder.kind(true, 0, null) shouldBe SearchRowKind.LOADING
        NovelSearchOrder.kind(false, 3, null) shouldBe SearchRowKind.RESULTS
        NovelSearchOrder.kind(false, 0, null) shouldBe SearchRowKind.EMPTY
        NovelSearchOrder.kind(false, 0, NovelRuntimeException.Challenge("check")) shouldBe SearchRowKind.CHECK
        NovelSearchOrder.kind(false, 0, IOException("down")) shouldBe SearchRowKind.FAILED
    }

    @Test
    fun `results first in arrival order then checks then failures then empty last`() {
        val rows = listOf(
            Row("empty", SearchRowKind.EMPTY, 1),
            Row("check", SearchRowKind.CHECK, 2),
            Row("late", SearchRowKind.RESULTS, 5),
            Row("failed", SearchRowKind.FAILED, 3),
            Row("early", SearchRowKind.RESULTS, 4),
            Row("loading", SearchRowKind.LOADING, 0),
        )
        NovelSearchOrder.order(rows, { it.kind }, { it.arrived }).map { it.name } shouldBe
            listOf("early", "late", "loading", "check", "failed", "empty")
    }
}
