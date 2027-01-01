import MediaCore
import SwiftUI

/// What one page of a See all grid brought, and whether to ask for another.
struct SeeAllPage<Item: Sendable>: Sendable {
    var items: [Item]
    var more: Bool
}

/// The See all screen every source shares (`docs/see-all.md`): the filter bar, then posters that keep loading as the
/// last ones come into view, with skeleton, empty, error and end states.
struct SeeAllGrid<Item: Sendable, ID: Hashable, Query: Hashable, Filters: View, Cell: View>: View {
    let title: String
    /// Who didn't answer, for the error text.
    let sourceName: String
    /// A change starts the list over.
    let query: Query
    /// Whether anything "Clear filters" would clear is set.
    let hasFilters: Bool
    let emptyHint: String
    let clear: () -> Void
    let itemID: (Item) -> ID
    /// Page `page` (from 1), with `loaded` items already shown.
    let load: @MainActor (_ page: Int, _ loaded: Int) async throws -> SeeAllPage<Item>
    /// The capsules; nil for a list that has none.
    let filters: Filters?
    @ViewBuilder let cell: (Item) -> Cell

    @Environment(\.palette) private var palette
    @State private var items: [Item] = []
    @State private var page = 0
    @State private var more = true
    @State private var loading = false
    @State private var failed = false
    @State private var loadedQuery: Query?
    /// Bumped by every new query, so a late answer to an old one is dropped.
    @State private var generation = 0

    init(
        title: String,
        sourceName: String,
        query: Query,
        hasFilters: Bool = false,
        emptyHint: String = "Try another year or genre.",
        clear: @escaping () -> Void = {},
        itemID: @escaping (Item) -> ID,
        load: @escaping @MainActor (_ page: Int, _ loaded: Int) async throws -> SeeAllPage<Item>,
        filters: Filters?,
        @ViewBuilder cell: @escaping (Item) -> Cell
    ) {
        self.title = title
        self.sourceName = sourceName
        self.query = query
        self.hasFilters = hasFilters
        self.emptyHint = emptyHint
        self.clear = clear
        self.itemID = itemID
        self.load = load
        self.filters = filters
        self.cell = cell
    }

    private var columns: [GridItem] {
        [GridItem(.adaptive(minimum: 104), spacing: 12, alignment: .top)]
    }

    var body: some View {
        ScrollView {
            if items.isEmpty, failed {
                state(
                    icon: "exclamationmark.icloud",
                    title: "Couldn't load \(title)",
                    detail: "\(sourceName) didn't answer. Check your connection and try again.",
                    action: "Retry",
                    perform: retry
                )
            } else if items.isEmpty, !loading, !more {
                state(
                    icon: "line.3.horizontal.decrease",
                    title: "No titles match these filters",
                    detail: hasFilters ? emptyHint : "There's nothing in this list.",
                    action: hasFilters ? "Clear filters" : nil,
                    perform: clear
                )
            } else {
                grid
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if let filters {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) { filters }
                        .padding(.horizontal, 16)
                }
                .padding(.top, 8)
                .padding(.bottom, 10)
                .background(.bar)
                .overlay(alignment: .bottom) { Divider() }
                .accessibilityIdentifier("discover.filters")
            }
        }
        .themedBackground()
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: query) {
            if loadedQuery != query {
                reload()
            }
        }
        .accessibilityIdentifier("discover.grid")
    }

    private var grid: some View {
        VStack(spacing: 0) {
            LazyVGrid(columns: columns, spacing: 16) {
                ForEach(items.map { Entry(id: itemID($0), item: $0) }) { entry in
                    cell(entry.item)
                        .onAppear {
                            if let last = items.last, entry.id == itemID(last) {
                                loadMore()
                            }
                        }
                }
                if loading || (items.isEmpty && more) {
                    ForEach(0 ..< (items.isEmpty ? 12 : 3), id: \.self) { _ in
                        skeleton
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            if failed {
                HStack {
                    Text("Couldn't load \(title)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Retry", action: retry)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(palette.primary)
                }
                .padding(.horizontal, 16)
                .padding(.top, 20)
            } else if !more, !loading, !items.isEmpty {
                HStack(spacing: 12) {
                    line
                    Text("End of the list · \(items.count) \(items.count == 1 ? "title" : "titles")")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize()
                    line
                }
                .padding(.horizontal, 16)
                .padding(.top, 26)
            }
        }
        .padding(.bottom, 24)
    }

    private struct Entry: Identifiable {
        let id: ID
        let item: Item
    }

    private var line: some View {
        Rectangle().fill(Color(uiColor: .separator)).frame(height: 1)
    }

    private var skeleton: some View {
        VStack(alignment: .leading, spacing: 6) {
            SkeletonShape(cornerRadius: 8).aspectRatio(2 / 3, contentMode: .fit)
            SkeletonShape(cornerRadius: 4).frame(height: 10).padding(.trailing, 22)
            SkeletonShape(cornerRadius: 4).frame(height: 9).padding(.trailing, 55)
        }
        .accessibilityHidden(true)
    }

    private func state(
        icon: String,
        title: String,
        detail: String,
        action: String?,
        perform: @escaping () -> Void
    ) -> some View {
        VStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(title)
                .font(.title3.weight(.bold))
                .padding(.top, 6)
            Text(detail)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if let action {
                Button(action: perform) {
                    Text(action)
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(palette.onPrimary)
                        .padding(.horizontal, 22)
                        .padding(.vertical, 12)
                        .frame(minHeight: 44)
                        .background(Capsule().fill(palette.primary))
                }
                .buttonStyle(.plain)
                .padding(.top, 14)
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 40)
        .padding(.top, 150)
    }

    private func reload() {
        generation += 1
        loadedQuery = query
        items = []
        page = 0
        more = true
        loading = false
        failed = false
        loadMore()
    }

    private func retry() {
        failed = false
        loadMore()
    }

    /// Not tied to the view's task: a page asked for before a poster was opened still arrives.
    private func loadMore() {
        guard more, !loading, !failed else { return }
        loading = true
        let asked = generation
        let next = page + 1
        let loaded = items.count
        Task {
            do {
                let result = try await load(next, loaded)
                guard asked == generation else { return }
                let fresh = SeeAll.fresh(result.items, after: items, id: itemID)
                items += fresh
                page = next
                // A page of nothing new would never bring another into view.
                more = result.more && !fresh.isEmpty
            } catch {
                guard asked == generation else { return }
                failed = true
            }
            loading = false
        }
    }
}

// MARK: Filter capsules

/// A filter capsule that opens a menu. A set filter is filled; the sort capsule stays tinted.
struct SeeAllMenu<Content: View>: View {
    let title: String
    let filled: Bool
    let tinted: Bool
    @ViewBuilder let content: () -> Content

    @Environment(\.palette) private var palette

    init(title: String, filled: Bool = false, tinted: Bool = false, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.filled = filled
        self.tinted = tinted
        self.content = content
    }

    var body: some View {
        Menu {
            content()
        } label: {
            HStack(spacing: 4) {
                Text(title)
                Image(systemName: "chevron.down").font(.caption2.weight(.bold))
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(filled ? palette.onPrimary : (tinted ? palette.primary : Color.primary))
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Capsule().fill(filled ? palette.primary
                    : (tinted ? palette.primary.opacity(0.14) : Color.primary.opacity(0.07))))
        }
        .menuOrder(.fixed)
    }
}

/// One choice in a capsule's menu, with a checkmark when it's the current one.
struct SeeAllChoice: View {
    let title: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            if selected {
                Label(title, systemImage: "checkmark")
            } else {
                Text(title)
            }
        }
    }
}

/// The round × before the capsules, once a filter is set.
struct SeeAllClearButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.footnote.weight(.bold))
                .foregroundStyle(.primary)
                .frame(width: 34, height: 34)
                .background(Circle().fill(Color.primary.opacity(0.07)))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Clear filters")
    }
}

/// The Year capsule: Any, the decades where the source takes them, then single years.
struct SeeAllYearMenu: View {
    let year: Int?
    var decade: Int?
    var decades = false
    /// A year, a decade, or neither for Any.
    let pick: (_ year: Int?, _ decade: Int?) -> Void

    var body: some View {
        let menu = SeeAll.yearMenu(currentYear: Calendar(identifier: .gregorian).component(.year, from: Date()))
        SeeAllMenu(
            title: year.map(String.init) ?? decade.map { "\($0)s" } ?? "Year",
            filled: year != nil || decade != nil
        ) {
            SeeAllChoice(title: "Any", selected: year == nil && decade == nil) { pick(nil, nil) }
            if decades {
                ForEach(menu.decades, id: \.self) { value in
                    SeeAllChoice(title: "\(value)s", selected: decade == value) { pick(nil, value) }
                }
                Divider()
            }
            ForEach(menu.years, id: \.self) { value in
                SeeAllChoice(title: String(value), selected: year == value) { pick(value, nil) }
            }
        }
    }
}
