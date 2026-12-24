import Foundation

/// The fields of a shared-reader block (`shared/novel-reader`, `sanitize.ts`) the translator needs.
public struct TranslationBookBlock: Equatable, Sendable {
    public var index: Int
    public var tag: String
    public var text: String
    public var html: String

    public init(index: Int, tag: String, text: String, html: String) {
        self.index = index
        self.tag = tag
        self.text = text
        self.html = html
    }
}

/// Novel blocks to segments and the "translate ahead" window (README, "Books").
public enum TranslationBooks {
    public static let defaultAhead = 3

    static func translatable(_ b: TranslationBookBlock) -> Bool {
        b.tag != "img" && b.tag != "hr" && !TranslationText.trim(b.text).isEmpty
    }

    /// One entry per block; `nil` for images, rules and empty blocks (they stay as they are).
    public static func segments(_ blocks: [TranslationBookBlock]) -> [(index: Int, segment: TranslationSegment?)] {
        blocks.map { b in
            guard translatable(b) else { return (b.index, nil) }
            let s = TranslationSegments.protect(b.html, format: .html)
            return (b.index, s.text.isEmpty ? nil : s)
        }
    }

    /// The blocks to translate now: the current one and `k` ahead, minus those already done.
    public static func aheadWindow(_ blocks: [TranslationBookBlock], position: Int, done: Set<Int>, k: Int) -> [Int] {
        blocks.filter { translatable($0) && $0.index >= position }.prefix(1 + k).map(\.index)
            .filter { !done.contains($0) }
    }
}

public struct TranslationOCRLine: Equatable, Sendable {
    /// Normalised 0…1, origin top left.
    public var x, y, w, h: Double
    public var text: String
    public var confidence: Double

    public init(x: Double, y: Double, w: Double, h: Double, text: String, confidence: Double) {
        self.x = x
        self.y = y
        self.w = w
        self.h = h
        self.text = text
        self.confidence = confidence
    }
}

public struct TranslationPage: Equatable, Sendable {
    public var width, height: Double
    public var lines: [TranslationOCRLine]

    public init(width: Double, height: Double, lines: [TranslationOCRLine]) {
        self.width = width
        self.height = height
        self.lines = lines
    }
}

public enum TranslationReadingMode: String, Sendable {
    /// Right to left.
    case manga
    /// Left to right.
    case comic
    /// Top to bottom.
    case webtoon
}

public struct TranslationBalloon: Equatable, Sendable {
    /// 1… in reading order.
    public var id: Int
    public var x, y, w, h: Double
    /// Indices into `TranslationPage.lines`, in reading order inside the balloon.
    public var lines: [Int]
    public var text: String
    public var vertical: Bool
}

public struct TranslationFitInput: Equatable, Sendable {
    public var width, height: Double
    public var text: String
    public var charWidthRatio, lineHeight, padding: Double
    public var minSize, maxSize: Int

    public init(
        width: Double, height: Double, text: String, charWidthRatio: Double, lineHeight: Double, padding: Double,
        minSize: Int, maxSize: Int
    ) {
        self.width = width
        self.height = height
        self.text = text
        self.charWidthRatio = charWidthRatio
        self.lineHeight = lineHeight
        self.padding = padding
        self.minSize = minSize
        self.maxSize = maxSize
    }
}

public struct TranslationFitResult: Equatable, Sendable {
    public var fontSize: Int
    public var lines: [String]
    public var overflow: Bool
    public var rtl: Bool
}

/// Manga and comic pages: OCR lines to balloons in reading order, and lettering fit (README, "Manga and comics").
public enum TranslationManga {
    public static let defaultMinConfidence = 0.5
    public static let defaultGapFactor = 1.0

    public static func isCJK(_ c: Unicode.Scalar) -> Bool {
        switch c.value {
        case 0x3000 ... 0x30FF, 0x3400 ... 0x4DBF, 0x4E00 ... 0x9FFF, 0xFF00 ... 0xFFEF: true
        default: false
        }
    }

    public static func isRTL(_ c: Unicode.Scalar) -> Bool {
        switch c.value {
        case 0x0590 ... 0x08FF, 0xFB1D ... 0xFDFF, 0xFE70 ... 0xFEFE: true
        default: false
        }
    }

    public static func balloons(
        _ page: TranslationPage, mode: TranslationReadingMode, minConfidence: Double = defaultMinConfidence,
        gapFactor: Double = defaultGapFactor
    ) -> [TranslationBalloon] {
        let pw = page.width
        let ph = page.height
        let lines = page.lines.enumerated()
            .filter { $0.element.confidence >= minConfidence && !TranslationText.trim($0.element.text).isEmpty }
            .map { (i: $0.offset, l: $0.element) }
        let n = lines.count
        // swiftlint:disable:next large_tuple
        func px(_ l: TranslationOCRLine) -> (Double, Double, Double, Double) {
            (l.x * pw, l.y * ph, (l.x + l.w) * pw, (l.y + l.h) * ph)
        }
        func thick(_ l: TranslationOCRLine) -> Double {
            min(l.w * pw, l.h * ph)
        }
        var par = Array(0 ..< n)
        func find(_ x: Int) -> Int {
            var x = x
            while par[x] != x {
                par[x] = par[par[x]]
                x = par[x]
            }
            return x
        }
        for a in 0 ..< n {
            for b in (a + 1) ..< max(a + 1, n) {
                let (la, lb) = (lines[a].l, lines[b].l)
                let (pa, pb) = (px(la), px(lb))
                let dx = max(0, max(pa.0, pb.0) - min(pa.2, pb.2))
                let dy = max(0, max(pa.1, pb.1) - min(pa.3, pb.3))
                let t = gapFactor * min(thick(la), thick(lb))
                if dx <= t, dy <= t {
                    let ra = find(a)
                    let rb = find(b)
                    if ra != rb {
                        par[max(ra, rb)] = min(ra, rb)
                    }
                }
            }
        }
        var roots: [Int] = []
        var groups: [[Int]] = []
        for k in 0 ..< n {
            let r = find(k)
            if let p = roots.firstIndex(of: r) {
                groups[p].append(k)
            } else {
                roots.append(r)
                groups.append([k])
            }
        }
        let out = groups.map { idx in block(idx.map { lines[$0] }, pw: pw, ph: ph) }
        return inReadingOrder(out, mode: mode)
    }

    /// One balloon from its lines (page line index and line): reading order inside, joined text and bounds.
    static func block(_ group: [(i: Int, l: TranslationOCRLine)], pw: Double, ph: Double) -> TranslationBalloon {
        var g = group
        let tall = g.filter { $0.l.h * ph > $0.l.w * pw }.count
        let vertical = tall * 2 > g.count
        g = stableSorted(g) { a, b in
            let ca = a.l.x + a.l.w / 2
            let cb = b.l.x + b.l.w / 2
            if vertical {
                if ca != cb {
                    return ca > cb
                }
                if a.l.y != b.l.y {
                    return a.l.y < b.l.y
                }
            } else {
                if a.l.y != b.l.y {
                    return a.l.y < b.l.y
                }
                if ca != cb {
                    return ca < cb
                }
            }
            return a.i < b.i
        }
        var text = String.UnicodeScalarView()
        for x in g {
            let t = TranslationText.trim(x.l.text).unicodeScalars
            if let prev = text.last, let next = t.first, !(isCJK(prev) && isCJK(next)) {
                text.append(" ")
            }
            text.append(contentsOf: t)
        }
        let x0 = g.map(\.l.x).min()!
        let y0 = g.map(\.l.y).min()!
        let x1 = g.map { $0.l.x + $0.l.w }.max()!
        let y1 = g.map { $0.l.y + $0.l.h }.max()!
        return TranslationBalloon(
            id: 0, x: x0, y: y0, w: x1 - x0, h: y1 - y0, lines: g.map(\.i), text: String(text), vertical: vertical
        )
    }

    /// Balloons sorted top to bottom, rows right to left (manga) or left to right (comic); ids 1… in that order.
    static func inReadingOrder(_ balloons: [TranslationBalloon], mode: TranslationReadingMode) -> [TranslationBalloon] {
        func cx(_ b: TranslationBalloon) -> Double {
            b.x + b.w / 2
        }
        var out = stableSorted(balloons) { a, b in a.y != b.y ? a.y < b.y : cx(a) < cx(b) }
        if mode != .webtoon {
            var rows: [[TranslationBalloon]] = []
            for b in out {
                if let first = rows.last?.first, b.y < first.y + first.h / 2 {
                    rows[rows.count - 1].append(b)
                } else {
                    rows.append([b])
                }
            }
            out = rows.flatMap { row in
                stableSorted(row) { a, b in mode == .manga ? cx(a) > cx(b) : cx(a) < cx(b) }
            }
        }
        for k in out.indices {
            out[k].id = k + 1
        }
        return out
    }

    /// Sorting that keeps equal elements in their order (Swift's `sorted` is not guaranteed stable).
    static func stableSorted<T>(_ a: [T], by less: (T, T) -> Bool) -> [T] {
        a.enumerated().sorted { x, y in
            if less(x.element, y.element) {
                return true
            }
            if less(y.element, x.element) {
                return false
            }
            return x.offset < y.offset
        }.map(\.element)
    }

    /// Greedy word wrap at `maxChars` code points; words longer than that are cut.
    public static func wrap(_ text: String, maxChars: Int) -> [String] {
        var lines: [String] = []
        for rawPara in TranslationText.lines(text) {
            let para = TranslationText.trim(rawPara)
            if para.isEmpty {
                continue
            }
            let scalars = Array(para.unicodeScalars)
            let words: [[Unicode.Scalar]] = scalars.contains(" ")
                ? scalars.split(separator: " ", omittingEmptySubsequences: true).map(Array.init)
                : [scalars]
            var cur: [Unicode.Scalar] = []
            for word in words {
                var w = word
                if w.count > maxChars {
                    if !cur.isEmpty {
                        lines.append(TranslationText.string(cur))
                    }
                    while w.count > maxChars {
                        lines.append(TranslationText.string(w[..<maxChars]))
                        w = Array(w[maxChars...])
                    }
                    cur = w
                    continue
                }
                if cur.isEmpty {
                    cur = w
                } else if cur.count + 1 + w.count <= maxChars {
                    cur.append(" ")
                    cur.append(contentsOf: w)
                } else {
                    lines.append(TranslationText.string(cur))
                    cur = w
                }
            }
            if !cur.isEmpty {
                lines.append(TranslationText.string(cur))
            }
        }
        return lines
    }

    public static func fitText(_ c: TranslationFitInput) -> TranslationFitResult {
        let iw = c.width * (1 - 2 * c.padding)
        let ih = c.height * (1 - 2 * c.padding)
        let rtl = c.text.unicodeScalars.contains(where: isRTL)
        func maxChars(_ size: Int) -> Double {
            (iw / (Double(size) * c.charWidthRatio) + 1e-9).rounded(.down)
        }
        var size = c.maxSize
        while size >= c.minSize {
            let m = maxChars(size)
            if m >= 1 {
                let lines = wrap(c.text, maxChars: Int(m))
                if Double(lines.count) * Double(size) * c.lineHeight <= ih + 1e-9 {
                    return TranslationFitResult(fontSize: size, lines: lines, overflow: false, rtl: rtl)
                }
            }
            size -= 1
        }
        let m = Int(max(1, maxChars(c.minSize)))
        return TranslationFitResult(fontSize: c.minSize, lines: wrap(c.text, maxChars: m), overflow: true, rtl: rtl)
    }
}
