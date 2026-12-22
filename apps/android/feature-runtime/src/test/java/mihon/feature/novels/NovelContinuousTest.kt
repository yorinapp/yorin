package mihon.feature.novels

import io.kotest.matchers.shouldBe
import org.junit.jupiter.api.Test

class NovelContinuousTest {

    @Test
    fun `the chapter after the active one is appended once, in order`() {
        // Reading chapter 0 of 4 with only chapter 0 held: append 1, then nothing until the reading reaches 1.
        NovelContinuous.nextToAppend(count = 4, active = 0, last = 0) shouldBe 1
        NovelContinuous.nextToAppend(count = 4, active = 0, last = 1) shouldBe null
        NovelContinuous.nextToAppend(count = 4, active = 1, last = 1) shouldBe 2
        NovelContinuous.nextToAppend(count = 4, active = 2, last = 2) shouldBe 3
    }

    @Test
    fun `nothing follows the last chapter`() {
        NovelContinuous.nextToAppend(count = 4, active = 3, last = 3) shouldBe null
        NovelContinuous.nextToAppend(count = 1, active = 0, last = 0) shouldBe null
        NovelContinuous.nextToAppend(count = 0, active = 0, last = 0) shouldBe null
    }

    @Test
    fun `going back to an earlier chapter appends nothing new`() {
        NovelContinuous.nextToAppend(count = 5, active = 1, last = 3) shouldBe null
    }

    @Test
    fun `the chapter above is held only while the first one held is being read`() {
        NovelContinuous.previousToPrepend(active = 3, first = 3) shouldBe 2
        NovelContinuous.previousToPrepend(active = 3, first = 2) shouldBe null
        NovelContinuous.previousToPrepend(active = 0, first = 0) shouldBe null
    }

    @Test
    fun `only moving forward counts the chapter left as read`() {
        NovelContinuous.finishedLeaving(from = 2, to = 3) shouldBe true
        NovelContinuous.finishedLeaving(from = 3, to = 2) shouldBe false
        NovelContinuous.finishedLeaving(from = 2, to = 2) shouldBe false
    }

    @Test
    fun `a chapter is found by id in reading order`() {
        val ids = listOf(10L, 20L, 30L)
        NovelContinuous.indexOf(ids, 30L) shouldBe 2
        NovelContinuous.indexOf(ids, 99L) shouldBe -1
    }
}

class NovelAutoScrollTest {

    @Test
    fun `speed steps stay between the slowest and the fastest`() {
        NovelAutoScroll.step(3, faster = true) shouldBe 4
        NovelAutoScroll.step(3, faster = false) shouldBe 2
        NovelAutoScroll.step(NovelAutoScroll.MAX, faster = true) shouldBe NovelAutoScroll.MAX
        NovelAutoScroll.step(NovelAutoScroll.MIN, faster = false) shouldBe NovelAutoScroll.MIN
    }

    @Test
    fun `a first step starts from the default speed`() {
        NovelAutoScroll.step(0, faster = true) shouldBe NovelAutoScroll.DEFAULT
        NovelAutoScroll.step(0, faster = false) shouldBe NovelAutoScroll.DEFAULT
    }

    @Test
    fun `resuming uses the stored speed, or the default when there is none`() {
        NovelAutoScroll.resume(0) shouldBe NovelAutoScroll.DEFAULT
        NovelAutoScroll.resume(7) shouldBe 7
        NovelAutoScroll.resume(99) shouldBe NovelAutoScroll.MAX
    }
}
