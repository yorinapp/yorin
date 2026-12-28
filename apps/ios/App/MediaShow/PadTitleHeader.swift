import SwiftUI

/// The primary button (Resume E5, Continue Ch. 12, Play).
struct PadPrimary {
    var title: String
    var systemImage = "play.fill"
    var enabled = true
    var busy = false
    let action: () -> Void
    /// Long press (anime: Watch from).
    var longPress: (() -> Void)?
}

/// The iPad title page's header (title page v2): the poster, the kind eyebrow, a large title, one meta line, the
/// synopsis with More and one action row: the primary button, the Watching-from chip (anime), a divider and the
/// round buttons. The page's backdrop runs behind it, full width. Anime, movies and manga share it.
struct PadTitleHeader<Poster: View, Chip: View, Buttons: View>: View {
    let eyebrow: String?
    let title: String
    var subtitle: String?
    let meta: String?
    let synopsis: String?
    let primary: PadPrimary
    let accent: Color
    let onAccent: Color
    @ViewBuilder let poster: Poster
    @ViewBuilder let chip: Chip
    @ViewBuilder let buttons: Buttons

    @Environment(\.palette) private var palette
    @State private var expanded = false

    var body: some View {
        HStack(alignment: .bottom, spacing: 28) {
            poster
                .frame(width: 170, height: 255)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .shadow(color: .black.opacity(0.35), radius: 14, y: 8)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 8) {
                if let eyebrow, !eyebrow.isEmpty {
                    Text(eyebrow.uppercased())
                        .font(.caption.weight(.bold))
                        .kerning(1.2)
                        .foregroundStyle(palette.readableAccent(on: palette.background))
                }
                Text(title)
                    .font(.system(size: 38, weight: .bold))
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                    .textSelection(.enabled)
                    .accessibilityAddTraits(.isHeader)
                if let subtitle {
                    Text(subtitle).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
                if let meta, !meta.isEmpty {
                    Text(meta).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                }
                if let synopsis, !synopsis.isEmpty {
                    synopsisView(synopsis)
                }
                actionRow.padding(.top, 8)
            }
            .frame(maxWidth: 720, alignment: .leading)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 36)
        .padding(.top, 48)
        .padding(.bottom, 24)
    }

    private func synopsisView(_ text: String) -> some View {
        (Text(text).foregroundStyle(.primary.opacity(0.85))
            + Text(expanded ? "  Less" : "  More").fontWeight(.semibold)
            .foregroundStyle(palette.readableAccent(on: palette.background)))
            .font(.subheadline)
            .lineLimit(expanded ? nil : 2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture { Motion.animate { expanded.toggle() } }
            .accessibilityAddTraits(.isButton)
            .accessibilityHint(expanded ? "Shows less" : "Shows the whole synopsis")
    }

    /// One row where it fits; in a narrow window the round buttons drop under the primary button and the chip.
    private var actionRow: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                primaryButton
                chip
                divider
                buttons
            }
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    primaryButton
                    chip
                }
                HStack(spacing: 12) {
                    buttons
                }
            }
        }
    }

    private var divider: some View {
        Rectangle().fill(.primary.opacity(0.18)).frame(width: 1, height: 28).padding(.horizontal, 2)
    }

    private var primaryButton: some View {
        Button(action: primary.action) {
            HStack(spacing: 8) {
                if primary.busy {
                    ProgressView().tint(onAccent)
                } else {
                    Image(systemName: primary.systemImage)
                }
                Text(primary.title).lineLimit(1).fixedSize()
            }
            .font(.headline)
            .foregroundStyle(onAccent)
            .padding(.horizontal, 22)
            .frame(height: 50)
            .background(accent, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!primary.enabled || primary.busy)
        .opacity(primary.enabled ? 1 : 0.5)
        .simultaneousGesture(LongPressGesture(minimumDuration: 0.45).onEnded { _ in
            if primary.enabled, let longPress = primary.longPress {
                Haptics.play(.press)
                longPress()
            }
        })
    }
}

/// The slim bar pinned under the top once the header has scrolled away: the small poster, the title and subtitle,
/// the chip (anime) and the primary button.
struct PadPinnedBar<Poster: View, Trailing: View>: View {
    let title: String
    let subtitle: String?
    @ViewBuilder let poster: Poster
    @ViewBuilder let trailing: Trailing

    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: 12) {
            poster
                .frame(width: 30, height: 45)
                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.subheadline.weight(.bold)).lineLimit(1)
                if let subtitle {
                    Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            trailing
        }
        .padding(.horizontal, 36)
        .frame(height: 58)
        .background(palette.background)
        .overlay(alignment: .bottom) { Rectangle().fill(.primary.opacity(0.1)).frame(height: 0.5) }
    }
}

/// The compact primary button of the pinned bar.
struct PadPinnedButton: View {
    let title: String
    var systemImage = "play.fill"
    var enabled = true
    let accent: Color
    let onAccent: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(onAccent)
                .lineLimit(1)
                .padding(.horizontal, 16)
                .frame(height: 38)
                .background(accent, in: Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.5)
    }
}
