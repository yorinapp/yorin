/// A rectangle, origin top left (page pixels or normalised, as the caller uses it).
public struct TranslationBox: Equatable, Sendable {
    public var x, y, w, h: Double

    public init(x: Double, y: Double, w: Double, h: Double) {
        self.x = x
        self.y = y
        self.w = w
        self.h = h
    }

    public var maxX: Double {
        x + w
    }

    public var maxY: Double {
        y + h
    }

    public var midX: Double {
        x + w / 2
    }

    public var midY: Double {
        y + h / 2
    }

    public var area: Double {
        max(0, w) * max(0, h)
    }

    public func overlap(_ o: TranslationBox) -> Double {
        max(0, min(maxX, o.maxX) - max(x, o.x)) * max(0, min(maxY, o.maxY) - max(y, o.y))
    }

    public func contains(x px: Double, y py: Double) -> Bool {
        px >= x && px <= maxX && py >= y && py <= maxY
    }
}

/// The size and lines `fitBlock` chose.
public struct TranslationBlockFit: Equatable, Sendable {
    public var size: Double
    public var lines: [String]
    /// Even the smallest size did not fit: the caller clips to the room.
    public var overflow: Bool
}

/// Lettering rules that come after `balloons`: one block per caption (OCR lines of one caption joined again) and the
/// fit of a block into its room (README, "Manga and comics").
public extension TranslationManga {
    /// Lines of one caption: heights within 30%, at most this many line heights apart.
    static let blockHeightTolerance = 0.3
    static let blockGap = 1.2
    /// Centres or left edges this close (share of the wider line) are aligned.
    static let blockAlign = 0.2
    /// Free text's room: its box grown by this share of its width and height.
    static let freeTextGrowth = 0.15
    /// Caption room: the box inset by this many line heights (at least 2 px).
    static let captionInset = 0.25
    /// The smallest size, as a share of the original line height.
    static let minSizeShare = 0.45

    /// Whether line `b` (below) carries on the paragraph of line `a` (above), in page pixels: similar height (lines
    /// with no letters or digits, such as "…", skip that test), a vertical gap under 1.2 line heights, and centres,
    /// left edges or spans that line up. Two lines whose left and right edges both jump the same way (centred text
    /// moving into another lobe of a joined balloon, item 13b) never do.
    static func continuesBlock(_ a: TranslationBox, _ aText: String, _ b: TranslationBox, _ bText: String) -> Bool {
        let ha = a.h, hb = b.h
        guard ha > 0, hb > 0, a.w > 0, b.w > 0 else { return false }
        if hasLetters(aText), hasLetters(bText), abs(ha - hb) > blockHeightTolerance * max(ha, hb) {
            return false
        }
        let gap = b.y - a.maxY
        guard gap <= blockGap * max(ha, hb), gap >= -0.5 * min(ha, hb) else { return false }
        let wide = max(a.w, b.w)
        let left = b.x - a.x, right = b.maxX - a.maxX
        if (left > 0.15 * wide && right > 0.15 * wide) || (left < -0.15 * wide && right < -0.15 * wide) {
            return false
        }
        let centred = abs(b.midX - a.midX) <= blockAlign * wide
        let leftAligned = abs(left) <= blockAlign * wide
        let spans = min(a.maxX, b.maxX) - max(a.x, b.x) >= 0.5 * min(a.w, b.w)
        return centred || leftAligned || spans
    }

    /// Two lines are in the same enclosing region (closed balloon or caption box): both have none, their regions
    /// overlap by more than half of the smaller, or the one without a region has its centre in the other's.
    static func sameRegion(
        _ a: TranslationBox, _ ra: TranslationBox?, _ b: TranslationBox, _ rb: TranslationBox?
    ) -> Bool {
        switch (ra, rb) {
        case (nil, nil): true
        case let (p?, q?): p.overlap(q) > 0.5 * min(p.area, q.area)
        case let (p?, nil): p.contains(x: b.midX, y: b.midY)
        case let (nil, q?): q.contains(x: a.midX, y: a.midY)
        }
    }

    /// Joins blocks that are one caption split by the OCR (item 18): the lowest line of the upper block and the
    /// highest line of the lower one pass `continuesBlock` and `sameRegion`. `regions` are per page line index,
    /// normalised like the lines. Vertical (CJK column) blocks are left alone. Unchanged input keeps its ids.
    static func mergeBlocks(
        _ balloons: [TranslationBalloon], page: TranslationPage, regions: [Int: TranslationBox],
        mode: TranslationReadingMode
    ) -> [TranslationBalloon] {
        let pw = page.width, ph = page.height
        func px(_ i: Int) -> TranslationBox {
            let l = page.lines[i]
            return TranslationBox(x: l.x * pw, y: l.y * ph, w: l.w * pw, h: l.h * ph)
        }
        func region(_ i: Int) -> TranslationBox? {
            regions[i].map { TranslationBox(x: $0.x * pw, y: $0.y * ph, w: $0.w * pw, h: $0.h * ph) }
        }
        var blocks = balloons
        var merged = false
        var changed = true
        while changed {
            changed = false
            search: for i in blocks.indices {
                for j in blocks.indices where i != j && !blocks[i].vertical && !blocks[j].vertical {
                    let upper = blocks[i], lower = blocks[j]
                    guard upper.y < lower.y || (upper.y == lower.y && i < j) else { continue }
                    let valid = { (k: Int) in page.lines.indices.contains(k) }
                    guard let a = upper.lines.filter(valid).max(by: { px($0).maxY < px($1).maxY }),
                          let b = lower.lines.filter(valid).min(by: { px($0).y < px($1).y }),
                          continuesBlock(px(a), page.lines[a].text, px(b), page.lines[b].text),
                          sameRegion(px(a), region(a), px(b), region(b)) else { continue }
                    let all = (upper.lines + lower.lines).filter(valid).map { (i: $0, l: page.lines[$0]) }
                    blocks[i] = block(all, pw: pw, ph: ph)
                    blocks.remove(at: j)
                    merged = true
                    changed = true
                    break search
                }
            }
        }
        return merged ? inReadingOrder(blocks, mode: mode) : balloons
    }

    /// Where a block on a box, tone or art is lettered (item 19): the caption box inset by a quarter line height,
    /// never smaller than the text itself inside it; with no box, the text's own box grown by 15%.
    static func letteringRoom(text: TranslationBox, caption: TranslationBox?, lineHeight: Double) -> TranslationBox {
        guard let c = caption else {
            let gw = text.w * freeTextGrowth, gh = text.h * freeTextGrowth
            return TranslationBox(x: text.x - gw / 2, y: text.y - gh / 2, w: text.w + gw, h: text.h + gh)
        }
        let d = max(2, captionInset * lineHeight)
        let inset = TranslationBox(x: c.x + d, y: c.y + d, w: max(0, c.w - 2 * d), h: max(0, c.h - 2 * d))
        let x0 = max(c.x, min(inset.x, text.x)), y0 = max(c.y, min(inset.y, text.y))
        let x1 = min(c.maxX, max(inset.maxX, text.maxX)), y1 = min(c.maxY, max(inset.maxY, text.maxY))
        return TranslationBox(x: x0, y: y0, w: max(0, x1 - x0), h: max(0, y1 - y0))
    }

    /// One size for the whole block (item 19, 21): start at the original line height (or the reader's fixed size),
    /// wrap by the real width (`measure(line, size)`), and shrink 3% at a time, re-wrapping, until the lines fit
    /// `width` × `height` at `spacing` × size each. Never below 0.45 × the original line height: then `overflow`.
    static func fitBlock(
        _ text: String, width: Double, height: Double, lineHeight original: Double, fixedSize: Double? = nil,
        spacing: Double = 1.12, measure: (String, Double) -> Double
    ) -> TranslationBlockFit {
        let target = max(1, fixedSize ?? original)
        let smallest = min(target, max(1, minSizeShare * original))
        var size = target
        while true {
            if let lines = wrapMeasured(text, width: width, size: size, measure: measure),
               Double(lines.count) * size * spacing <= height + 1e-9 {
                return TranslationBlockFit(size: size, lines: lines, overflow: false)
            }
            if size <= smallest {
                break
            }
            size = max(smallest, size - max(0.5, size * 0.03))
        }
        let lines = wrapMeasured(text, width: width, size: smallest, measure: measure, cut: true) ?? [text]
        return TranslationBlockFit(size: smallest, lines: lines, overflow: true)
    }

    /// Greedy wrap by measured width; `nil` when a word is wider than the line (unless `cut`, then it stands alone).
    /// Text without spaces in CJK breaks between any two characters.
    static func wrapMeasured(
        _ text: String, width: Double, size: Double, measure: (String, Double) -> Double, cut: Bool = false
    ) -> [String]? {
        var out: [String] = []
        for raw in TranslationText.lines(text) {
            let para = TranslationText.trim(raw)
            if para.isEmpty {
                continue
            }
            let cjk = !para.contains(" ") && para.unicodeScalars.contains(where: isCJK)
            let words = cjk ? para.map(String.init) : para.split(separator: " ").map(String.init)
            let joiner = cjk ? "" : " "
            var current = ""
            for word in words {
                let candidate = current.isEmpty ? word : current + joiner + word
                if measure(candidate, size) <= width + 1e-9 {
                    current = candidate
                    continue
                }
                if !current.isEmpty {
                    out.append(current)
                }
                if measure(word, size) > width + 1e-9, !cut {
                    return nil
                }
                current = word
            }
            if !current.isEmpty {
                out.append(current)
            }
        }
        return out
    }

    private static func hasLetters(_ s: String) -> Bool {
        s.unicodeScalars.contains { $0.properties.isAlphabetic || $0.properties.numericType != nil }
    }
}
