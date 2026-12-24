import SwiftUI
import UIKit

/// A one-line title that scrolls when it does not fit, as J2K's marquee toolbar title.
struct MarqueeText: View {
    let text: String
    let font: Font

    @State private var textWidth: CGFloat = 0
    @State private var containerWidth: CGFloat = 0
    @State private var start = Date()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // The hidden copy sets the height and takes the offered width.
        Text(text).font(font).lineLimit(1).hidden()
            .frame(maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { containerWidth = $0 }
            .background(alignment: .leading) {
                label.hidden()
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { textWidth = $0 }
            }
            .overlay(alignment: .leading) {
                // With Reduce Motion the title stays put, truncated.
                if textWidth > containerWidth, containerWidth > 0, !reduceMotion {
                    TimelineView(.animation) { context in
                        HStack(spacing: Marquee.gap) {
                            label
                            label
                        }
                        .offset(x: Marquee.offset(
                            elapsed: context.date.timeIntervalSince(start),
                            textWidth: textWidth,
                            containerWidth: containerWidth
                        ))
                    }
                } else {
                    Text(text).font(font).lineLimit(1)
                }
            }
            .clipped()
            .onChange(of: text) { start = Date() }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(text)
    }

    private var label: some View {
        Text(text).font(font).lineLimit(1).fixedSize()
    }
}

/// J2K's vertical page seekbar: a track with a tick per page, the first page at the top. It
/// reports every page passed while dragging, so the reader can follow along.
struct VerticalPageSlider: View {
    @Binding var value: Double
    let count: Int
    let onEditingChanged: (Bool) -> Void

    @Environment(\.palette) private var palette
    @State private var dragging = false

    nonisolated static let thumb: CGFloat = 22

    /// The page under a touch `y` points down a track `height` tall.
    nonisolated static func page(at y: CGFloat, height: CGFloat, count: Int) -> Int {
        guard count > 1 else { return 0 }
        let usable = max(height - thumb, 1)
        let fraction = min(max((y - thumb / 2) / usable, 0), 1)
        return Int((fraction * CGFloat(count - 1)).rounded())
    }

    /// Where page `index` sits on a track `height` tall.
    nonisolated static func position(of index: Int, height: CGFloat, count: Int) -> CGFloat {
        guard count > 1 else { return thumb / 2 }
        return thumb / 2 + (height - thumb) * CGFloat(index) / CGFloat(count - 1)
    }

    var body: some View {
        GeometryReader { geometry in
            let height = geometry.size.height
            let midX = geometry.size.width / 2
            let thumbY = Self.position(of: Int(value), height: height, count: count)
            ZStack(alignment: .topLeading) {
                Canvas { context, size in
                    let track = CGRect(
                        x: midX - 2,
                        y: Self.thumb / 2,
                        width: 4,
                        height: max(size.height - Self.thumb, 0)
                    )
                    context.fill(Path(roundedRect: track, cornerRadius: 2), with: .color(.white.opacity(0.25)))
                    let filled = CGRect(x: track.minX, y: track.minY, width: 4, height: thumbY - track.minY)
                    context.fill(Path(roundedRect: filled, cornerRadius: 2), with: .color(palette.primary))
                    // A tick per page, as J2K's stepped slider, while they stay apart enough to read.
                    guard count > 1, (size.height - Self.thumb) / CGFloat(count - 1) >= 4 else { return }
                    for index in 0 ..< count {
                        let y = Self.position(of: index, height: size.height, count: count)
                        let tick = CGRect(x: midX - 5, y: y - 0.75, width: 10, height: 1.5)
                        context.fill(Path(tick), with: .color(.white.opacity(Double(index) <= value ? 0.9 : 0.45)))
                    }
                }
                Circle()
                    .fill(.white)
                    .frame(width: Self.thumb, height: Self.thumb)
                    .scaleEffect(dragging ? 1.15 : 1)
                    .shadow(color: .black.opacity(0.3), radius: 3)
                    .position(x: midX, y: thumbY)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        if !dragging {
                            dragging = true
                            onEditingChanged(true)
                        }
                        let page = Double(Self.page(at: drag.location.y, height: height, count: count))
                        if page != value {
                            value = page
                        }
                    }
                    .onEnded { _ in
                        dragging = false
                        onEditingChanged(false)
                    }
            )
        }
        .frame(width: 36)
        .animation(.easeOut(duration: 0.15), value: dragging)
        .accessibilityElement()
        .accessibilityLabel("Page")
        .accessibilityValue("\(Int(value) + 1) of \(count)")
        .accessibilityAdjustableAction { direction in
            let step = direction == .increment ? 1.0 : -1.0
            value = min(max(value + step, 0), Double(max(count - 1, 0)))
            onEditingChanged(false)
        }
    }
}

/// J2K's navigation overlay (`ReaderNavigationOverlayView`): the tap zones in colour with their
/// names, shown briefly when the reader opens or the layout changes.
struct TapZonesOverlay: View {
    let navigation: TapNavigation
    let inversion: TapNavigation.Inversion
    let mode: ReadingMode

    // J2K's navigation_menu, navigation_next and navigation_prev colours.
    private static let menuColor = Color(red: 0x95 / 255, green: 0x81 / 255, blue: 0x8D / 255).opacity(0.8)
    private static let nextColor = Color(red: 0xA6 / 255, green: 0xCF / 255, blue: 0xD5 / 255).opacity(0.8)
    private static let previousColor = Color(red: 0x7D / 255, green: 0x11 / 255, blue: 0x28 / 255).opacity(0.8)

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let regions = navigation.overlayRegions(inversion: inversion, mode: mode)
            ZStack(alignment: .topLeading) {
                Self.menuColor
                if !regions.contains(where: { $0.rect.contains(CGPoint(x: 0.5, y: 0.5)) }) {
                    zoneLabel("Menu").position(x: size.width / 2, y: size.height / 2)
                }
                ForEach(Array(regions.enumerated()), id: \.offset) { _, region in
                    let rect = CGRect(
                        x: region.rect.minX * size.width,
                        y: region.rect.minY * size.height,
                        width: region.rect.width * size.width,
                        height: region.rect.height * size.height
                    )
                    Rectangle()
                        .fill(region.step > 0 ? Self.nextColor : Self.previousColor)
                        .frame(width: rect.width, height: rect.height)
                        .overlay { zoneLabel(region.step > 0 ? "Next" : "Previous") }
                        .offset(x: rect.minX, y: rect.minY)
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func zoneLabel(_ title: String) -> some View {
        Text(title)
            .font(.title.weight(.bold))
            .foregroundStyle(.white)
            .shadow(color: .black, radius: 0, x: 1.5, y: 1.5)
            .shadow(color: .black, radius: 2)
    }
}

/// A short message over the pages, on the reader's dark glass.
struct ReaderToast: View {
    let message: String

    var body: some View {
        Text(message)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.white)
            .lineLimit(2)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background { ReaderGlass(shape: Capsule(), tint: 0.5) }
            .environment(\.colorScheme, .dark)
            .accessibilityAddTraits(.isStaticText)
    }
}

/// The long strip's scroll view, for the reader around it: tap scrolling by part of a screen
/// (J2K's `smoothScrollBy`), and what is on screen for screenshots.
@MainActor
final class StripScroller {
    weak var scrollView: UIScrollView?
    /// How far the strip is zoomed (J2K's `WebtoonFrame`), 1 when not.
    var zoomScale: CGFloat = 1
    /// The current item and its frame on screen, for screenshots of what is shown.
    var current: (id: String, frame: CGRect)?

    /// The scroll offset with the content's top at 0.
    var offset: CGFloat {
        guard let scrollView else { return 0 }
        return scrollView.contentOffset.y + scrollView.adjustedContentInset.top
    }

    /// Smoothly scrolls three quarters of what is on screen (less of the strip when zoomed, so
    /// nothing is skipped); false without a scroll view to move.
    func scroll(forward: Bool) -> Bool {
        guard let scrollView, scrollView.bounds.height > 0 else { return false }
        let insets = scrollView.adjustedContentInset
        let viewport = scrollView.bounds.height - insets.top - insets.bottom
        let target = StripScrolling.tapTarget(
            offset: offset,
            viewport: viewport,
            content: scrollView.contentSize.height,
            forward: forward,
            zoom: zoomScale
        )
        scrollView.setContentOffset(CGPoint(x: scrollView.contentOffset.x, y: target - insets.top), animated: true)
        return true
    }
}

/// Finds the `UIScrollView` that hosts this view.
struct ScrollViewFinder: UIViewRepresentable {
    let found: @MainActor (UIScrollView) -> Void

    func makeUIView(context _: Context) -> FinderView {
        let view = FinderView()
        view.found = found
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: FinderView, context _: Context) {
        view.found = found
    }

    final class FinderView: UIView {
        var found: (@MainActor (UIScrollView) -> Void)?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            var view = superview
            while let current = view {
                if let scrollView = current as? UIScrollView {
                    found?(scrollView)
                    return
                }
                view = current.superview
            }
        }
    }
}

/// A round reader button: white symbol on a light disc, readable on any page.
struct ReaderControl: View {
    let systemImage: String
    let label: String
    var highlighted = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ReaderControlIcon(systemImage: systemImage, highlighted: highlighted)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        // The icons keep their size at large text sizes; a long press shows them enlarged.
        .accessibilityShowsLargeContentViewer {
            Label(label, systemImage: systemImage)
        }
    }
}

/// The round button's face, also used as a menu's label.
struct ReaderControlIcon: View {
    let systemImage: String
    var highlighted = false

    @Environment(\.palette) private var palette

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(highlighted ? palette.primary : .white)
            .frame(width: 40, height: 40)
            .background(.white.opacity(0.14), in: Circle())
            .contentShape(.hoverEffect, Circle())
            .hoverEffect(.highlight)
    }
}

/// How much of the bottom row's captions fit: capsules with a caption beside the icon, a small
/// caption under each icon, or icons only (a last resort).
enum ReaderBarTier { case labels, captions, icons }

/// An icon with its caption, for the bottom bar's buttons. The caption is always one line and
/// never hyphenated; VoiceOver and the large content viewer name every tier.
struct ReaderControlLabel: View {
    let systemImage: String
    let title: String
    var caption: String?
    var highlighted = false
    var tier = ReaderBarTier.labels

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.palette) private var palette

    var body: some View {
        Group {
            if tier == .icons || dynamicTypeSize.isAccessibilitySize {
                ReaderControlIcon(systemImage: systemImage, highlighted: highlighted)
            } else if tier == .captions {
                VStack(spacing: 3) {
                    Image(systemName: systemImage)
                        .font(.system(size: 18, weight: .semibold))
                        .frame(width: 44, height: 28)
                        .background(.white.opacity(0.14), in: Capsule())
                    Text(caption ?? title).font(.caption2.weight(.medium)).lineLimit(1).fixedSize()
                }
                .foregroundStyle(highlighted ? palette.primary : .white)
                .contentShape(.hoverEffect, Rectangle())
                .hoverEffect(.highlight)
            } else {
                HStack(spacing: 8) {
                    Image(systemName: systemImage).font(.system(size: 16, weight: .semibold))
                    Text(title).font(.subheadline.weight(.medium)).lineLimit(1).fixedSize()
                }
                .foregroundStyle(highlighted ? palette.primary : .white)
                .padding(.horizontal, 14)
                .frame(height: 40)
                .background(.white.opacity(0.14), in: Capsule())
                .contentShape(.hoverEffect, Capsule())
                .hoverEffect(.highlight)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityShowsLargeContentViewer {
            Label(title, systemImage: systemImage)
        }
    }
}

/// The Translate button's bounds, so the one-time tip can point at it.
struct ReaderTipAnchorKey: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil

    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = value ?? nextValue()
    }
}

/// The one-time callout under or over the Translate button, in the reader's glass.
struct ReaderBarTip: View {
    let anchor: CGRect
    let size: CGSize
    let customise: () -> Void
    let dismiss: () -> Void

    @Environment(\.palette) private var palette

    var body: some View {
        let width = min(300, size.width - 32)
        let left = min(max(anchor.midX - width / 2, 16), size.width - width - 16)
        let above = anchor.minY > 220
        VStack(alignment: .leading, spacing: 10) {
            Text("New: translate pages here. You can remove it or change these buttons in Reader settings \u{203A} Interface.")
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Customise", action: customise).buttonStyle(.bordered)
                Spacer()
                Button("Got it", action: dismiss).buttonStyle(.borderedProminent)
            }
            .controlSize(.small)
        }
        .foregroundStyle(.white)
        .padding(14)
        .frame(width: width, alignment: .leading)
        .background { ReaderGlass(shape: RoundedRectangle(cornerRadius: 18, style: .continuous), tint: 0.6) }
        .overlay(alignment: above ? .bottomLeading : .topLeading) {
            Image(systemName: above ? "arrowtriangle.down.fill" : "arrowtriangle.up.fill")
                .font(.system(size: 14)).foregroundStyle(Color(white: 0.12))
                .offset(x: min(max(anchor.midX - left - 7, 18), width - 32), y: above ? 12 : -12)
        }
        .padding(.leading, left)
        .padding(above ? .bottom : .top, above ? size.height - anchor.minY + 12 : anchor.maxY + 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: above ? .bottomLeading : .topLeading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("reader.barTip")
    }
}

extension View {
    /// Dark frosted glass with a hairline edge, so bars stand out on white and black pages.
    func readerBar() -> some View {
        background {
            ReaderGlass(shape: RoundedRectangle(cornerRadius: 24, style: .continuous), tint: 0.45)
                .shadow(color: .black.opacity(0.3), radius: 12, y: 4)
        }
    }
}

/// The reader's dark glass: frosted with a dark tint and a hairline edge, or a solid near-black
/// with Reduce Transparency on (and a brighter edge with Increase Contrast).
struct ReaderGlass<Fill: InsettableShape>: View {
    let shape: Fill
    let tint: Double

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        Group {
            if reduceTransparency {
                shape.fill(Color(white: 0.11))
            } else {
                shape.fill(.ultraThinMaterial).overlay { shape.fill(.black.opacity(tint)) }
            }
        }
        .overlay { shape.strokeBorder(.white.opacity(contrast == .increased ? 0.4 : 0.12)) }
    }
}
