import MangaCore
import MangaData
import SwiftUI

/// "Update errors": the titles the last library update could not refresh, each with its source and why, and a
/// Retry (or Migrate for a title its source no longer has). Reached from the library banner and the update menu.
struct UpdateErrorsView: View {
    @Environment(AppModel.self) private var app
    @Environment(AppPreferences.self) private var preferences
    @Environment(\.navigate) private var navigate
    @Environment(\.palette) private var palette
    @State private var retryingAll = false

    var body: some View {
        let errors = app.updateErrors
        Group {
            if errors.failures.isEmpty {
                empty(errors)
            } else {
                list(errors)
            }
        }
        .themedBackground()
        .navigationTitle("Update errors")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            if !errors.failures.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Retry all") {
                        retryingAll = true
                        Task {
                            await errors.retryAll(app: app, preferences: preferences)
                            retryingAll = false
                        }
                    }
                    .disabled(retryingAll)
                    .accessibilityIdentifier("update-errors-retry-all")
                }
            }
        }
        .task {
            await errors.prune(app: app)
            errors.markSeen()
        }
    }

    private func list(_ errors: UpdateErrors) -> some View {
        List {
            header(errors)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 4, trailing: 16))
            Section {
                ForEach(errors.failures) { failure in
                    row(failure, retrying: errors.retrying.contains(failure.id), errors: errors)
                }
            } footer: {
                Text("Not found on its source? Open the title and use Migrate to move it to another source.")
            }
            .themedRows()
        }
        .listStyle(.insetGrouped)
        .readableContentWidth()
        .scrollContentBackground(.hidden)
    }

    private func header(_ errors: UpdateErrors) -> some View {
        let last = UpdateErrorsText.lastUpdate(errors.finishedAt)
        return Text([UpdateErrorsText.headline(count: errors.count), last].compactMap(\.self)
            .joined(separator: " \u{B7} "))
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .accessibilityAddTraits(.isHeader)
    }

    private func row(_ failure: UpdateFailure, retrying: Bool, errors: UpdateErrors) -> some View {
        HStack(spacing: 12) {
            CoverImage(
                url: failure.coverURL,
                referer: failure.kind == .manga ? app.referer(sourceID: failure.sourceID) : nil,
                cornerRadius: 6
            )
            .frame(width: 48)
            .coverFrame(cornerRadius: 6)
            VStack(alignment: .leading, spacing: 2) {
                Text(failure.title).font(.headline).lineLimit(2)
                Text(failure.sourceName).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Image(systemName: UpdateErrorsText.systemImage(failure.reason)).imageScale(.small)
                    Text(UpdateErrorsText.reason(failure)).lineLimit(2)
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if retrying {
                ProgressView().frame(width: 64, height: 44)
            } else {
                Button {
                    act(on: failure, errors: errors)
                } label: {
                    Text(actionTitle(failure))
                        .font(.body.weight(.semibold))
                        .foregroundStyle(palette.readableAccent(on: palette.surface))
                        .padding(.horizontal, 14)
                        .frame(minWidth: 44, minHeight: 44)
                        .background(palette.primary.opacity(0.16), in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(failure.title), \(failure.sourceName), \(UpdateErrorsText.reason(failure))")
        .accessibilityAction(named: actionTitle(failure)) { act(on: failure, errors: errors) }
    }

    private func actionTitle(_ failure: UpdateFailure) -> LocalizedStringKey {
        failure.reason.offersMigrate ? (failure.kind == .manga ? "Migrate" : "Open") : "Retry"
    }

    private func act(on failure: UpdateFailure, errors: UpdateErrors) {
        guard failure.reason.offersMigrate else {
            Task { await errors.retry(failure, app: app, preferences: preferences) }
            return
        }
        switch failure.kind {
        case .manga: navigate(.migrateManga(id: failure.titleID))
        case .novel: navigate(.novel(id: failure.titleID))
        case .media:
            Task {
                if let media = try? await app.database.media(id: failure.titleID) {
                    navigate(.mediaDetail(MediaTarget(
                        sourceID: media.sourceID,
                        url: media.url,
                        title: media.title,
                        coverURL: media.thumbnailURL,
                        kind: media.kind
                    )))
                }
            }
        }
    }

    private func empty(_ errors: UpdateErrors) -> some View {
        VStack(spacing: 10) {
            Image(systemName: "checkmark.circle")
                .font(.system(size: 52, weight: .light))
                .foregroundStyle(palette.readableAccent(on: palette.background))
                .accessibilityHidden(true)
            Text("No errors in the last update").font(.title3.weight(.bold))
            Text(emptyDescription(errors)).font(.subheadline).foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func emptyDescription(_ errors: UpdateErrors) -> String {
        if let last = UpdateErrorsText.lastUpdate(errors.finishedAt) {
            return String(localized: "Every title updated. \(last).")
        }
        return String(localized: "Every title updated.")
    }
}

/// The library's "N couldn't update · View" banner, shown after an update with failures until the screen has been
/// opened (or the next update starts).
private struct UpdateErrorsBanner: ViewModifier {
    @Environment(AppModel.self) private var app
    @Environment(\.navigate) private var navigate
    @Environment(\.palette) private var palette

    func body(content: Content) -> some View {
        let errors = app.updateErrors
        content.safeAreaInset(edge: .bottom, spacing: 0) {
            if errors.showsBanner {
                HStack(spacing: 12) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    Text(UpdateErrorsText.banner(count: errors.count))
                        .font(.headline)
                    Spacer(minLength: 8)
                    Button {
                        errors.markSeen()
                        navigate(.updateErrors)
                    } label: {
                        Text("View")
                            .font(.headline)
                            .foregroundStyle(palette.onPrimary)
                            .padding(.horizontal, 20)
                            .frame(minHeight: 44)
                            .background(palette.primary, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("update-errors-view")
                }
                .padding(.leading, 16)
                .padding(.trailing, 6)
                .padding(.vertical, 6)
                .background(.regularMaterial, in: Capsule())
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
                .accessibilityElement(children: .combine)
                .accessibilityLabel(UpdateErrorsText.banner(count: errors.count))
                .accessibilityAddTraits(.isButton)
            }
        }
    }
}

extension View {
    /// The "N couldn't update · View" banner of the library screens.
    func updateErrorsBanner() -> some View {
        modifier(UpdateErrorsBanner())
    }
}
