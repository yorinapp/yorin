import Testing
@testable import TranslationCore

/// One block per caption (lettering item 18) and the fit of a block into its room (items 19 and 21).
struct MangaBlocksTests {
    private static let pw = 800.0, ph = 1200.0

    /// A line in page pixels, stored normalised like the OCR's.
    private static func line(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ text: String) -> TranslationOCRLine {
        TranslationOCRLine(x: x / pw, y: y / ph, w: w / pw, h: h / ph, text: text, confidence: 1)
    }

    private static func box(_ x: Double, _ y: Double, _ w: Double, _ h: Double) -> TranslationBox {
        TranslationBox(x: x / pw, y: y / ph, w: w / pw, h: h / ph)
    }

    /// A centred caption in a tone box: four lines and a short "…" the OCR read on its own.
    private static let caption = [
        line(575, 150, 50, 30, "My"),
        line(530, 184, 140, 30, "room from"),
        line(540, 218, 120, 30, "a couple"),
        line(535, 252, 130, 30, "years ago"),
        line(588, 296, 24, 10, "…"),
    ]

    private static func blocks(_ page: TranslationPage, _ groups: [[Int]]) -> [TranslationBalloon] {
        let parts = groups.map { g in
            TranslationManga.block(g.map { (i: $0, l: page.lines[$0]) }, pw: pw, ph: ph)
        }
        return TranslationManga.inReadingOrder(parts, mode: .manga)
    }

    @Test func coreLeavesTheShortLastLineOnItsOwn() {
        let page = TranslationPage(width: Self.pw, height: Self.ph, lines: Self.caption)
        #expect(TranslationManga.balloons(page, mode: .manga).count == 2)
    }

    @Test func splitCaptionInOneBoxBecomesOneBlock() {
        let page = TranslationPage(width: Self.pw, height: Self.ph, lines: Self.caption)
        let tone = Self.box(480, 120, 250, 330)
        let regions = Dictionary(uniqueKeysWithValues: (0 ..< 5).map { ($0, tone) })
        let out = TranslationManga.mergeBlocks(
            Self.blocks(page, [[0, 1], [2, 3], [4]]), page: page, regions: regions, mode: .manga
        )
        #expect(out.count == 1)
        #expect(out.first?.lines == [0, 1, 2, 3, 4])
        #expect(out.first?.text == "My room from a couple years ago …")
        #expect(out.first?.id == 1)
    }

    @Test func freeTextLinesWithoutRegionsMerge() {
        let page = TranslationPage(width: Self.pw, height: Self.ph, lines: [
            Self.line(140, 270, 150, 32, "I'm back in"),
            Self.line(150, 310, 130, 32, "this town."),
        ])
        let out = TranslationManga.mergeBlocks(Self.blocks(page, [[0], [1]]), page: page, regions: [:], mode: .manga)
        #expect(out.map(\.lines) == [[0, 1]])
    }

    @Test func linesInDifferentBoxesStayApart() {
        let page = TranslationPage(width: Self.pw, height: Self.ph, lines: Self.caption)
        var regions: [Int: TranslationBox] = [:]
        for i in 0 ..< 2 {
            regions[i] = Self.box(480, 120, 250, 100)
        }
        for i in 2 ..< 5 {
            regions[i] = Self.box(480, 214, 250, 120)
        }
        let out = TranslationManga.mergeBlocks(
            Self.blocks(page, [[0, 1], [2, 3, 4]]), page: page, regions: regions, mode: .manga
        )
        #expect(out.count == 2)
    }

    @Test func mergeRuleNumbers() {
        let a = TranslationBox(x: 100, y: 100, w: 200, h: 30)
        func below(gap: Double, h: Double = 30, x: Double = 100, w: Double = 200, text: String = "two") -> Bool {
            TranslationManga.continuesBlock(a, "one", TranslationBox(x: x, y: 130 + gap, w: w, h: h), text)
        }
        // Gap under 1.2 line heights (36 px here).
        #expect(below(gap: 35))
        #expect(!below(gap: 37))
        // Height within 30% of the taller line; punctuation-only lines skip it.
        #expect(below(gap: 4, h: 40))
        #expect(!below(gap: 4, h: 44))
        #expect(below(gap: 4, h: 10, x: 190, w: 20, text: "…"))
        // Centred lines of any width, left-aligned narration.
        #expect(below(gap: 4, x: 170, w: 60))
        #expect(below(gap: 4, x: 100, w: 90))
        // Both edges jumping right (the next lobe of a joined balloon) or a line far to the side.
        #expect(!below(gap: 4, x: 160, w: 200))
        #expect(!below(gap: 4, x: 400, w: 100))
    }

    @Test func verticalBlocksAreLeftAlone() {
        let page = TranslationPage(width: Self.pw, height: Self.ph, lines: [
            Self.line(500, 100, 30, 200, "縦書き"),
            Self.line(500, 320, 30, 200, "の文"),
        ])
        let input = Self.blocks(page, [[0], [1]])
        #expect(TranslationManga.mergeBlocks(input, page: page, regions: [:], mode: .manga) == input)
    }

    // MARK: Fit

    /// Every character half the size wide.
    private static func mono(_ s: String, _ size: Double) -> Double {
        Double(s.count) * size * 0.5
    }

    @Test func roomIsTheCaptionInsetOrTheTextGrownByFifteenPercent() {
        let text = TranslationBox(x: 100, y: 100, w: 200, h: 60)
        let free = TranslationManga.letteringRoom(text: text, caption: nil, lineHeight: 30)
        #expect(free == TranslationBox(x: 85, y: 95.5, w: 230, h: 69))
        let caption = TranslationBox(x: 80, y: 60, w: 260, h: 160)
        let boxed = TranslationManga.letteringRoom(text: text, caption: caption, lineHeight: 30)
        #expect(boxed == TranslationBox(x: 87.5, y: 67.5, w: 245, h: 145))
    }

    @Test func fitKeepsTheOriginalSizeWhenThereIsRoom() {
        let fit = TranslationManga.fitBlock(
            "Vratio sam se u ovaj grad.", width: 400, height: 200, lineHeight: 30, measure: Self.mono
        )
        #expect(fit.size == 30)
        #expect(!fit.overflow)
        #expect(fit.lines == ["Vratio sam se u ovaj grad."])
    }

    @Test func fitShrinksAndRewrapsInsideTheRoom() {
        let text = "Moja soba pre nekoliko godina …"
        let fit = TranslationManga.fitBlock(text, width: 150, height: 120, lineHeight: 30, measure: Self.mono)
        #expect(fit.size < 30)
        #expect(fit.size >= 30 * 0.45)
        #expect(!fit.overflow)
        #expect(Double(fit.lines.count) * fit.size * 1.12 <= 120)
        #expect(fit.lines.allSatisfy { Self.mono($0, fit.size) <= 150 })
        #expect(fit.lines.joined(separator: " ") == text)
    }

    @Test func fitStopsAtNearlyHalfTheOriginalSize() {
        let fit = TranslationManga.fitBlock(
            "Nije prošlo toliko dugo, ne dovoljno da zaboravim dane provedene ovde.",
            width: 60, height: 40, lineHeight: 30, measure: Self.mono
        )
        #expect(fit.size == 13.5)
        #expect(fit.overflow)
    }

    @Test func fixedSizeIsTheStart() {
        let fit = TranslationManga.fitBlock(
            "Kratko",
            width: 400,
            height: 200,
            lineHeight: 30,
            fixedSize: 18,
            measure: Self.mono
        )
        #expect(fit.size == 18)
    }
}
