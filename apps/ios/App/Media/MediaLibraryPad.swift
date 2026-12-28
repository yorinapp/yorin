import MangaData
import MediaCore
import SwiftUI

/// The iPad library's Continue watching card (library board): the episode's 16:9 still with the title and
/// "E5 · 11 min left" over a dark foot, a play button at the top right and the progress along the bottom edge.
struct PadContinueCard: View {
    let item: MediaHistoryItem
    var width: CGFloat = 300

    @Environment(\.palette) private var palette

    var body: some View {
        MediaStill(url: item.episode.previewURL ?? item.media.backgroundURL ?? item.media.thumbnailURL,
                   seed: item.media.title, cornerRadius: 14)
            .frame(width: width)
            .overlay(alignment: .bottom) {
                LinearGradient(
                    colors: [.clear, .black.opacity(0.78)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 96)
                .allowsHitTesting(false)
            }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.media.displayTitle)
                        .font(.headline)
                        .lineLimit(1)
                    Text(caption)
                        .font(.footnote)
                        .opacity(0.85)
                        .lineLimit(1)
                }
                .foregroundStyle(.white)
                .padding(.leading, 14)
                .padding(.trailing, 64)
                .padding(.bottom, 14)
            }
            .overlay(alignment: .bottomTrailing) {
                Image(systemName: "play.fill")
                    .font(.subheadline)
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .glassBackground(.ultraThinMaterial, solid: .black.opacity(0.6), in: Circle())
                    .padding(.trailing, 14)
                    .padding(.bottom, 18)
            }
            .overlay(alignment: .bottom) {
                MediaProgressBar(value: progress, tint: palette.primary, height: 3)
                    .padding(.horizontal, 0)
            }
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(Rectangle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(item.media.displayTitle), \(caption)")
            .accessibilityAddTraits(.isButton)
    }

    private var progress: Double {
        item.episode.durationMs > 0 ? Double(item.episode.positionMs) / Double(item.episode.durationMs) : 0
    }

    private var caption: String {
        MediaTimeText.caption(
            kind: item.media.kind,
            number: item.episode.episodeNumber,
            season: item.episode.seasonNumber,
            remainingMs: item.remainingMs
        )
    }
}

extension View {
    /// The iPad's search field in the toolbar (⌘F lands on the Search page; this one filters the page's list).
    @ViewBuilder
    func padSearchField(_ text: Binding<String>, enabled: Bool, prompt: String) -> some View {
        if enabled {
            searchable(text: text, placement: .toolbar, prompt: prompt)
        } else {
            self
        }
    }

    /// A line under the page's title in the bar (iOS 26 and later), on the iPad.
    @ViewBuilder
    func padSubtitle(_ text: String, enabled: Bool) -> some View {
        if #available(iOS 26.0, *), enabled {
            navigationSubtitle(text)
        } else {
            self
        }
    }
}
