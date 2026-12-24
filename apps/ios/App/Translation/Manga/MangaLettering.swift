import CoreGraphics
import CoreText
import Foundation
import TranslationCore
import UIKit

/// How the translation is lettered over a page.
struct MangaLetterStyle: Equatable {
    /// `""` = Comic (a comic-style system font), else a font family name.
    var font = ""
    /// `auto` (as written), `upper` or `normal` (sentence case).
    var textCase = "auto"
    /// 0 fits each balloon; else the largest size in points on a phone-wide page.
    var maxSize = 0
    var bold = true
    /// `page` letters in the original's colours and outline; `plain` in black or white by the balloon's brightness.
    var colors = "page"
}

/// Covers the original text of a balloon and letters the translation over it. The shape of the text (wrapping and the
/// size that fits) is the core's `fitText`; the drawing is CoreText through `NSAttributedString`, which shapes and lays
/// out Arabic and Hebrew right to left.
enum MangaLettering {
    struct Item {
        /// Normalised 0…1, origin top left.
        var rect: CGRect
        var text: String
        /// The original lines' boxes, normalised: text on art is covered line by line, not as one box.
        var lines: [CGRect] = []
        /// The original lettering in capitals: "As written" letters the translation in capitals too.
        var upper = false
        /// The page's usual line thickness (page pixels): much bigger text on art is a sound effect.
        var usualThickness: CGFloat = 0
        /// Leave sound effects as drawn.
        var skipEffects = true
        /// The screentone caption box the text sits in (normalised), when there is one.
        var caption: CGRect?
        /// The other text on the page (normalised): left out when the tone around this text is read.
        var others: [CGRect] = []
    }

    static func render(_ base: UIImage, items: [Item], style: MangaLetterStyle) -> UIImage {
        guard let cg = base.cgImage else { return base }
        let size = CGSize(width: cg.width, height: cg.height)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.image { ctx in
            UIImage(cgImage: cg).draw(in: CGRect(origin: .zero, size: size))
            let shown = items.filter { !TranslationText.trim($0.text).isEmpty }
            // Clear every balloon first, then letter: joined balloons share one inside, and clearing the second
            // would wipe the first one's lettering.
            for item in shown {
                draw(item, in: ctx.cgContext, page: cg, size: size, style: style, pass: .clear)
            }
            for item in shown {
                draw(item, in: ctx.cgContext, page: cg, size: size, style: style, pass: .letter)
            }
        }
    }

    // MARK: Cover

    static func coverRect(_ n: CGRect, size: CGSize) -> CGRect {
        let r = CGRect(
            x: n.minX * size.width,
            y: n.minY * size.height,
            width: n.width * size.width,
            height: n.height * size.height
        )
        let pad = max(4, min(r.width, r.height) * 0.16)
        return r.insetBy(dx: -pad, dy: -pad).intersection(CGRect(origin: .zero, size: size))
    }

    /// The inside of the balloon the text sits in: the connected area of the balloon's own colour around the text,
    /// found by flood fill from the text box (glyphs and the outline block it). Covers text the OCR missed in the same
    /// balloon. `nil` when it leaks out (no closed balloon: text on art), then only the text box is covered.
    static func balloonInterior(
        _ page: CGImage,
        text: CGRect,
        fill: UIColor
    ) -> (rect: CGRect, round: Bool, shape: UIBezierPath)? {
        let pageRect = CGRect(x: 0, y: 0, width: page.width, height: page.height)
        let grow = max(max(text.width, text.height) * 2.5, 160)
        let window = text.insetBy(dx: -grow, dy: -grow).intersection(pageRect).integral
        guard window.width > 8, window.height > 8, let crop = page.cropping(to: window) else { return nil }
        let scale = min(1, 480 / max(window.width, window.height))
        let w = max(8, Int(window.width * scale)), h = max(8, Int(window.height * scale))
        guard let px = rasterise(crop, width: w, height: h, quality: .low) else { return nil }
        var fr: CGFloat = 0, fg: CGFloat = 0, fb: CGFloat = 0, fa: CGFloat = 0
        fill.getRed(&fr, green: &fg, blue: &fb, alpha: &fa)
        let tr = Int(fr * 255), tg = Int(fg * 255), tb = Int(fb * 255)
        let sx = CGFloat(w) / window.width, sy = CGFloat(h) / window.height
        let box = CGRect(
            x: (text.minX - window.minX) * sx, y: (text.minY - window.minY) * sy,
            width: text.width * sx, height: text.height * sy
        )
        guard let flood = floodFill(width: w, height: h, from: box, matches: { i in
            abs(Int(px[i * 4]) - tr) + abs(Int(px[i * 4 + 1]) - tg) + abs(Int(px[i * 4 + 2]) - tb) < 90
        }) else { return nil }
        let rect = CGRect(
            x: window.minX + CGFloat(flood.minX) / sx, y: window.minY + CGFloat(flood.minY) / sy,
            width: CGFloat(flood.width) / sx, height: CGFloat(flood.height) / sy
        )
        guard rect.width <= text.width * 3.2 + 40, rect.height <= text.height * 4 + 40,
              rect.width * rect.height <= text.width * text.height * 14,
              flood.covers(box, width: w, height: h) else { return nil }
        let shape = outline(flood, window: window, sx: sx, sy: sy, rect: rect)
        return (rect, Double(flood.area) / Double(flood.width * flood.height) < 0.9, shape)
    }

    /// A page crop drawn into an sRGB RGBA buffer of the given size.
    private static func rasterise(
        _ image: CGImage,
        width w: Int,
        height h: Int,
        quality: CGInterpolationQuality
    ) -> [UInt8]? {
        var px = [UInt8](repeating: 0, count: w * h * 4)
        let ok = px.withUnsafeMutableBytes { buffer -> Bool in
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let c = CGContext(
                      data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  ) else { return false }
            c.interpolationQuality = quality
            c.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        return ok ? px : nil
    }

    /// The area a flood fill reached: its bounds, each row's span and its cell count.
    private struct Flood {
        var minX: Int, maxX: Int, minY: Int, maxY: Int
        var rowMin: [Int], rowMax: [Int]
        var area: Int
        var width: Int {
            maxX - minX + 1
        }

        var height: Int {
            maxY - minY + 1
        }

        /// The OCR box is loose and text may touch or cross its outline: the balloon counts when at least 80% of
        /// the text box lies inside the flooded rows.
        func covers(_ box: CGRect, width w: Int, height h: Int) -> Bool {
            var textCells = 0, insideCells = 0
            for y in max(0, Int(box.minY)) ..< min(h, Int(box.maxY) + 1) {
                for x in max(0, Int(box.minX)) ..< min(w, Int(box.maxX) + 1) {
                    textCells += 1
                    if x >= rowMin[y], x <= rowMax[y] {
                        insideCells += 1
                    }
                }
            }
            return textCells > 0 && Double(insideCells) >= 0.8 * Double(textCells)
        }
    }

    /// Flood fill from every matching cell of `box`. `nil` when nothing matches or the area reaches the edge: a
    /// balloon is closed, an area that reaches the window or the page edge is sky, a wall or a panel background,
    /// not a balloon (filling it would paint a band across the page).
    private static func floodFill(width w: Int, height h: Int, from box: CGRect, matches: (Int) -> Bool) -> Flood? {
        var seen = [Bool](repeating: false, count: w * h)
        var stack: [Int] = []
        for y in max(0, Int(box.minY)) ..< min(h, Int(box.maxY) + 1) {
            for x in max(0, Int(box.minX)) ..< min(w, Int(box.maxX) + 1) where matches(y * w + x) {
                seen[y * w + x] = true
                stack.append(y * w + x)
            }
        }
        guard !stack.isEmpty else { return nil }
        var minX = w, maxX = 0, minY = h, maxY = 0
        var rowMin = [Int](repeating: w, count: h), rowMax = [Int](repeating: -1, count: h)
        while let i = stack.popLast() {
            let x = i % w, y = i / w
            minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
            rowMin[y] = min(rowMin[y], x); rowMax[y] = max(rowMax[y], x)
            for (nx, ny) in [(x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)]
                where nx >= 0 && nx < w && ny >= 0 && ny < h {
                let j = ny * w + nx
                if !seen[j], matches(j) {
                    seen[j] = true
                    stack.append(j)
                }
            }
        }
        guard minX > 1, minY > 1, maxX < w - 2, maxY < h - 2 else { return nil }
        var area = 0
        for y in minY ... maxY where rowMax[y] >= rowMin[y] {
            area += rowMax[y] - rowMin[y] + 1
        }
        return Flood(minX: minX, maxX: maxX, minY: minY, maxY: maxY, rowMin: rowMin, rowMax: rowMax, area: area)
    }

    /// The balloon's real outline: each row's span, left edges down and right edges back up. Rows hold the
    /// glyphs inside them, so the text is covered too; the outline itself stays.
    private static func outline(
        _ flood: Flood,
        window: CGRect,
        sx: CGFloat,
        sy: CGFloat,
        rect: CGRect
    ) -> UIBezierPath {
        let shape = UIBezierPath()
        var left: [CGPoint] = [], right: [CGPoint] = []
        for y in flood.minY ... flood.maxY where flood.rowMax[y] >= flood.rowMin[y] {
            let py = window.minY + (CGFloat(y) + 0.5) / sy
            left.append(CGPoint(x: window.minX + (CGFloat(flood.rowMin[y]) + 0.5) / sx, y: py))
            right.append(CGPoint(x: window.minX + (CGFloat(flood.rowMax[y]) + 0.5) / sx, y: py))
        }
        guard let first = left.first else { return shape }
        shape.move(to: CGPoint(x: first.x, y: rect.minY))
        for p in left {
            shape.addLine(to: p)
        }
        if let last = left.last {
            shape.addLine(to: CGPoint(x: last.x, y: rect.maxY))
        }
        if let last = right.last {
            shape.addLine(to: CGPoint(x: last.x, y: rect.maxY))
        }
        for p in right.reversed() {
            shape.addLine(to: p)
        }
        if let top = right.first {
            shape.addLine(to: CGPoint(x: top.x, y: rect.minY))
        }
        shape.close()
        return shape
    }

    /// The enclosing region of one OCR line, in page pixels: a screentone caption box, or a closed balloon.
    struct Region {
        var rect: CGRect
        var caption: Bool
    }

    /// Each line's region (lettering items 13, 18): its screentone caption box when it sits on tone, else the closed
    /// balloon around it; lines with neither are left out.
    static func lineRegions(_ lines: [TranslationOCRLine], page: CGImage, minConfidence: Double) -> [Int: Region] {
        let w = CGFloat(page.width), h = CGFloat(page.height)
        let boxes = lines.map { CGRect(x: $0.x * w, y: $0.y * h, width: $0.w * w, height: $0.h * h) }
        var out: [Int: Region] = [:]
        for (i, l) in lines.enumerated()
            where l.confidence >= minConfidence && !TranslationText.trim(l.text).isEmpty {
            let box = boxes[i]
            if let c = MangaTone.captionBox(
                page, text: box, lineHeight: min(box.width, box.height), obstacles: boxes
            ) {
                out[i] = Region(rect: c, caption: true)
            } else if let b = balloonInterior(page, text: box, fill: sampleFill(page, around: box)),
                      MangaTone.plainInside(
                          page, text: box, lineHeight: min(box.width, box.height), obstacles: boxes, balloon: b.rect,
                          shape: { b.shape.contains($0) }
                      ) {
                out[i] = Region(rect: b.rect, caption: false)
            }
        }
        return out
    }

    /// The OCR groups lines by distance, so two balloons that touch become one and the translation lands on the
    /// seam. Each line is checked for the closed balloon it sits in; lines in different balloons are grouped again
    /// per balloon, with the core's rules, before anything is translated.
    static func splitByBalloon(
        _ balloons: [TranslationBalloon], lines: [TranslationOCRLine], page: CGImage,
        mode: TranslationReadingMode, minConfidence: Double, regions: [Int: Region]
    ) -> [TranslationBalloon] {
        let w = CGFloat(page.width), h = CGFloat(page.height)
        func area(_ r: CGRect) -> CGFloat {
            r.isNull ? 0 : r.width * r.height
        }
        var out: [TranslationBalloon] = []
        for balloon in balloons {
            guard balloon.lines.count > 1 else {
                out.append(balloon)
                continue
            }
            var groups: [(inside: CGRect?, lines: [Int])] = []
            for i in balloon.lines where lines.indices.contains(i) {
                let l = lines[i]
                let box = CGRect(x: l.x * w, y: l.y * h, width: l.w * w, height: l.h * h)
                let inside = regions[i]?.rect
                let k = groups.firstIndex { g in
                    switch (g.inside, inside) {
                    case let (a?, b?): area(a.intersection(b)) > 0.5 * min(area(a), area(b))
                    case (nil, nil): true
                    case let (a?, nil): a.contains(CGPoint(x: box.midX, y: box.midY))
                    case (nil, _?): false
                    }
                }
                if let k {
                    groups[k].lines.append(i)
                } else {
                    groups.append((inside, [i]))
                }
            }
            // Joined balloons (two lobes, one outline) share one inside: their text is centred on different axes.
            // Lines (top to bottom) are cut where both edges jump the same way; left-aligned narration keeps its
            // left edge and is never cut.
            groups = groups.flatMap { group -> [(inside: CGRect?, lines: [Int])] in
                let sorted = group.lines.sorted { lines[$0].y < lines[$1].y }
                var parts: [[Int]] = [[]]
                for i in sorted {
                    if let previous = parts[parts.count - 1].last {
                        let a = lines[previous], b = lines[i]
                        let limit = max(a.w, b.w) * 0.15
                        let left = b.x - a.x, right = (b.x + b.w) - (a.x + a.w)
                        if (left > limit && right > limit) || (left < -limit && right < -limit) {
                            parts.append([])
                        }
                    }
                    parts[parts.count - 1].append(i)
                }
                return parts.map { (group.inside, $0) }
            }
            guard groups.count > 1 else {
                out.append(balloon)
                continue
            }
            for group in groups {
                let page = TranslationPage(width: Double(w), height: Double(h), lines: group.lines.map { lines[$0] })
                for var part in TranslationManga.balloons(page, mode: mode, minConfidence: minConfidence) {
                    part.lines = part.lines.map { group.lines[$0] }
                    out.append(part)
                }
            }
        }
        return out
    }

    /// The balloon's own colour: the median of a thin ring just outside the text box.
    static func sampleFill(_ page: CGImage, around rect: CGRect) -> UIColor {
        let ring = rect.insetBy(dx: -5, dy: -5).intersection(CGRect(x: 0, y: 0, width: page.width, height: page.height))
        guard let crop = page.cropping(to: ring.integral), crop.width > 2, crop.height > 2 else { return .white }
        let w = min(crop.width, 24), h = min(crop.height, 24)
        guard let pixels = rasterise(crop, width: w, height: h, quality: .medium) else { return .white }
        struct Sample { var luma: Double, r: Double, g: Double, b: Double }
        var samples: [Sample] = []
        for y in 0 ..< h {
            for x in 0 ..< w where x == 0 || y == 0 || x == w - 1 || y == h - 1 {
                let i = (y * w + x) * 4
                let r = Double(pixels[i]) / 255, g = Double(pixels[i + 1]) / 255, b = Double(pixels[i + 2]) / 255
                samples.append(Sample(luma: 0.299 * r + 0.587 * g + 0.114 * b, r: r, g: g, b: b))
            }
        }
        guard !samples.isEmpty else { return .white }
        samples.sort { $0.luma < $1.luma }
        let m = samples[samples.count / 2]
        return UIColor(red: m.r, green: m.g, blue: m.b, alpha: 1)
    }

    // MARK: Text

    static func transformed(_ text: String, textCase: String) -> String {
        switch textCase {
        case "upper": return text.uppercased()
        case "normal":
            var out = ""
            var capitalise = true
            for ch in text.lowercased() {
                if capitalise, ch.isLetter {
                    out += String(ch).uppercased()
                    capitalise = false
                } else {
                    out.append(ch)
                }
                if ".!?…。！？".contains(ch) {
                    capitalise = true
                }
            }
            return out
        default: return text
        }
    }

    /// The bundled Comic Neue, registered with the system once.
    private static let registered: Bool = {
        guard let folder = Bundle.main.url(forResource: "ComicNeue", withExtension: nil),
              let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        else { return false }
        for file in files where file.pathExtension == "ttf" {
            CTFontManagerRegisterFontsForURL(file as CFURL, .process, nil)
        }
        return true
    }()

    static func font(_ style: MangaLetterStyle, size: CGFloat) -> UIFont {
        let name = style.font
        _ = registered
        let candidates: [String] = switch name {
        case "", "Comic Neue":
            [style.bold ? "ComicNeue-Bold" : "ComicNeue-Regular", "ChalkboardSE-Bold", "MarkerFelt-Wide"]
        case "clean":
            [style.bold ? "AvenirNext-DemiBold" : "AvenirNext-Regular", "HelveticaNeue-Bold"]
        case "narrow":
            [
                style.bold ? "AvenirNextCondensed-DemiBold" : "AvenirNextCondensed-Regular",
                "HelveticaNeue-CondensedBold",
            ]
        case "serif":
            [style.bold ? "Georgia-Bold" : "Georgia", "TimesNewRomanPS-BoldMT"]
        default:
            []
        }
        for candidate in candidates {
            if let f = UIFont(name: candidate, size: size) {
                return f
            }
        }
        if !name.isEmpty, candidates.isEmpty,
           let f = UIFont(name: name, size: size) ?? UIFont.fontNames(forFamilyName: name).first
               .flatMap({ UIFont(name: $0, size: size) }) {
            return f
        }
        return UIFont.systemFont(ofSize: size, weight: style.bold ? .bold : .regular)
    }

    private static func isCJKText(_ s: String) -> Bool {
        s.unicodeScalars.contains { TranslationManga.isCJK($0) }
    }

    enum Pass { case clear, letter }

    static func draw(
        _ item: Item, in ctx: CGContext, page: CGImage, size: CGSize, style: MangaLetterStyle, pass: Pass
    ) {
        var cover = coverRect(item.rect, size: size)
        guard cover.width > 4, cover.height > 4 else { return }
        let textBox = CGRect(
            x: item.rect.minX * size.width, y: item.rect.minY * size.height,
            width: item.rect.width * size.width, height: item.rect.height * size.height
        )
        let fill = sampleFill(page, around: textBox)
        let lineBoxes = item.lines.map {
            CGRect(
                x: $0.minX * size.width,
                y: $0.minY * size.height,
                width: $0.width * size.width,
                height: $0.height * size.height
            )
        }
        let inkLines = lineBoxes.isEmpty ? [textBox] : lineBoxes
        let thickness = inkLines.map { min($0.width, $0.height) }.sorted()[inkLines.count / 2]
        let grow = max(2, Int(thickness * 0.12))
        // Text in a caption box has no balloon: letters in an outline wall off bits of tone that a flood would take
        // for one.
        let inside = item.caption != nil ? nil : balloonInterior(page, text: textBox, fill: fill).flatMap { b in
            MangaTone.plainInside(
                page, text: textBox, lineHeight: thickness, obstacles: item.others.map { denormalised($0, size) },
                balloon: b.rect, shape: { b.shape.contains($0) }
            ) ? b : nil
        }
        let pixels = MangaInk.Pixels(page, rect: inkLines.reduce(textBox) { $0.union($1) }.insetBy(
            dx: -CGFloat(grow + 6), dy: -CGFloat(grow + 6)
        ))
        var mask = pixels.map { MangaInk.inkMask($0, lines: inkLines, page: page) }
        // In a closed balloon the outline is not ink: only pixels inside its interior count, so nothing is
        // "repaired" along the outline when the text touches or crosses it.
        if let inside, let px = pixels, var kept = mask {
            for i in kept.indices where kept[i] {
                let point = CGPoint(
                    x: px.rect.minX + CGFloat(i % px.w) + 0.5,
                    y: px.rect.minY + CGFloat(i / px.w) + 0.5
                )
                if !inside.shape.contains(point) {
                    kept[i] = false
                }
            }
            mask = kept
        }
        let look = pixels.flatMap { px in mask.flatMap { MangaInk.look(px, mask: $0, background: fill) } }
        ctx.setFillColor(fill.cgColor)
        if inside == nil {
            drawUnenclosed(
                item, page: page, size: size, style: style, pass: pass,
                ink: Ink(lines: inkLines, thickness: thickness, grow: grow, pixels: pixels, mask: mask, look: look),
                fill: fill
            )
            return
        }
        // A box with a gradient or shading is repaired like art; a flat one is filled in its own shape.
        let flat = inside.map { isFlat($0.rect, page: page) } ?? false
        if let inside, flat {
            // The whole inside of the balloon is cleared; the lettering uses the box inscribed in it.
            let r = inside.rect.insetBy(dx: 1, dy: 1)
            if pass == .clear {
                inside.shape.fill()
            }
            cover = placeLettering(in: inside, room: r, textBox: textBox, cover: cover)
        } else if var px = pixels, let mask {
            // No flat balloon (a gradient box, shading or art): only the letters are painted out, with the picture
            // around them, so the art stays and gradients carry on underneath.
            if pass == .clear {
                MangaInk.repair(&px, mask: mask, grow: grow)
                px.image()?.draw(in: px.rect)
            }
            let lines = inkLines.reduce(inkLines[0]) { $0.union($1) }
            cover = inside.map { $0.rect.insetBy(dx: $0.rect.width * 0.06, dy: $0.rect.height * 0.1) }
                ?? lines.insetBy(dx: -lines.width * 0.08, dy: -lines.height * 0.12)
                .intersection(CGRect(origin: .zero, size: size))
        } else if pass == .clear {
            UIBezierPath(roundedRect: cover, cornerRadius: min(cover.width, cover.height) * 0.28).fill()
        }
        guard pass == .letter else { return }

        letterText(
            item, size: size, style: style,
            paint: LetterPaint(
                cover: cover, fill: fill, look: look, thickness: thickness, narration: inside.map { !$0.round } ?? false
            )
        )
    }

    /// Where a block was found and how it is painted, as read in `draw`.
    private struct LetterPaint {
        var cover: CGRect
        var fill: UIColor
        var look: MangaInk.Look?
        var thickness: CGFloat
        var narration: Bool
    }

    /// A balloon whose top and bottom edges share one colour is flat; a gradient or shading is repaired like art.
    private static func isFlat(_ rect: CGRect, page: CGImage) -> Bool {
        let probe = { (y: CGFloat) in
            sampleFill(page, around: CGRect(x: rect.midX - 6, y: y, width: 12, height: 4))
        }
        let top = probe(rect.minY + rect.height * 0.12), bottom = probe(rect.maxY - rect.height * 0.12 - 4)
        var t = (CGFloat(0), CGFloat(0), CGFloat(0), CGFloat(0)), u = t
        top.getRed(&t.0, green: &t.1, blue: &t.2, alpha: &t.3)
        bottom.getRed(&u.0, green: &u.1, blue: &u.2, alpha: &u.3)
        return (abs(t.0 - u.0) + abs(t.1 - u.1) + abs(t.2 - u.2)) * 255 < 40
    }

    /// The box the lettering takes inside a flat balloon.
    private static func placeLettering(
        in inside: (rect: CGRect, round: Bool, shape: UIBezierPath), room inner: CGRect, textBox: CGRect, cover: CGRect
    ) -> CGRect {
        let k: CGFloat = inside.round ? 0.15 : 0.04
        // The lettering stays where the original text was: a joined balloon's middle is the seam between
        // its lobes. It may grow into the balloon's inscribed box, around the same centre.
        let room = inner.insetBy(dx: inner.width * k, dy: inner.height * k)
        let w = min(room.width, max(cover.width, textBox.width * 1.3))
        let h = min(room.height, max(cover.height, textBox.height * 1.4))
        var placed = CGRect(x: textBox.midX - w / 2, y: textBox.midY - h / 2, width: w, height: h)
        placed.origin.x = min(max(placed.minX, room.minX), room.maxX - w)
        placed.origin.y = min(max(placed.minY, room.minY), room.maxY - h)
        // Keep it inside the real outline (a lobe's edge, not just the bounding box): shrink around the centre
        // until the corners and edge midpoints are inside.
        for _ in 0 ..< 14 {
            let probes = [
                CGPoint(x: placed.minX, y: placed.minY), CGPoint(x: placed.maxX, y: placed.minY),
                CGPoint(x: placed.minX, y: placed.maxY), CGPoint(x: placed.maxX, y: placed.maxY),
                CGPoint(x: placed.minX, y: placed.midY), CGPoint(x: placed.maxX, y: placed.midY),
            ]
            if probes.allSatisfy({ inside.shape.contains($0) }) || placed.width < textBox.width * 0.6 {
                break
            }
            placed = placed.insetBy(dx: placed.width * 0.04, dy: placed.height * 0.02)
        }
        return placed
    }

    private static func letterText(_ item: Item, size: CGSize, style: MangaLetterStyle, paint: LetterPaint) {
        let (cover, fill, look, thickness) = (paint.cover, paint.fill, paint.look, paint.thickness)
        let textCase = style.textCase == "auto" && item.upper ? "upper" : style.textCase
        let text = transformed(TranslationText.trim(item.text), textCase: textCase)
        let cjk = isCJKText(text)
        let phone = max(1, size.width / 390)
        // Never larger than the original lettering: its line thickness is about the font size it was set in.
        let original = item.lines.map { min($0.width * size.width, $0.height * size.height) }.sorted()
        let originalSize = original.isEmpty ? CGFloat.infinity : original[original.count / 2] * 1.1
        let cap = style.maxSize > 0
            ? Int(CGFloat(style.maxSize) * phone)
            : Int(min(min(cover.width, cover.height), originalSize))
        let fit = TranslationManga.fitText(TranslationFitInput(
            width: Double(cover.width), height: Double(cover.height), text: text,
            charWidthRatio: cjk ? 1.0 : 0.52, lineHeight: 1.12, padding: 0.06,
            minSize: max(6, Int(8 * phone)), maxSize: max(8, min(cap, Int(60 * phone)))
        ))
        var pointSize = CGFloat(fit.fontSize)
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.baseWritingDirection = fit.rtl ? .rightToLeft : .leftToRight
        paragraph.lineBreakMode = .byClipping
        // The original's colours: its letter colour when it reads on the balloon, and its outline.
        let plain: UIColor = luma(fill) > 0.45 ? .black : .white
        var color = plain
        var stroke: (color: UIColor, percent: CGFloat)?
        if let look, style.colors != "plain" {
            if let s = look.stroke {
                color = look.text
                stroke = (s.color, min(14, max(3, s.width / max(1, thickness) * 220)))
            } else if abs(luma(look.text) - luma(fill)) > 0.35 {
                color = look.text
            }
        }
        // Rectangular boxes are narration: they get a book face unless the reader picked a font.
        let narration = paint.narration
        var face = style
        if narration, style.font.isEmpty {
            face.font = "Georgia-Bold"
        }
        func attributed(_ line: String, _ size: CGFloat) -> NSAttributedString {
            var attributes: [NSAttributedString.Key: Any] = [
                .font: font(face, size: size), .foregroundColor: color, .paragraphStyle: paragraph,
            ]
            if let stroke {
                attributes[.strokeColor] = stroke.color
                attributes[.strokeWidth] = -stroke.percent
            }
            return NSAttributedString(string: line, attributes: attributes)
        }
        // The real font is wider or narrower than the core's estimate: shrink until the widest line fits.
        let inner = cover.width * 0.88
        for _ in 0 ..< 6 {
            let widest = fit.lines.map { attributed($0, pointSize).size().width }.max() ?? 0
            if widest <= inner || pointSize <= 6 {
                break
            }
            pointSize = max(6, pointSize * inner / widest * 0.98)
        }
        let lineHeight = pointSize * 1.12
        let total = lineHeight * CGFloat(fit.lines.count)
        var y = cover.midY - total / 2
        for line in fit.lines {
            let s = attributed(line, pointSize)
            s.draw(in: CGRect(
                x: cover.minX,
                y: y + (lineHeight - pointSize * 1.2) / 2,
                width: cover.width,
                height: lineHeight * 1.3
            ))
            y += lineHeight
        }
    }

    static func luma(_ c: UIColor) -> Double {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        c.getRed(&r, green: &g, blue: &b, alpha: &a)
        return Double(0.299 * r + 0.587 * g + 0.114 * b)
    }
}

/// Blocks with no closed balloon: caption boxes, text on tone or art, free text (lettering items 19 to 22).
extension MangaLettering {
    /// The original text of a block with no closed balloon, as read in `draw`.
    struct Ink {
        var lines: [CGRect]
        var thickness: CGFloat
        var grow: Int
        var pixels: MangaInk.Pixels?
        var mask: [Bool]?
        var look: MangaInk.Look?
    }

    /// No closed balloon: a screentone caption box, text on tone, or free text on art or paper (items 19 to 21).
    private static func drawUnenclosed(
        _ item: Item, page: CGImage, size: CGSize, style: MangaLetterStyle, pass: Pass, ink: Ink, fill: UIColor
    ) {
        // Much bigger than the page's usual text, on art: a sound effect, left as drawn.
        if item.skipEffects, item.usualThickness > 0, ink.thickness > item.usualThickness * 1.9 {
            return
        }
        let lineHeight = ink.thickness
        let pageRect = CGRect(origin: .zero, size: size)
        let others = item.others.map { denormalised($0, size) }
        let union = ink.lines.reduce(ink.lines[0]) { $0.union($1) }
        // A caption box counts only when it was found on all four sides and holds the whole text.
        let caption = item.caption.map { denormalised($0, size) }.flatMap { box in
            box.insetBy(dx: -2, dy: -2).contains(union.insetBy(dx: -lineHeight * 0.3, dy: -lineHeight * 0.3)
                .intersection(pageRect)) ? box : nil
        }
        if let caption, let tone = MangaTone.cover(
            page, lines: ink.lines, caption: caption, lineHeight: lineHeight, grow: ink.grow, obstacles: others
        ) {
            if pass == .clear {
                tone.patch?.draw(in: tone.rect)
                return
            }
            let r = TranslationManga.letteringRoom(
                text: TranslationBox(x: union.minX, y: union.minY, w: union.width, h: union.height),
                caption: TranslationBox(x: caption.minX, y: caption.minY, w: caption.width, h: caption.height),
                lineHeight: Double(lineHeight)
            )
            letterBlock(
                item, in: CGRect(x: r.x, y: r.y, width: r.w, height: r.h).intersection(pageRect), size: size,
                style: style, lineHeight: lineHeight, colors: .cover(tone.background), narration: true
            )
            return
        }
        if !MangaTone.smooth(page, text: union, lineHeight: lineHeight, obstacles: others),
           let patch = MangaTone.patch(page, lines: ink.lines, lineHeight: lineHeight, obstacles: others) {
            // Tone, hatching or art and no box: one flat rounded patch over the block, lettered inside it.
            if pass == .clear {
                patch.color.setFill()
                UIBezierPath(roundedRect: patch.rect, cornerRadius: lineHeight * 0.2).fill()
                return
            }
            letterBlock(
                item, in: patch.rect.insetBy(dx: lineHeight * 0.15, dy: lineHeight * 0.15), size: size,
                style: style, lineHeight: lineHeight, colors: .cover(patch.color), narration: false
            )
            return
        }
        // Paper or a soft gradient: the letters are repaired from the picture around them.
        if pass == .clear {
            if var px = ink.pixels, let mask = ink.mask {
                MangaInk.repair(&px, mask: mask, grow: ink.grow)
                px.image()?.draw(in: px.rect)
            }
            return
        }
        let probe = Lettering(item: item, style: style, size: size, narration: false)
        let room = MangaTone.freeRoom(page, text: union, lineHeight: lineHeight) { room in
            probe.fitsAtTarget(room, lineHeight: lineHeight)
        }
        letterBlock(
            item, in: room.intersection(pageRect), size: size, style: style, lineHeight: lineHeight,
            colors: .page(look: ink.look, fill: fill), narration: false
        )
    }

    /// How a block's colours are chosen.
    enum Colors {
        /// On a cover laid over the original: dark letters with a light outline on a light or mid cover
        /// (luma ≥ 0.35), light letters with a dark outline on a dark one.
        case cover(UIColor)
        /// On the page itself (free text): the original letters' colour and outline when found.
        case page(look: MangaInk.Look?, fill: UIColor)
    }

    /// The text, face and widths of a block, for trying rooms before lettering.
    struct Lettering {
        let text: String
        let face: MangaLetterStyle
        let fixed: Double?

        init(item: Item, style: MangaLetterStyle, size: CGSize, narration: Bool) {
            let textCase = style.textCase == "auto" && item.upper ? "upper" : style.textCase
            text = MangaLettering.transformed(TranslationText.trim(item.text), textCase: textCase)
            var face = style
            if narration, style.font.isEmpty {
                face.font = "Georgia-Bold"
            }
            self.face = face
            fixed = style.maxSize > 0 ? Double(CGFloat(style.maxSize) * max(1, size.width / 390)) : nil
        }

        func width(_ line: String, _ points: Double) -> Double {
            Double(NSAttributedString(
                string: line,
                attributes: [.font: MangaLettering.font(face, size: CGFloat(points))]
            ).size()
                .width)
        }

        /// The block fits `room` at its starting size (the original line height or the fixed size).
        func fitsAtTarget(_ room: CGRect, lineHeight: CGFloat) -> Bool {
            let fit = TranslationManga.fitBlock(
                text, width: Double(room.width), height: Double(room.height), lineHeight: Double(lineHeight),
                fixedSize: fixed, measure: width
            )
            return !fit.overflow && fit.size >= (fixed ?? Double(lineHeight)) - 1e-6
        }
    }

    private static func denormalised(_ n: CGRect, _ size: CGSize) -> CGRect {
        CGRect(
            x: n.minX * size.width,
            y: n.minY * size.height,
            width: n.width * size.width,
            height: n.height * size.height
        )
    }

    /// Letters a block with no closed balloon in `room` (lettering items 19 to 21): one size for the whole block,
    /// starting at the original line height ("Like the original") or the reader's size, shrunk and re-wrapped by
    /// the real font's widths until it fits, never under 0.45 × the original line height, and never drawn outside
    /// the room. Colours are the original letters' (`look`); `fill` (free text) only decides when the letters
    /// would not read on it.
    private static func letterBlock(
        _ item: Item, in room: CGRect, size: CGSize, style: MangaLetterStyle, lineHeight: CGFloat, colors: Colors,
        narration: Bool
    ) {
        guard room.width > 4, room.height > 4 else { return }
        let lettering = Lettering(item: item, style: style, size: size, narration: narration)
        let text = lettering.text
        let face = lettering.face
        var color: UIColor = .black
        // The outline's colour and width in page pixels (outside the letters, as in the original).
        var stroke: (color: UIColor, width: CGFloat)?
        switch colors {
        case let .cover(background):
            let light = luma(background) >= 0.35
            color = light ? .black : .white
            stroke = (light ? .white : .black, min(4, max(1.5, lineHeight * 0.1)))
        case let .page(look, fill):
            color = luma(fill) > 0.45 ? .black : .white
            if let found = look, style.colors != "plain" {
                if let s = found.stroke {
                    color = found.text
                    stroke = (s.color, min(max(1, lineHeight * 0.2), max(1, s.width)))
                } else if abs(luma(found.text) - luma(fill)) > 0.35 {
                    color = found.text
                }
            }
        }
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.baseWritingDirection = text.unicodeScalars.contains(where: TranslationManga.isRTL)
            ? .rightToLeft : .leftToRight
        paragraph.lineBreakMode = .byClipping
        // `halo`: the outline alone, twice its width and centred on the letters' edge, drawn under the letters so
        // only its outer half shows.
        func attributed(_ line: String, _ points: CGFloat, halo: Bool = false) -> NSAttributedString {
            var attributes: [NSAttributedString.Key: Any] = [
                .font: font(face, size: points), .foregroundColor: color, .paragraphStyle: paragraph,
            ]
            if halo, let stroke {
                attributes[.strokeColor] = stroke.color
                attributes[.strokeWidth] = stroke.width * 2 / max(1, points) * 100
            }
            return NSAttributedString(string: line, attributes: attributes)
        }
        let fit = TranslationManga.fitBlock(
            text, width: Double(room.width), height: Double(room.height), lineHeight: Double(lineHeight),
            fixedSize: lettering.fixed,
            measure: { line, points in
                Double(attributed(line, CGFloat(points)).size().width) + (stroke.map { Double($0.width) * 2 } ?? 0)
            }
        )
        let points = CGFloat(fit.size)
        let step = points * 1.12
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        ctx.saveGState()
        ctx.clip(to: room)
        var y = room.midY - step * CGFloat(fit.lines.count) / 2
        for line in fit.lines {
            let frame = CGRect(x: room.minX, y: y + (step - points * 1.2) / 2, width: room.width, height: step * 1.3)
            if stroke != nil {
                attributed(line, points, halo: true).draw(in: frame)
            }
            attributed(line, points).draw(in: frame)
            y += step
        }
        ctx.restoreGState()
    }
}
