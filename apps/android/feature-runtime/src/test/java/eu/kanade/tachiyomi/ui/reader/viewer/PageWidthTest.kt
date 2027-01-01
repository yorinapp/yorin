package eu.kanade.tachiyomi.ui.reader.viewer

import io.kotest.matchers.shouldBe
import org.junit.jupiter.api.Test

class PageWidthTest {

    @Test
    fun `migrates the old per side padding to a width`() {
        PageWidth.fromWideSidePadding(-1) shouldBe 100
        PageWidth.fromWideSidePadding(0) shouldBe 100
        PageWidth.fromWideSidePadding(5) shouldBe 90
        PageWidth.fromWideSidePadding(15) shouldBe 70
        PageWidth.fromWideSidePadding(20) shouldBe 60
        PageWidth.fromWideSidePadding(25) shouldBe 50
        PageWidth.fromWideSidePadding(35) shouldBe 50
        PageWidth.fromWideSidePadding(12) shouldBe 80
    }

    @Test
    fun `strip padding per side`() {
        PageWidth.sidePaddingPercent(100) shouldBe -1
        PageWidth.sidePaddingPercent(80) shouldBe 10
        PageWidth.sidePaddingPercent(50) shouldBe 25
    }

    @Test
    fun `box width and padding`() {
        PageWidth.boxWidth(1000, 70, isWide = true) shouldBe 700
        PageWidth.boxWidth(1000, 70, isWide = false) shouldBe 1000
        PageWidth.boxWidth(1000, 100, isWide = true) shouldBe 1000
        PageWidth.sidePaddingPx(1000, 70, isWide = true) shouldBe 150
        PageWidth.sidePaddingPx(1000, 70, isWide = false) shouldBe 0
    }

    @Test
    fun `wide on tablets and landscape`() {
        PageWidth.isWide(1000, 600, 400) shouldBe true
        PageWidth.isWide(600, 1000, 400) shouldBe false
        PageWidth.isWide(800, 1280, 600) shouldBe true
    }
}
