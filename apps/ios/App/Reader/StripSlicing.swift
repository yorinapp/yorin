import CoreGraphics

/// Very tall long strip pages (whole chapters in one image, as some webtoon sites serve) are shown
/// as slices: one strip item per slice, each showing its band of the page. Only the slices on
/// screen then have an image layer, none taller than a GPU texture may be, instead of one layer
/// tens of thousands of points tall. Slices meet exactly, with no gap between them; the page gap
/// stays between pages.
enum StripSlicing {
    /// Pages taller than this many screens at the strip's width are sliced.
    static let threshold: CGFloat = 3.5
    /// Slices are about this many screens tall.
    static let sliceScreens: CGFloat = 1

    /// The bands of a page `pageHeight` points tall, from its top, for a screen `viewport` tall:
    /// the whole page when it is not tall enough to slice, else bands of whole points about a
    /// screen tall that cover the page exactly, each starting where the one before ends.
    static func slices(pageHeight: CGFloat, viewport: CGFloat) -> [ClosedRange<CGFloat>] {
        let height = max(pageHeight, 0)
        guard viewport > 0, height > viewport * threshold else { return [0 ... height] }
        let count = Int((height / (viewport * sliceScreens)).rounded(.up))
        var bounds = (0 ... count).map { (height * CGFloat($0) / CGFloat(count)).rounded() }
        bounds[count] = height
        return zip(bounds, bounds.dropFirst()).map { $0 ... $1 }
    }

    /// The image rows a band shows of an image `pixelHeight` rows tall laid over a page
    /// `pageHeight` points tall. Neighbouring bands share their boundary, so every row is shown
    /// once: no seam, no overlap.
    static func pixelRows(of band: ClosedRange<CGFloat>, pageHeight: CGFloat, pixelHeight: Int) -> Range<Int> {
        guard pageHeight > 0, pixelHeight > 0 else { return 0 ..< 0 }
        func row(_ y: CGFloat) -> Int {
            min(pixelHeight, max(0, Int((y / pageHeight * CGFloat(pixelHeight)).rounded())))
        }
        let top = row(band.lowerBound)
        return top ..< max(top, row(band.upperBound))
    }

    /// One strip item: a whole item, or a band of a sliced page.
    struct Piece: Equatable {
        /// The item it shows (an index into the items).
        let item: Int
        let slice: Int
        let sliceCount: Int
        /// The band of the item, from its top.
        let band: ClosedRange<CGFloat>
        /// Where it lies down the strip.
        let span: ClosedRange<CGFloat>
    }

    /// The strip's items cut into pieces: items at `spans` (laid out with the page gap between
    /// them) whose `sliceable` flag is set are cut into bands, the rest stay whole.
    static func pieces(
        spans: [ClosedRange<CGFloat>],
        sliceable: [Bool],
        viewport: CGFloat
    ) -> [Piece] {
        spans.enumerated().flatMap { item, span -> [Piece] in
            let height = span.upperBound - span.lowerBound
            let bands = sliceable.indices.contains(item) && sliceable[item]
                ? slices(pageHeight: height, viewport: viewport)
                : [0 ... height]
            return bands.enumerated().map { slice, band in
                Piece(
                    item: item,
                    slice: slice,
                    sliceCount: bands.count,
                    band: band,
                    span: span.lowerBound + band.lowerBound ... span.lowerBound + band.upperBound
                )
            }
        }
    }
}

/// The long strip's width and gaps: its side padding for phones in portrait and for wider screens
/// (an iPad, landscape), and the gap between pages.
enum StripWidth {
    /// The page gap's choices, in points.
    static let gaps = [0, 2, 4, 8, 16, 24]
    /// The wide side padding's choices, in percent; -1 follows the phone's.
    static let widePaddings = [-1, 0, 5, 10, 15, 20, 25, 30, 35]

    static func clampedGap(_ gap: Int) -> Int {
        min(max(gap, 0), gaps.last ?? 0)
    }

    static func clampedWidePadding(_ padding: Int) -> Int {
        padding < 0 ? -1 : min(padding, widePaddings.last ?? 0)
    }

    /// Whether the strip is shown wide: on an iPad, or wider than tall.
    static func isWide(_ size: CGSize, pad: Bool) -> Bool {
        pad || size.width > size.height
    }

    /// The side padding in percent for a strip of `size`: the wide one when set and wide.
    static func sidePadding(phone: Int, wide: Int, size: CGSize, pad: Bool) -> Int {
        wide >= 0 && isWide(size, pad: pad) ? wide : phone
    }

    static func gapTitle(_ gap: Int) -> String {
        gap == 0 ? "None" : "\(gap) pt"
    }

    static func widePaddingTitle(_ padding: Int) -> String {
        padding < 0 ? "Same as side padding" : "\(padding)%"
    }
}

/// The reader's page width on wide screens (an iPad, or any landscape), in percent of the screen
/// width. The long strip is this wide, centred; a paged page or spread is fitted into a centred
/// box this wide and the full height.
enum PageWidth {
    /// The choices, in percent; 100 is the full screen.
    static let choices = [100, 90, 80, 70, 60, 50]
    static let full = 100

    /// The choice nearest `percent`.
    static func clamped(_ percent: Int) -> Int {
        choices.min { abs($0 - percent) < abs($1 - percent) } ?? full
    }

    /// The width for the old per-side padding setting: padding p% per side is 100 - 2p, rounded
    /// to the nearest choice; -1 ("same as side padding") is full.
    static func migrated(fromWidePadding padding: Int) -> Int {
        padding < 0 ? full : clamped(full - 2 * padding)
    }

    /// The stored width: the new value when set, else the old padding migrated, else full.
    static func resolved(stored: Int?, legacyPadding: Int?) -> Int {
        if let stored {
            return clamped(stored)
        }
        if let legacyPadding {
            return migrated(fromWidePadding: legacyPadding)
        }
        return full
    }

    /// The width in effect: the set one on wide screens, the full screen otherwise.
    static func effective(_ percent: Int, size: CGSize, pad: Bool) -> Int {
        StripWidth.isWide(size, pad: pad) ? clamped(percent) : full
    }

    /// The long strip's side margin in percent of the screen on each side.
    static func sideMargin(_ percent: Int) -> Int {
        (full - clamped(percent)) / 2
    }

    /// The long strip's side padding in percent: on an iPad or in landscape the page width sets it, and Full keeps
    /// the phone side padding (`phonePadding`, Settings → Reader → Webtoon side padding).
    static func stripPadding(_ percent: Int, phonePadding: Int, wide: Bool) -> Int {
        guard wide, clamped(percent) < full else { return phonePadding }
        return sideMargin(percent)
    }

    /// The width of the centred box for a screen `screenWidth` wide.
    static func boxWidth(screenWidth: CGFloat, percent: Int) -> CGFloat {
        screenWidth * CGFloat(clamped(percent)) / 100
    }

    /// The size a page of `aspect` (width / height) takes in a box `percent` wide of `screen`,
    /// at the full height, keeping its aspect ratio.
    static func fitted(aspect: CGFloat, in screen: CGSize, percent: Int) -> CGSize {
        let box = CGSize(width: boxWidth(screenWidth: screen.width, percent: percent), height: screen.height)
        guard aspect > 0, box.width > 0, box.height > 0 else { return box }
        return aspect > box.width / box.height
            ? CGSize(width: box.width, height: box.width / aspect)
            : CGSize(width: box.height * aspect, height: box.height)
    }

    static func title(_ percent: Int) -> String {
        percent >= full ? "Full" : "\(percent)%"
    }
}
