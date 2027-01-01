import MangaData
import MediaCore
import SwiftUI

/// The series page's Suggestions section: a collapsible header over two rows, From <source> and Recommended
/// (`docs/suggestions.md`, boards `i-iphone-sugg-*`). Nothing is loaded until it is expanded and on screen.
struct SuggestionsSection: View {
    let context: SuggestionsContext
    /// In a `List` the section is one full-width row on the page background.
    var inList = true
    /// Shown here when the series page is the iPad's, inside the side panel.
    var model: SuggestionsModel?

    @Environment(AppModel.self) private var app
    @Environment(\.navigate) private var navigate
    @AppStorage(SuggestionsSettings.enabledKey) private var enabled = true
    @AppStorage(SuggestionsSettings.expandedKey) private var expanded = true
    @AppStorage(SuggestionsSettings.fromSourceKey) private var showFromSource = true
    @AppStorage(SuggestionsSettings.recommendedKey) private var showRecommended = true
    @State private var ownModel = SuggestionsModel()
    @State private var onScreen = false
    @State private var opening: String?
    @State private var chosen: RecommendedCard?

    private var suggestions: SuggestionsModel {
        model ?? ownModel
    }

    /// The source row needs a source that can search: not a local file.
    private var fromSourceOn: Bool {
        showFromSource && context.searchesSource
    }

    private var visible: Bool {
        SuggestionsSettings.isVisible(enabled: enabled, fromSource: fromSourceOn, recommended: showRecommended)
    }

    /// What the loading task waits on: nothing until the section is open and on screen.
    private struct LoadKey: Hashable {
        var context: SuggestionsContext?
        var source: Bool
        var recommended: Bool
    }

    private var loadKey: LoadKey {
        let open = visible && expanded && onScreen
        return LoadKey(context: open ? context : nil, source: fromSourceOn, recommended: showRecommended)
    }

    var body: some View {
        if visible {
            content
                .modifier(SuggestionsListRow(inList: inList))
        }
    }

    private var content: some View {
        VStack(spacing: 0) {
            header
            if expanded {
                VStack(alignment: .leading, spacing: 16) {
                    if fromSourceOn {
                        sourceRow
                    }
                    if showRecommended {
                        recommendedRow
                    }
                }
                .padding(.bottom, 8)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .onAppear { onScreen = true }
        .onDisappear { onScreen = false }
        .task(id: loadKey) {
            guard loadKey.context != nil else { return }
            await loadRows()
        }
        #if DEBUG
        .onChange(of: suggestions.recommended) { _, phase in
            if SuggestionsDebugSeed.opensSheet, case let .loaded(cards) = phase {
                chosen = cards.first
            }
        }
        #endif
        .sheet(item: $chosen) { card in
            SuggestionSheet(card: card, context: context)
                .presentationDetents([.height(470)])
                .presentationDragIndicator(.visible)
        }
    }

    private func backend() -> SuggestionsBackend {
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

    private func loadRows() async {
        let backend = backend()
        await withTaskGroup(of: Void.self) { group in
            if fromSourceOn {
                group.addTask { await suggestions.loadSource(context, backend: backend) }
            }
            if showRecommended {
                group.addTask { await suggestions.loadRecommended(context, backend: backend) }
            }
        }
    }

    // MARK: Header

    private var header: some View {
        Button {
            Haptics.play(.toggle)
            Motion.animate { expanded.toggle() }
        } label: {
            HStack {
                Text("Suggestions")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(.primary)
                Spacer()
                Image(systemName: "chevron.down")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(expanded ? 0 : -90))
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Suggestions")
        .accessibilityValue(expanded ? "Expanded" : "Collapsed")
        .accessibilityHint(expanded ? "Hides the suggestions" : "Shows similar titles")
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("suggestions")
    }

    // MARK: From <source>

    private var sourceTitle: String {
        "From \(context.sourceName)"
    }

    private var sourceRow: some View {
        VStack(alignment: .leading, spacing: 0) {
            let phase = suggestions.source
            SuggestionsRowHeader(
                title: sourceTitle,
                subtitle: phase == .loading ? "Searching this source…" : phase
                    .hasItems ? "Similar titles on this source" : nil,
                seeAll: phase.hasItems ? { navigate(.suggestionsSeeAll(context, .source)) } : nil
            )
            switch phase {
            case .idle, .loading:
                SuggestionsSkeleton()
            case let .loaded(cards):
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 10) {
                        ForEach(cards) { card in
                            sourceCard(card)
                        }
                    }
                    .padding(.horizontal, 20)
                }
            case .empty:
                SuggestionsMessage("Nothing similar on \(context.sourceName)")
            case .failed:
                SuggestionsRetryLine("Couldn't search \(context.sourceName)") {
                    Task { await suggestions.loadSource(context, backend: backend(), force: true) }
                }
            }
        }
    }

    private func sourceCard(_ card: SourceCard) -> some View {
        SuggestionCard(
            title: card.title,
            cover: card.cover,
            referer: app.referer(sourceID: context.sourceID),
            inLibrary: suggestions.isInLibrary(card),
            busy: opening == card.url
        )
        .onTapGesture {
            Haptics.play(.press)
            openFromSource(card)
        }
        .contextMenu {
            if !suggestions.isInLibrary(card) {
                Button("Add to library", systemImage: "plus") { addFromSource(card) }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Opens this title")
    }

    private func openFromSource(_ card: SourceCard) {
        opening = card.url
        Task {
            defer { opening = nil }
            if let route = await SuggestionsActions.route(for: card, context: context, app: app) {
                navigate(route)
            }
        }
    }

    private func addFromSource(_ card: SourceCard) {
        Task {
            if await SuggestionsActions.addToLibrary(card, context: context, app: app) {
                Haptics.play(.success)
                suggestions.markAdded(url: card.url)
            }
        }
    }

    // MARK: Recommended

    private var recommendedSubtitle: String {
        let all: [Suggestions.Provider] = context.mode == .manga ? [.anilist, .mangaupdates, .myanimelist] : [
            .anilist,
            .myanimelist,
        ]
        return all.filter { !suggestions.failedProviders.contains($0) }.map(\.displayName).joined(separator: ", ")
    }

    private var recommendedRow: some View {
        VStack(alignment: .leading, spacing: 0) {
            let phase = suggestions.recommended
            SuggestionsRowHeader(
                title: "Recommended",
                subtitle: phase.hasItems ? recommendedSubtitle : nil,
                seeAll: phase.hasItems ? { navigate(.suggestionsSeeAll(context, .recommended)) } : nil
            )
            switch phase {
            case .idle, .loading:
                SuggestionsSkeleton()
            case let .loaded(cards):
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 10) {
                        ForEach(cards.prefix(Suggestions.rowCap)) { card in
                            SuggestionCard(
                                title: card.title,
                                cover: card.cover,
                                referer: nil,
                                inLibrary: suggestions.isInLibrary(card),
                                marks: card.providers.map(\.mark).joined(separator: " · ")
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
                failureNotes
            case .empty:
                SuggestionsMessage("No recommendations yet")
            case .failed:
                failureNotes
            }
        }
    }

    private var failureNotes: some View {
        ForEach(suggestions.failedProviders, id: \.self) { provider in
            SuggestionsRetryLine("\(provider.displayName) didn't answer", padded: true) {
                Task { await suggestions.loadRecommended(context, backend: backend(), force: true) }
            }
        }
    }
}

private extension SuggestionsPhase {
    var hasItems: Bool {
        if case .loaded = self {
            true
        } else {
            false
        }
    }
}

/// A full-width row on the page background.
private struct SuggestionsListRow: ViewModifier {
    let inList: Bool

    func body(content: Content) -> some View {
        if inList {
            content
                // The inset-grouped list keeps a 16 pt margin; the section runs edge to edge, as the boards.
                .listRowInsets(EdgeInsets(top: 0, leading: -16, bottom: 0, trailing: -16))
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
        } else {
            content
        }
    }
}

// MARK: Pieces

/// The series menu's Suggestions or Recommendations: opens that row's full page. Empty when the row is off.
struct SuggestionsMenuItem: View {
    let context: SuggestionsContext
    let row: SuggestionsRow
    let navigate: (Route) -> Void

    @AppStorage(SuggestionsSettings.enabledKey) private var enabled = true
    @AppStorage(SuggestionsSettings.fromSourceKey) private var showFromSource = true
    @AppStorage(SuggestionsSettings.recommendedKey) private var showRecommended = true

    var body: some View {
        let rows = SuggestionsSettings.menuRows(
            enabled: enabled,
            fromSource: showFromSource && context.searchesSource,
            recommended: showRecommended
        )
        if rows.contains(row) {
            Button(row.pageTitle, systemImage: row == .source ? "square.grid.2x2" : "sparkles") {
                navigate(.suggestionsSeeAll(context, row))
            }
        }
    }
}

/// "From <source>" or "Recommended", a line under it, and See all.
struct SuggestionsRowHeader: View {
    let title: String
    var subtitle: String?
    var seeAll: (() -> Void)?

    var body: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 16, weight: .semibold))
                if let subtitle {
                    Text(subtitle).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if let seeAll {
                Button(action: seeAll) {
                    HStack(spacing: 2) {
                        Text("See all")
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                    }
                    .font(.subheadline)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.accentColor)
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 8)
        .accessibilityElement(children: .contain)
    }
}

/// One cover with its title: the In library mark on the cover and, in Recommended, the providers underneath.
struct SuggestionCard: View {
    let title: String
    let cover: String?
    let referer: String?
    var inLibrary = false
    var marks: String?
    var busy = false
    var width: CGFloat = 84

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            SuggestionCover(url: cover, referer: referer)
                .frame(width: width, height: width * 118 / 84)
                .overlay(alignment: .topLeading) {
                    if inLibrary {
                        Text("In library")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .padding(6)
                    }
                }
                .overlay {
                    if busy {
                        ProgressView().padding(8).background(.ultraThinMaterial, in: Circle())
                    }
                }
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .lineSpacing(0)
                .lineLimit(2, reservesSpace: true)
                .multilineTextAlignment(.leading)
                .foregroundStyle(.primary)
            if let marks {
                Text(marks)
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(0.2)
                    .foregroundStyle(Color.accentColor)
            }
        }
        .frame(width: width, alignment: .leading)
        .contentShape(Rectangle())
    }
}

/// A cover that fades in over its placeholder once loaded.
struct SuggestionCover: View {
    let url: String?
    let referer: String?

    @State private var image: UIImage?

    var body: some View {
        Color.primary.opacity(0.1)
            .overlay {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .transition(.opacity)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .task(id: url) {
                guard let url else { return }
                if let cached = await ImageLoader.shared.cachedImage(for: url) {
                    image = cached
                    return
                }
                if let loaded = try? await ImageLoader.shared.image(for: url, referer: referer, guarded: false) {
                    withAnimation(.easeOut(duration: 0.25)) { image = loaded }
                }
            }
    }
}

/// A row of grey cards while a row loads: never a spinner.
struct SuggestionsSkeleton: View {
    @State private var pulse = false

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 10) {
                ForEach(0 ..< 4, id: \.self) { _ in
                    VStack(alignment: .leading, spacing: 6) {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .frame(width: 92, height: 132)
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .frame(width: 70, height: 10)
                    }
                    .foregroundStyle(Color.primary.opacity(pulse ? 0.14 : 0.08))
                }
            }
            .padding(.horizontal, 20)
        }
        .scrollDisabled(true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading suggestions")
        .onAppear {
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { pulse = true }
        }
    }
}

struct SuggestionsMessage: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 20)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// One line saying something didn't answer, with Retry.
struct SuggestionsRetryLine: View {
    let text: String
    var padded = false
    let retry: () -> Void

    init(_ text: String, padded: Bool = false, retry: @escaping () -> Void) {
        self.text = text
        self.padded = padded
        self.retry = retry
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.circle").foregroundStyle(.secondary)
            Text(text).foregroundStyle(.secondary)
            Spacer()
            Button("Retry", action: retry)
                .font(.footnote.weight(.semibold))
                .buttonStyle(.borderless)
        }
        .font(.footnote)
        .padding(.horizontal, 20)
        .padding(.top, padded ? 10 : 0)
        .accessibilityElement(children: .combine)
        .accessibilityAction(named: "Retry", retry)
    }
}
