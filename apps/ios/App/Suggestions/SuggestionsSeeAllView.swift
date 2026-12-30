import MediaCore
import SwiftUI

/// See all (board `i-iphone-sugg-seeall`): opens on the row it was tapped from. From <source> is a grid, Recommended
/// is grouped: best matches (found by more than one site), then one shelf per provider.
struct SuggestionsSeeAllView: View {
    let context: SuggestionsContext
    @State var row: SuggestionsRow

    @Environment(AppModel.self) private var app
    @Environment(\.navigate) private var navigate
    @State private var model = SuggestionsModel()
    @State private var chosen: RecommendedCard?
    @State private var opening: String?

    init(context: SuggestionsContext, row: SuggestionsRow) {
        self.context = context
        _row = State(initialValue: row)
    }

    private var backend: SuggestionsBackend {
        #if DEBUG
            if let canned = SuggestionsDebugSeed.backend(for: context) {
                return canned
            }
        #endif
        return context.mode == .manga ? SuggestionsBackend.manga(context, app: app) : SuggestionsBackend.anime(
            context,
            app: app
        )
    }

    private let columns = [GridItem(.adaptive(minimum: 104, maximum: 130), spacing: 10, alignment: .top)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if context.searchesSource {
                    Picker("Row", selection: $row) {
                        Text("Recommended").tag(SuggestionsRow.recommended)
                        Text("From \(context.sourceName)").tag(SuggestionsRow.source)
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 16)
                }
                switch row {
                case .recommended: recommended
                case .source: source
                }
            }
            .padding(.vertical, 8)
        }
        .navigationTitle("Suggestions")
        .navigationBarTitleDisplayMode(.large)
        .themedBackground()
        .task(id: row) { await load() }
        .sheet(item: $chosen) { card in
            SuggestionSheet(card: card, context: context)
                .presentationDetents([.height(470)])
                .presentationDragIndicator(.visible)
        }
    }

    private func load() async {
        switch row {
        case .source: await model.loadSource(context, backend: backend)
        case .recommended: await model.loadRecommended(context, backend: backend)
        }
    }

    // MARK: From <source>

    @ViewBuilder
    private var source: some View {
        switch model.source {
        case .idle, .loading:
            SuggestionsSkeleton()
        case let .loaded(cards):
            LazyVGrid(columns: columns, spacing: 16) {
                ForEach(cards) { card in
                    SuggestionCard(
                        title: card.title,
                        cover: card.cover,
                        referer: app.referer(sourceID: context.sourceID),
                        inLibrary: model.isInLibrary(card),
                        busy: opening == card.url,
                        width: 104
                    )
                    .onTapGesture {
                        Haptics.play(.press)
                        opening = card.url
                        Task {
                            defer { opening = nil }
                            if let route = await SuggestionsActions.route(for: card, context: context, app: app) {
                                navigate(route)
                            }
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isButton)
                }
            }
            .padding(.horizontal, 20)
        case .empty:
            SuggestionsMessage("Nothing similar on \(context.sourceName)")
        case .failed:
            SuggestionsRetryLine("Couldn't search \(context.sourceName)") {
                Task { await model.loadSource(context, backend: backend, force: true) }
            }
        }
    }

    // MARK: Recommended

    @ViewBuilder
    private var recommended: some View {
        switch model.recommended {
        case .idle, .loading:
            SuggestionsSkeleton()
        case let .loaded(cards):
            let best = cards.filter { $0.providers.count > 1 }
            if !best.isEmpty {
                shelf("Best matches", "Found by more than one site", best)
            }
            ForEach(Suggestions.Provider.allCases.filter { cards.contains(providers: $0) }, id: \.self) { provider in
                shelf(provider.displayName, Self.caption(provider), cards.filter { $0.providers.contains(provider) })
            }
            retryNotes
        case .empty:
            SuggestionsMessage("No recommendations yet")
        case .failed:
            retryNotes
        }
    }

    private func shelf(_ title: String, _ caption: String, _ cards: [RecommendedCard]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 17, weight: .semibold))
                Text(caption).font(.caption).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 20)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 10) {
                    ForEach(cards) { card in
                        SuggestionCard(
                            title: card.title,
                            cover: card.cover,
                            referer: nil,
                            inLibrary: model.isInLibrary(card),
                            marks: card.providers.map(\.mark).joined(separator: " · "),
                            width: 104
                        )
                        .onTapGesture {
                            Haptics.play(.press)
                            chosen = card
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityAddTraits(.isButton)
                    }
                }
                .padding(.horizontal, 20)
            }
        }
    }

    private var retryNotes: some View {
        VStack(spacing: 8) {
            ForEach(model.failedProviders, id: \.self) { provider in
                SuggestionsRetryLine("\(provider.displayName) didn't answer") {
                    Task { await model.loadRecommended(context, backend: backend, force: true) }
                }
            }
        }
    }

    private static func caption(_ provider: Suggestions.Provider) -> String {
        switch provider {
        case .anilist: "By rating"
        case .mangaupdates: "Community and similar titles"
        case .myanimelist: "Recommended by readers"
        }
    }
}

private extension [RecommendedCard] {
    func contains(providers provider: Suggestions.Provider) -> Bool {
        contains { $0.providers.contains(provider) }
    }
}
