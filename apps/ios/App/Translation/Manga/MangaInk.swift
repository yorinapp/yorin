import CoreGraphics
import UIKit

/// Reads how a balloon's original lettering looks (its colour, and an outline when it has one) and repairs the
/// picture under it, so the translation can be lettered the way the page was.
enum MangaInk {
    struct Look {
        var text: UIColor
        /// The outline's colour and width in page pixels, when the original letters are outlined.
        var stroke: (color: UIColor, width: CGFloat)?
    }

    /// A page region as RGBA bytes, origin top left.
    struct Pixels {
        let rect: CGRect
        let w: Int, h: Int
        var data: [UInt8]

        init?(_ page: CGImage, rect wanted: CGRect) {
            let r = wanted.intersection(CGRect(x: 0, y: 0, width: page.width, height: page.height)).integral
            guard r.width >= 2, r.height >= 2, let crop = page.cropping(to: r) else { return nil }
            rect = r
            w = Int(r.width)
            h = Int(r.height)
            data = [UInt8](repeating: 0, count: w * h * 4)
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let c = CGContext(
                      data: &data, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  ) else { return nil }
            c.draw(crop, in: CGRect(x: 0, y: 0, width: w, height: h))
        }

        func rgb(_ i: Int) -> (Int, Int, Int) {
            (Int(data[i * 4]), Int(data[i * 4 + 1]), Int(data[i * 4 + 2]))
        }

        func luma(_ i: Int) -> Double {
            let (r, g, b) = rgb(i)
            return (0.299 * Double(r) + 0.587 * Double(g) + 0.114 * Double(b)) / 255
        }

        func image() -> UIImage? {
            var copy = data
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let c = CGContext(
                      data: &copy, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  ), let cg = c.makeImage() else { return nil }
            return UIImage(cgImage: cg)
        }
    }

    private static func distance(_ a: (Int, Int, Int), _ b: (Int, Int, Int)) -> Int {
        abs(a.0 - b.0) + abs(a.1 - b.1) + abs(a.2 - b.2)
    }

    private static func components(_ c: UIColor) -> (Int, Int, Int) {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        c.getRed(&r, green: &g, blue: &b, alpha: &a)
        return (Int(r * 255), Int(g * 255), Int(b * 255))
    }

    /// The pixels of the original letters inside `lines` (page pixels): those clearly away from the colour around
    /// them. `around` is sampled per line, so a gradient behind the text is not mistaken for ink.
    static func inkMask(_ px: Pixels, lines: [CGRect], page: CGImage) -> [Bool] {
        var mask = [Bool](repeating: false, count: px.w * px.h)
        for line in lines {
            let bg = components(MangaLettering.sampleFill(page, around: line))
            let box = line.offsetBy(dx: -px.rect.minX, dy: -px.rect.minY).insetBy(dx: -2, dy: -2)
            for y in max(0, Int(box.minY)) ..< min(px.h, Int(box.maxY.rounded(.up))) {
                for x in max(0, Int(box.minX)) ..< min(px.w, Int(box.maxX.rounded(.up))) {
                    let i = y * px.w + x
                    if distance(px.rgb(i), bg) > 110 {
                        mask[i] = true
                    }
                }
            }
        }
        return mask
    }

    /// The letters' colour, and their outline when there is one: ink both clearly darker and clearly lighter than
    /// the background, where the part that touches the background is the outline.
    static func look(_ px: Pixels, mask: [Bool], background: UIColor) -> Look? {
        let bgLuma = MangaLettering.luma(background)
        var dark: [Int] = [], light: [Int] = []
        for i in 0 ..< mask.count where mask[i] {
            let l = px.luma(i)
            if l < bgLuma - 0.25 {
                dark.append(i)
            } else if l > bgLuma + 0.25 {
                light.append(i)
            }
        }
        let total = dark.count + light.count
        guard total >= 12 else { return nil }
        func median(_ idx: [Int]) -> UIColor {
            let sorted = idx.sorted { px.luma($0) < px.luma($1) }
            let (r, g, b) = px.rgb(sorted[sorted.count / 2])
            return UIColor(red: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: 1)
        }
        let both = Double(dark.count) > Double(total) * 0.15 && Double(light.count) > Double(total) * 0.15
        guard both else {
            return Look(text: median(dark.count >= light.count ? dark : light), stroke: nil)
        }
        // The outline is the group whose pixels touch the background most.
        func edgeShare(_ idx: [Int]) -> Double {
            var edge = 0
            for i in idx {
                let x = i % px.w, y = i / px.w
                for (nx, ny) in [(x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)]
                    where nx >= 0 && nx < px.w && ny >= 0 && ny < px.h && !mask[ny * px.w + nx] {
                    edge += 1
                    break
                }
            }
            return Double(edge) / Double(max(1, idx.count))
        }
        let (outline, fill) = edgeShare(dark) >= edgeShare(light) ? (dark, light) : (light, dark)
        // Outline area ≈ perimeter × width; the perimeter is the fill's own edge (fill pixels next to anything
        // that is not fill). Fully outlined letters never touch the background, so that can't be used.
        var isFill = [Bool](repeating: false, count: mask.count)
        for i in fill {
            isFill[i] = true
        }
        var fillEdge = 0
        for i in fill {
            let x = i % px.w, y = i / px.w
            if [(x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)].contains(where: { nx, ny in
                nx < 0 || nx >= px.w || ny < 0 || ny >= px.h || !isFill[ny * px.w + nx]
            }) {
                fillEdge += 1
            }
        }
        let perimeter = Double(max(1, fillEdge))
        let width = CGFloat(min(6, max(1, Double(outline.count) / perimeter)))
        return Look(text: median(fill), stroke: (median(outline), width))
    }

    /// Paints over the original letters with the picture around them: each covered pixel takes the colours found
    /// left, right, above and below it, weighted by distance, so gradients and soft shading carry on underneath.
    static func repair(_ px: inout Pixels, mask: [Bool], grow: Int) {
        let w = px.w, h = px.h
        var cover = mask
        if grow > 0 {
            var out = cover
            for y in 0 ..< h {
                for x in 0 ..< w where cover[y * w + x] {
                    for dy in -grow ... grow {
                        let yy = y + dy
                        guard yy >= 0, yy < h else { continue }
                        for dx in -grow ... grow {
                            let xx = x + dx
                            if xx >= 0, xx < w {
                                out[yy * w + xx] = true
                            }
                        }
                    }
                }
            }
            cover = out
        }
        let source = px.data
        for y in 0 ..< h {
            for x in 0 ..< w where cover[y * w + x] {
                var sum = (0.0, 0.0, 0.0), weight = 0.0
                for (dx, dy) in [(-1, 0), (1, 0), (0, -1), (0, 1)] {
                    var xx = x, yy = y, steps = 0
                    while xx >= 0, xx < w, yy >= 0, yy < h, cover[yy * w + xx] {
                        xx += dx
                        yy += dy
                        steps += 1
                    }
                    guard xx >= 0, xx < w, yy >= 0, yy < h else { continue }
                    let j = (yy * w + xx) * 4
                    let k = 1.0 / Double(steps * steps)
                    sum.0 += Double(source[j]) * k
                    sum.1 += Double(source[j + 1]) * k
                    sum.2 += Double(source[j + 2]) * k
                    weight += k
                }
                guard weight > 0 else { continue }
                let i = (y * w + x) * 4
                px.data[i] = UInt8(min(255, sum.0 / weight))
                px.data[i + 1] = UInt8(min(255, sum.1 / weight))
                px.data[i + 2] = UInt8(min(255, sum.2 / weight))
                px.data[i + 3] = 255
            }
        }
    }
}

/// Text on screentone (halftone dots, as in most scanned manga narration): finds the caption box around it, reads
/// the letters' colours without the dots, and covers them with the tone's own flat colour instead of smearing the
/// dots into streaks.
enum MangaTone {
    /// Luma per pixel (0…1) and a box blur of radius `r` (luma and colour), from integral images.
    struct Field {
        let w: Int, h: Int, r: Int
        var raw: [Double]
        var blur: [Double]
        private var sums: [[Int]]

        init(_ px: MangaInk.Pixels, radius: Int) {
            w = px.w
            h = px.h
            r = radius
            raw = (0 ..< px.w * px.h).map { px.luma($0) }
            let iw = w + 1
            sums = [[Int]](repeating: [Int](repeating: 0, count: iw * (h + 1)), count: 3)
            for c in 0 ..< 3 {
                for y in 0 ..< h {
                    var row = 0
                    for x in 0 ..< w {
                        row += Int(px.data[(y * w + x) * 4 + c])
                        sums[c][(y + 1) * iw + x + 1] = sums[c][y * iw + x + 1] + row
                    }
                }
            }
            blur = []
            blur = (0 ..< w * h).map { i in color(i % w, i / w).luma }
        }

        /// Blurred colour at (x, y), 0…1 per channel.
        func color(_ x: Int, _ y: Int) -> RGB {
            let x0 = max(0, x - r), y0 = max(0, y - r), x1 = min(w, x + r + 1), y1 = min(h, y + r + 1)
            let iw = w + 1, n = Double(max(1, (x1 - x0) * (y1 - y0))) * 255
            func s(_ c: Int) -> Double {
                Double(sums[c][y1 * iw + x1] - sums[c][y0 * iw + x1] - sums[c][y1 * iw + x0] + sums[c][y0 * iw + x0]) /
                    n
            }
            return RGB(r: s(0), g: s(1), b: s(2))
        }
    }

    /// A colour, 0…1 per channel.
    struct RGB {
        var r, g, b: Double

        var luma: Double {
            0.299 * r + 0.587 * g + 0.114 * b
        }

        static func + (a: RGB, b: RGB) -> RGB {
            RGB(r: a.r + b.r, g: a.g + b.g, b: a.b + b.b)
        }

        static func / (a: RGB, n: Double) -> RGB {
            RGB(r: a.r / n, g: a.g / n, b: a.b / n)
        }
    }

    /// The blur radius: about the dot spacing of usual screentones at this text size.
    static func radius(_ lineHeight: CGFloat) -> Int {
        max(2, min(6, Int((lineHeight * 0.12).rounded())))
    }

    /// Halftone: pixels differ from their blurred surroundings by 0.06 or more on average (flat colour, gradients
    /// and paper are below 0.03).
    static let textureThreshold = 0.06

    private static func median(_ v: [Double]) -> Double {
        guard !v.isEmpty else { return 0 }
        let s = v.sorted()
        return s[s.count / 2]
    }

    private static func mask(_ rects: [CGRect], grow: CGFloat, in window: CGRect, w: Int, h: Int) -> [Bool] {
        var m = [Bool](repeating: false, count: w * h)
        for rect in rects where !rect.isNull && !rect.isInfinite {
            let b = rect.insetBy(dx: -grow, dy: -grow).offsetBy(dx: -window.minX, dy: -window.minY)
            let y0 = max(0, Int(b.minY)), y1 = min(h, Int(b.maxY.rounded(.up)))
            let x0 = max(0, Int(b.minX)), x1 = min(w, Int(b.maxX.rounded(.up)))
            guard y0 < y1, x0 < x1 else { continue }
            for y in y0 ..< y1 {
                for x in x0 ..< x1 {
                    m[y * w + x] = true
                }
            }
        }
        return m
    }

    /// Whether the text's surroundings (a ring one line height wide, other text left out) are screentone.
    static func textured(_ page: CGImage, text: CGRect, lineHeight: CGFloat, obstacles: [CGRect]) -> Bool {
        (surroundings(page, text: text, lineHeight: lineHeight, obstacles: obstacles)?.texture ?? 0) >= textureThreshold
    }

    /// The ring one line height wide around the text (other text left out): its texture (mean |pixel − blurred|)
    /// and spread (standard deviation of the blurred luma), both 0…1.
    static func surroundings(
        _ page: CGImage, text: CGRect, lineHeight: CGFloat, obstacles: [CGRect], within: CGRect? = nil,
        shape: ((CGPoint) -> Bool)? = nil, ringWidth: CGFloat? = nil
    ) -> Surroundings? {
        let ring = text.insetBy(dx: -(ringWidth ?? lineHeight), dy: -(ringWidth ?? lineHeight))
        let window = within.map { ring.intersection($0) } ?? ring
        guard !window.isNull, let px = MangaInk.Pixels(page, rect: window) else { return nil }
        let field = Field(px, radius: radius(lineHeight))
        let skip = mask(obstacles + [text], grow: lineHeight * 0.2, in: px.rect, w: px.w, h: px.h)
        var total = 0.0, sum = 0.0, squares = 0.0, n = 0
        var deviations: [Double] = []
        let r = CGFloat(field.r + 1)
        for i in 0 ..< px.w * px.h where !skip[i] {
            if let shape {
                // Only well inside the shape: the blur must not reach its outline.
                let p = CGPoint(x: px.rect.minX + CGFloat(i % px.w) + 0.5, y: px.rect.minY + CGFloat(i / px.w) + 0.5)
                guard shape(p), shape(CGPoint(x: p.x - r, y: p.y)), shape(CGPoint(x: p.x + r, y: p.y)),
                      shape(CGPoint(x: p.x, y: p.y - r)), shape(CGPoint(x: p.x, y: p.y + r)) else { continue }
            }
            let deviation = abs(field.raw[i] - field.blur[i])
            total += deviation
            deviations.append(deviation)
            sum += field.blur[i]
            squares += field.blur[i] * field.blur[i]
            n += 1
        }
        guard n >= 40 else { return nil }
        let mean = sum / Double(n)
        return Surroundings(
            texture: total / Double(n), spread: max(0, squares / Double(n) - mean * mean).squareRoot(),
            typical: median(deviations)
        )
    }

    /// See `surroundings`.
    struct Surroundings {
        /// Mean |pixel luma − blurred luma|.
        var texture: Double
        /// Standard deviation of the blurred luma.
        var spread: Double
        /// Median |pixel luma − blurred luma|: high only when most pixels are dots, not for a few letters' edges.
        var typical: Double
    }

    /// A closed balloon is plain inside (median |pixel − blurred| under 0.01 in a ring of min(line height, 16 px)
    /// around the text,
    /// inside it and away from its outline); a "balloon" flooded in
    /// screentone or shading is not one, and its text is covered like text on tone.
    static func plainInside(
        _ page: CGImage, text: CGRect, lineHeight: CGFloat, obstacles: [CGRect], balloon: CGRect,
        shape: @escaping (CGPoint) -> Bool
    ) -> Bool {
        // A ring of at most 16 px: rotated text has a tall box, and a wide ring would reach the balloon's own edges.
        guard let ring = surroundings(
            page, text: text, lineHeight: lineHeight, obstacles: obstacles + [text], within: balloon, shape: shape,
            ringWidth: min(lineHeight, 16)
        ) else {
            // Too few pixels to measure: a small balloon is plain, but a "balloon" no bigger than the text (outlined
            // letters on tone walling in their own box; the flood takes ~3 px of outline) is not one (item 22b).
            let grown = text.insetBy(dx: -0.25 * lineHeight - 3, dy: -0.25 * lineHeight - 3)
            return !grown.contains(balloon)
        }
        return ring.typical < 0.01
    }

    /// Smooth surroundings (paper, flat colour, soft gradients): the median |pixel − blurred| in a ring one line
    /// height wide (other text left out) is under 0.01, so most of the ring is plain; a balloon outline or a few
    /// lines of art crossing it do not count. Text anywhere else (screentone, hatching, shading) is covered with a
    /// flat patch, never repaired pixel by pixel.
    static func smooth(_ page: CGImage, text: CGRect, lineHeight: CGFloat, obstacles: [CGRect]) -> Bool {
        (surroundings(page, text: text, lineHeight: lineHeight, obstacles: obstacles)?.typical ?? 0) < 0.01
    }

    /// The flat patch over text on tone or art when no caption box was found (lettering item 22): the block's box
    /// grown 0.3 line heights, then grown to hold every dark (luma < 0.35) or light (> 0.85) blob touching it that
    /// is letter-sized (at most 1.2 line heights each way), at most one line height further per side. Its colour is
    /// the median blurred colour of a 0.3 line height ring around it (other text left out).
    static func patch(
        _ page: CGImage, lines: [CGRect], lineHeight: CGFloat, obstacles: [CGRect]
    ) -> (rect: CGRect, color: UIColor)? {
        guard let first = lines.first else { return nil }
        let pageRect = CGRect(x: 0, y: 0, width: page.width, height: page.height)
        var rect = lines.reduce(first) { $0.union($1) }.insetBy(dx: -lineHeight * 0.3, dy: -lineHeight * 0.3)
            .intersection(pageRect)
        let limit = rect.insetBy(dx: -lineHeight, dy: -lineHeight).intersection(pageRect)
        guard let px = MangaInk.Pixels(page, rect: limit.insetBy(dx: -lineHeight, dy: -lineHeight)) else { return nil }
        let w = px.w, h = px.h
        let field = Field(px, radius: radius(lineHeight))
        let local = rect.offsetBy(dx: -px.rect.minX, dy: -px.rect.minY)
        let bound = limit.offsetBy(dx: -px.rect.minX, dy: -px.rect.minY)
        // Letter blobs touching the patch: flood each dark or light pixel on its edge band.
        var seen = [Bool](repeating: false, count: w * h)
        var grown = local
        let biggest = Int(lineHeight * 1.2)
        func ink(_ i: Int) -> Int {
            field.raw[i] < 0.35 ? 1 : field.raw[i] > 0.85 ? 2 : 0
        }
        let y0 = max(0, Int(local.minY)), y1 = min(h - 1, Int(local.maxY))
        let x0 = max(0, Int(local.minX)), x1 = min(w - 1, Int(local.maxX))
        if y0 < y1, x0 < x1 {
            for y in y0 ... y1 {
                for x in x0 ... x1 where y < y0 + 2 || y > y1 - 2 || x < x0 + 2 || x > x1 - 2 {
                    let start = y * w + x
                    let kind = ink(start)
                    guard kind != 0, !seen[start] else { continue }
                    var stack = [start], minX = x, maxX = x, minY = y, maxY = y, big = false
                    seen[start] = true
                    while let i = stack.popLast(), !big {
                        let cx = i % w, cy = i / w
                        minX = min(minX, cx); maxX = max(maxX, cx); minY = min(minY, cy); maxY = max(maxY, cy)
                        if maxX - minX > biggest || maxY - minY > biggest {
                            big = true
                        }
                        for (nx, ny) in [(cx - 1, cy), (cx + 1, cy), (cx, cy - 1), (cx, cy + 1)]
                            where nx >= 0 && nx < w && ny >= 0 && ny < h {
                            let j = ny * w + nx
                            if !seen[j], ink(j) == kind {
                                seen[j] = true
                                stack.append(j)
                            }
                        }
                    }
                    if !big {
                        grown = grown.union(CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1))
                    }
                }
            }
        }
        rect = grown.intersection(bound).offsetBy(dx: px.rect.minX, dy: px.rect.minY)
        // The colour around it.
        let ring = rect.insetBy(dx: -lineHeight * 0.3, dy: -lineHeight * 0.3).offsetBy(
            dx: -px.rect.minX, dy: -px.rect.minY
        )
        let inner = rect.offsetBy(dx: -px.rect.minX, dy: -px.rect.minY)
        let skip = mask(obstacles, grow: lineHeight * 0.2, in: px.rect, w: w, h: h)
        var samples: [RGB] = []
        for y in max(0, Int(ring.minY)) ..< min(h, Int(ring.maxY)) {
            for x in max(0, Int(ring.minX)) ..< min(w, Int(ring.maxX)) {
                let p = CGPoint(x: CGFloat(x) + 0.5, y: CGFloat(y) + 0.5)
                if !inner.contains(p), !skip[y * w + x] {
                    samples.append(field.color(x, y))
                }
            }
        }
        guard !samples.isEmpty else { return nil }
        samples.sort { $0.luma < $1.luma }
        let m = samples[samples.count / 2]
        return (rect, UIColor(red: m.r, green: m.g, blue: m.b, alpha: 1))
    }

    /// Room for free text on smooth paper (item 22): from the text's box grown 15%, widen (4% of the width per side
    /// and step, up to twice the width) and then heighten (0.25 line heights per side and step, up to 2 line heights
    /// more) while the added strips hold no ink (every pixel within 0.2 luma of the paper) and the text does not yet
    /// fit at its original size.
    static func freeRoom(
        _ page: CGImage, text: CGRect, lineHeight: CGFloat, fits: (CGRect) -> Bool
    ) -> CGRect {
        let pageRect = CGRect(x: 0, y: 0, width: page.width, height: page.height)
        var room = text.insetBy(dx: -text.width * 0.075, dy: -text.height * 0.075).intersection(pageRect)
        guard !fits(room),
              let px = MangaInk.Pixels(
                  page, rect: text.insetBy(dx: -text.width * 0.6, dy: -lineHeight * 1.2).intersection(pageRect)
              ) else { return room }
        let paper = MangaLettering.luma(MangaLettering.sampleFill(page, around: text))
        func clear(_ r: CGRect) -> Bool {
            let l = r.offsetBy(dx: -px.rect.minX, dy: -px.rect.minY)
            guard l.minX >= 0, l.minY >= 0, l.maxX <= CGFloat(px.w), l.maxY <= CGFloat(px.h) else { return false }
            for y in Int(l.minY) ..< max(Int(l.minY), Int(l.maxY)) {
                for x in Int(l.minX) ..< max(Int(l.minX), Int(l.maxX)) where abs(px.luma(y * px.w + x) - paper) > 0.2 {
                    return false
                }
            }
            return true
        }
        while room.width < text.width * 2, !fits(room) {
            let d = text.width * 0.04
            let left = CGRect(x: room.minX - d, y: room.minY, width: d, height: room.height)
            let right = CGRect(x: room.maxX, y: room.minY, width: d, height: room.height)
            guard clear(left), clear(right) else { break }
            room = room.insetBy(dx: -d, dy: 0)
        }
        while room.height < text.height + lineHeight * 2, !fits(room) {
            let d = lineHeight * 0.25
            let top = CGRect(x: room.minX, y: room.minY - d, width: room.width, height: d)
            let bottom = CGRect(x: room.minX, y: room.maxY, width: room.width, height: d)
            guard clear(top), clear(bottom) else { break }
            room = room.insetBy(dx: 0, dy: -d)
        }
        return room
    }

    /// The straight-edged tone box around text on screentone (lettering item 19), in page pixels: each side moves out
    /// a pixel at a time (left and right first, then top and bottom) while at least half of the new row or column
    /// (other text left out) stays within 0.12 of
    /// the tone (followed slowly, 20% per step, so gradients are fine but the blurred ramp of an edge is not). A side
    /// with no edge within 8 line
    /// heights of tone stops half a line height past the text; with fewer than 3 real edges there is no box.
    static func captionBox(_ page: CGImage, text: CGRect, lineHeight: CGFloat, obstacles: [CGRect]) -> CGRect? {
        guard lineHeight >= 4, textured(page, text: text, lineHeight: lineHeight, obstacles: obstacles) else {
            return nil
        }
        let reach = max(lineHeight * 10, 200)
        guard let px = MangaInk.Pixels(page, rect: text.insetBy(dx: -reach, dy: -reach)) else { return nil }
        let field = Field(px, radius: radius(lineHeight))
        let w = px.w, h = px.h
        let skip = mask(obstacles + [text], grow: lineHeight * 0.4, in: px.rect, w: w, h: h)
        let start = text.insetBy(dx: -lineHeight * 0.3, dy: -lineHeight * 0.3).offsetBy(
            dx: -px.rect.minX, dy: -px.rect.minY
        )
        // Inclusive bounds of the box so far.
        var side = [
            max(0, Int(start.minY)),
            min(h - 1, Int(start.maxY)),
            max(0, Int(start.minX)),
            min(w - 1, Int(start.maxX)),
        ]
        let initial = side
        let limit = Int(lineHeight * 8)
        // Top, bottom, left, right: the line just outside, the step and whether it is a row.
        func values(_ k: Int, at c: Int) -> (all: Int, tone: [Double]) {
            var out: [Double] = []
            if k < 2 {
                // Rows: only the outer fifth on each side, beside the text, so letters the OCR missed in the middle
                // of the box do not end it.
                let band = max(4, (side[3] - side[2] + 1) / 5)
                var all = 0
                for x in side[2] ... side[3] where x < side[2] + band || x > side[3] - band {
                    all += 1
                    if !skip[c * w + x] {
                        out.append(field.blur[c * w + x])
                    }
                }
                return (all, out)
            }
            for y in side[0] ... side[1] where !skip[y * w + c] {
                out.append(field.blur[y * w + c])
            }
            return (side[1] - side[0] + 1, out)
        }
        // The tone next to the text (a half line height ring) is where every side starts from.
        var ring: [Double] = []
        let around = start.insetBy(dx: -lineHeight * 0.5, dy: -lineHeight * 0.5)
        for y in max(0, Int(around.minY)) ..< min(h, Int(around.maxY)) {
            for x in max(0, Int(around.minX)) ..< min(w, Int(around.maxX)) where !skip[y * w + x] {
                ring.append(field.blur[y * w + x])
            }
        }
        guard ring.count >= 20 else { return nil }
        var ref = [Double](repeating: median(ring), count: 4)
        var done = [false, false, false, false], edge = [false, false, false, false]
        var travelled = [0, 0, 0, 0]
        // Left and right first (beside the text there is only tone), then top and bottom across the whole width,
        // where text the OCR missed is a small part of each row.
        for k in [2, 3, 0, 1] {
            while !done[k] {
                let next = side[k] + (k == 0 || k == 2 ? -1 : 1)
                guard next >= 0, next < (k < 2 ? h : w) else {
                    done[k] = true
                    continue
                }
                let (all, tone) = values(k, at: next)
                if Double(tone.count) < 0.3 * Double(all) {
                    side[k] = next
                    continue
                }
                func passes(_ tone: [Double]) -> Bool {
                    Double(tone.filter { abs($0 - ref[k]) <= 0.12 }.count) >= 0.5 * Double(tone.count)
                }
                // Letters (and their outline) poking out of the OCR boxes fail a few rows: the box goes on when
                // tone comes back within 0.6 line heights.
                if !passes(tone), let back = (1 ... max(1, Int(lineHeight * 0.6))).first(where: { d in
                    let c = next + (k == 0 || k == 2 ? -d : d)
                    guard c >= 0, c < (k < 2 ? h : w) else { return false }
                    let v = values(k, at: c)
                    return Double(v.tone.count) >= 0.3 * Double(v.all) && passes(v.tone)
                }) {
                    side[k] = next + (k == 0 || k == 2 ? -back : back)
                    continue
                }
                if passes(tone) {
                    side[k] = next
                    // Followed slowly: a gradient moves it, the blurred ramp of an edge does not.
                    ref[k] = 0.8 * ref[k] + 0.2 * median(tone)
                    travelled[k] += 1
                    if travelled[k] > limit {
                        done[k] = true
                    }
                } else {
                    done[k] = true
                    edge[k] = true
                }
            }
            if !edge[k] {
                let half = Int(lineHeight * 0.5)
                side[k] = min(max(0, initial[k] + (k == 0 || k == 2 ? -half : half)), (k < 2 ? h : w) - 1)
            }
        }
        // Only a box with all four edges found counts (a box guessed on fewer sides let old letters show).
        guard !edge.contains(false) else { return nil }
        return CGRect(
            x: px.rect.minX + CGFloat(side[2]), y: px.rect.minY + CGFloat(side[0]),
            width: CGFloat(side[3] - side[2] + 1), height: CGFloat(side[1] - side[0] + 1)
        ).intersection(CGRect(x: 0, y: 0, width: page.width, height: page.height))
    }

    struct Cover {
        /// The page region with the letters covered, to draw at `rect`.
        var patch: UIImage?
        var rect: CGRect
        /// The original letters' colour and outline, read without the dots.
        var look: MangaInk.Look?
        /// The tone laid down, at the middle of the text.
        var background: UIColor
    }

    /// Covers text on screentone (lettering item 20): the tone colour of each row (median of the blurred tone
    /// around the text in that row, smoothed over half a line height up and down) is laid flat, with a 3 px soft edge,
    /// over the whole caption box (text the OCR missed in it too), or with no box over the letters' own pixels grown by
    /// `grow`.
    /// The letters are the pixels well darker (0.3) or lighter (0.2) than the tone, with lone dots removed (3 × 3
    /// opening). `nil` when the background is not screentone and there is no box.
    static func cover(
        _ page: CGImage, lines: [CGRect], caption: CGRect?, lineHeight: CGFloat, grow: Int, obstacles: [CGRect]
    ) -> Cover? {
        guard let first = lines.first else { return nil }
        let text = lines.reduce(first) { $0.union($1) }
        if caption == nil, !textured(page, text: text, lineHeight: lineHeight, obstacles: obstacles) {
            return nil
        }
        let window = (caption.map { $0.union(text) } ?? text).insetBy(dx: -lineHeight, dy: -lineHeight)
        guard var px = MangaInk.Pixels(page, rect: window) else { return nil }
        let w = px.w, h = px.h
        let field = Field(px, radius: radius(lineHeight))
        let halo = mask(lines, grow: lineHeight * 0.2, in: px.rect, w: w, h: h)
        let others = mask(obstacles, grow: lineHeight * 0.2, in: px.rect, w: w, h: h)
        let inBox = caption.map { mask([$0.insetBy(dx: 2, dy: 2)], grow: 0, in: px.rect, w: w, h: h) }
        // Tone per row.
        var rows = [RGB?](repeating: nil, count: h)
        for y in 0 ..< h {
            var samples: [RGB] = []
            for x in 0 ..< w {
                let i = y * w + x
                if halo[i] || others[i] || inBox.map({ !$0[i] }) == true {
                    continue
                }
                samples.append(field.color(x, y))
            }
            if samples.count >= 4 {
                samples.sort { $0.luma < $1.luma }
                rows[y] = samples[samples.count / 2]
            }
        }
        guard let any = rows.firstIndex(where: { $0 != nil }) else { return nil }
        var filled = rows.map { $0 ?? rows[any]! }
        var last = rows[any]!
        for y in 0 ..< h {
            if let r = rows[y] {
                last = r
            } else {
                filled[y] = last
            }
        }
        let span = max(2 * field.r, Int(lineHeight / 2))
        let tone: [RGB] = (0 ..< h).map { y in
            let lo = max(0, y - span), hi = min(h - 1, y + span)
            return filled[lo ... hi].reduce(RGB(r: 0, g: 0, b: 0), +) / Double(hi - lo + 1)
        }
        // The letters: clearly darker or lighter than the tone, without lone dots.
        let core = mask(lines, grow: 2, in: px.rect, w: w, h: h)
        var dark = [Bool](repeating: false, count: w * h), light = dark
        for i in 0 ..< w * h where halo[i] {
            let t = tone[i / w].luma
            if core[i], field.raw[i] < t - 0.3 {
                dark[i] = true
            }
            if field.raw[i] > t + 0.2 {
                light[i] = true
            }
        }
        let glyphs = zip(open(dark, w: w, h: h), open(light, w: w, h: h)).map { $0 || $1 }
        let m = tone[h / 2]
        let background = UIColor(red: m.r, green: m.g, blue: m.b, alpha: 1)
        let look = MangaInk.look(px, mask: glyphs, background: background)
        // What is covered: the text area in the box, or the letters grown a little.
        let area = inBox ?? dilate(glyphs, w: w, h: h, by: grow)
        // A soft edge: full inside, two thirds and one third in the two pixel rings outside.
        var alpha = area.map { $0 ? 1.0 : 0.0 }
        var reached = area
        for step in 1 ... 2 {
            let next = dilate(reached, w: w, h: h, by: 1)
            for i in 0 ..< w * h where next[i] && !reached[i] {
                alpha[i] = 1 - Double(step) / 3
            }
            reached = next
        }
        for i in 0 ..< w * h where alpha[i] > 0 {
            let t = tone[i / w], a = alpha[i]
            for (c, v) in [t.r, t.g, t.b].enumerated() {
                px.data[i * 4 + c] = UInt8(max(
                    0,
                    min(255, (a * v * 255 + (1 - a) * Double(px.data[i * 4 + c])).rounded())
                ))
            }
            px.data[i * 4 + 3] = 255
        }
        return Cover(patch: px.image(), rect: px.rect, look: look, background: background)
    }

    static func dilate(_ m: [Bool], w: Int, h: Int, by n: Int) -> [Bool] {
        guard n > 0 else { return m }
        var out = m
        for y in 0 ..< h {
            for x in 0 ..< w where m[y * w + x] {
                for yy in max(0, y - n) ... min(h - 1, y + n) {
                    for xx in max(0, x - n) ... min(w - 1, x + n) {
                        out[yy * w + xx] = true
                    }
                }
            }
        }
        return out
    }

    /// 3 × 3 opening: erode, then dilate; removes dots and specks narrower than 3 px.
    static func open(_ m: [Bool], w: Int, h: Int) -> [Bool] {
        var eroded = [Bool](repeating: false, count: w * h)
        for y in 1 ..< max(1, h - 1) {
            for x in 1 ..< max(1, w - 1) where m[y * w + x] {
                var all = true
                for dy in -1 ... 1 where all {
                    for dx in -1 ... 1 where !m[(y + dy) * w + x + dx] {
                        all = false
                        break
                    }
                }
                eroded[y * w + x] = all
            }
        }
        return dilate(eroded, w: w, h: h, by: 1)
    }
}
