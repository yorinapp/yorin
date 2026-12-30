import MediaCore
import SwiftUI

/// A recommendation's sheet (board `i-iphone-sugg-sheet`): Open in the series' source, Search all sources, and the
/// providers' own pages. The last choice is remembered per mode and leads next time.
struct SuggestionSheet: View {
    let card: RecommendedCard
    let context: SuggestionsContext

    @Environment(AppModel.self) private var app
    @Environment(AppPreferences.self) private var preferences
    @Environment(\.navigate) private var navigate
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @AppStorage private var last: String
    @State private var working: Action?

    enum Action: String {
        case openInSource
        case searchAll
    }

    init(card: RecommendedCard, context: SuggestionsContext) {
        self.card = card
        self.context = context
        _last = AppStorage(wrappedValue: Action.openInSource.rawValue, SuggestionsSettings.lastActionKey(context.mode))
    }

    private var primary: Action {
        Action(rawValue: last) ?? .openInSource
    }

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                SuggestionCover(url: card.cover, referer: nil)
                    .frame(width: 56, height: 80)
                VStack(alignment: .leading, spacing: 2) {
                    Text(card.title).font(.system(size: 18, weight: .bold)).lineLimit(2)
                    Text("Recommended by \(Self.list(card.providers.map(\.displayName)))")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(.top, 14)
            actionRow(primary, prominent: true)
            actionRow(primary == .openInSource ? .searchAll : .openInSource, prominent: false)
            HStack(spacing: 8) {
                ForEach(card.providers, id: \.self) { provider in
                    if let id = card.providerID(provider),
                       let url = SuggestionsActions.providerURL(provider, id: id, mode: context.mode) {
                        Button {
                            openURL(url)
                        } label: {
                            Label(
                                provider == .myanimelist ? "MAL" : provider.displayName,
                                systemImage: "arrow.up.right.square"
                            )
                            .font(.system(size: 13, weight: .medium))
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(
                                Color.primary.opacity(0.08),
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("View on \(provider.displayName)")
                    }
                }
            }
            Text("Your choice is remembered for \(context.mode.label)")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 20)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private func actionRow(_ action: Action, prominent: Bool) -> some View {
        Button {
            run(action)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: action == .openInSource ? "arrow.up.right.circle.fill" : "magnifyingglass")
                    .font(.title3)
                VStack(alignment: .leading, spacing: 1) {
                    Text(action == .openInSource ? "Open in \(context.sourceName)" : "Search all sources")
                        .font(.system(size: 16, weight: .semibold))
                    Text(action == .openInSource ? "This series' source" : "Opens the best match, or the results")
                        .font(.caption)
                        .opacity(0.75)
                }
                Spacer()
                if working == action {
                    ProgressView().tint(prominent ? .white : nil)
                } else {
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).opacity(0.7)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .foregroundStyle(prominent ? Color.white : Color.primary)
            .background(
                prominent ? Color.accentColor : Color.primary.opacity(0.08),
                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
            )
        }
        .buttonStyle(.plain)
        .disabled(working != nil)
        .accessibilityIdentifier("suggestion.\(action.rawValue)")
    }

    private func run(_ action: Action) {
        Haptics.play(.press)
        last = action.rawValue
        working = action
        Task {
            let route: Route? = switch action {
            case .openInSource: await SuggestionsActions.openInSource(card, context: context, app: app)
            case .searchAll: await SuggestionsActions.searchAll(
                    card,
                    context: context,
                    app: app,
                    preferences: preferences
                )
            }
            working = nil
            dismiss()
            if let route {
                navigate(route)
            }
        }
    }

    /// "A, B and C".
    static func list(_ names: [String]) -> String {
        switch names.count {
        case 0: ""
        case 1: names[0]
        default: names.dropLast().joined(separator: ", ") + " and " + names[names.count - 1]
        }
    }
}
