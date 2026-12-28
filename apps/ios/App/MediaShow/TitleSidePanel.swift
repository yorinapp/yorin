import SwiftUI

/// The iPad title page's side panel (title page board): about 400 pt wide, always visible beside the page, with no
/// sheets: Up next (art, progress), Resume, the three actions, and whatever the kind adds below (anime: Watch from).
struct TitleSidePanel<Actions: View, Extra: View>: View {
    /// The episode or chapter Resume continues.
    struct UpNext {
        var art: String?
        var seed: String
        var heading: String
        var detail: String?
        var progress: Double
        /// A cover (manga) shown small beside the text instead of the wide still.
        var cover: AnyView?
    }

    let upNext: UpNext?
    /// "Resume E5", "Read chapter 12".
    let resumeTitle: String
    var resumeIcon = "play.fill"
    var enabled = true
    var busy = false
    let accent: Color
    let onAccent: Color
    let resume: () -> Void
    /// "Choose source" on a long press of Resume (anime); nil for manga.
    var chooseSource: (() -> Void)?
    @ViewBuilder let actions: Actions
    @ViewBuilder let extra: Extra

    @Environment(\.palette) private var palette

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let upNext {
                    upNextCard(upNext)
                }
                resumeButton
                HStack(spacing: 8) {
                    actions
                }
                extra
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 40)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    @ViewBuilder
    private func upNextCard(_ next: UpNext) -> some View {
        if let cover = next.cover {
            HStack(spacing: 14) {
                cover.frame(width: 64).clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                upNextText(next)
            }
            .padding(12)
            .background(palette.background.opacity(0.5), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .accessibilityElement(children: .combine)
        } else {
            wideUpNext(next)
        }
    }

    private func wideUpNext(_ next: UpNext) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            MediaStill(url: next.art, seed: next.seed, cornerRadius: 0)
                .overlay(alignment: .bottom) {
                    if next.progress > 0 {
                        MediaProgressBar(value: next.progress, tint: accent, height: 3)
                    }
                }
            upNextText(next)
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(palette.background.opacity(0.5))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private func upNextText(_ next: UpNext) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("UP NEXT")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(next.heading)
                .font(.headline)
                .lineLimit(2)
            if let detail = next.detail {
                Text(detail).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var resumeButton: some View {
        Label {
            Text(resumeTitle)
        } icon: {
            if busy {
                ProgressView().tint(onAccent)
            } else {
                Image(systemName: resumeIcon)
            }
        }
        .font(.headline)
        .foregroundStyle(onAccent)
        .frame(maxWidth: .infinity, minHeight: 56)
        .background(accent, in: Capsule())
        .opacity(enabled ? 1 : 0.5)
        .contentShape(Capsule())
        .onTapGesture {
            if enabled {
                resume()
            }
        }
        .onLongPressGesture {
            if enabled, let chooseSource {
                Haptics.play(.press)
                chooseSource()
            }
        }
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: "Choose source") { chooseSource?() }
        .accessibilityIdentifier("title.panel.resume")
    }
}

/// One of the side panel's three actions (In library · Tracking · Share): an icon and a word on a rounded surface,
/// in the accent once on.
struct PanelActionLabel: View {
    let title: String
    let systemImage: String
    var filled = false
    let accent: Color
    let onAccent: Color

    @Environment(\.palette) private var palette

    var body: some View {
        // Icon beside the word where it fits, above it where the panel is narrow.
        ViewThatFits(in: .horizontal) {
            Label(title, systemImage: systemImage).labelStyle(.titleAndIcon)
            VStack(spacing: 2) {
                Image(systemName: systemImage)
                Text(title).font(.caption2)
            }
        }
        .font(.footnote.weight(.semibold))
        .foregroundStyle(filled ? onAccent : Color.primary)
        .lineLimit(1)
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity, minHeight: 50)
        .background(
            filled ? AnyShapeStyle(accent) : AnyShapeStyle(palette.onSurface.opacity(0.08)),
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// A heading above a block of the side panel ("Watch from"), with a control on the right.
struct PanelHeading<Trailing: View>: View {
    let title: String
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack {
            Text(title).font(.title3.weight(.bold)).lineLimit(1).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            trailing.fixedSize()
        }
        .padding(.top, 8)
    }
}
