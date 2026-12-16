import SourceRuntime
import SwiftUI

/// A Mihon repository whose extensions run on this iPhone (board ios-ExtRepo): what is installed, what is not,
/// Install with the conversion's progress, and "Not supported on iPhone yet" rows that stay visible.
struct LocalRepositoryPage: View {
    let url: String
    /// Aniyomi (Anime) or Mihon (Manga): a repository lists the extensions of the tab it was opened from.
    var anime = false

    @Environment(AppModel.self) private var app
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss
    @State private var failure: String?
    @State private var confirmingRemoval = false
    @State private var refreshing = false

    private var hub: LocalExtensionsHub {
        app.localExtensions
    }

    var body: some View {
        ScrollView {
            if let repo = hub.repository(url) {
                VStack(spacing: 0) {
                    header(repo)
                    let mine = repo.extensions.filter { $0.isAnime == anime }
                    let installed = mine.filter { hub.installedRecord($0.pkg) != nil }
                    let others = mine.filter { hub.installedRecord($0.pkg) == nil }
                    if !installed.isEmpty {
                        SourcesSectionLabel("INSTALLED ON THIS IPHONE · \(installed.count)")
                        card(installed, repo: repo)
                    }
                    if !others.isEmpty {
                        SourcesSectionLabel("NOT INSTALLED · \(others.count)")
                        card(others, repo: repo)
                    }
                    Text("Installing checks the extension's signature, then converts it once for iPhone. "
                        + "Extensions marked not supported work on Android and on a Yorin server.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 20)
                        .padding(.top, 10)
                    Button("Remove repository", role: .destructive) { confirmingRemoval = true }
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .sourcesCard()
                        .padding(.horizontal, 16)
                        .padding(.top, 24)
                    Text("Installed extensions stay, but stop getting updates.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.top, 8)
                }
                .padding(.bottom, 32)
            }
        }
        .themedBackground()
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await refresh() }
        .alert("Couldn't install", isPresented: Binding { failure != nil } set: {
            if !$0 {
                failure = nil
            }
        }) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(failure ?? "")
        }
        .confirmationDialog("Remove this repository?", isPresented: $confirmingRemoval, titleVisibility: .visible) {
            Button("Remove repository", role: .destructive) {
                if let repo = hub.repository(url) {
                    hub.removeRepository(repo)
                }
                dismiss()
            }
        }
    }

    private func refresh() async {
        guard let repo = hub.repository(url) else { return }
        do {
            try await hub.refresh(repo)
        } catch {
            failure = error.localizedDescription
        }
    }

    private func header(_ repo: LocalRepositoryRecord) -> some View {
        VStack(spacing: 6) {
            SourceIcon(name: repo.name, size: 64)
            Text(repo.name).font(.title2.weight(.heavy)).multilineTextAlignment(.center)
            Text(repo.location).font(.footnote).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            HStack(spacing: 6) {
                badge(
                    "\(anime ? "ANIME" : "MANGA") \(repo.extensions.filter { $0.isAnime == anime }.count)",
                    tint: .blue
                )
                badge("RUNS ON THIS IPHONE", tint: .indigo, symbol: "iphone")
            }
            if repo.signingKey != nil {
                Label("Signed by the repository's key", systemImage: "checkmark.shield")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 4)
    }

    private func badge(_ text: String, tint: Color, symbol: String? = nil) -> some View {
        HStack(spacing: 3) {
            if let symbol {
                Image(systemName: symbol)
            }
            Text(text)
        }
        .font(.system(size: 10, weight: .bold))
        .tracking(0.4)
        .foregroundStyle(tint)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(tint.opacity(0.16), in: Capsule())
    }

    private func card(_ list: [LocalAvailableExtension], repo: LocalRepositoryRecord) -> some View {
        LazyVStack(spacing: 0) {
            ForEach(Array(list.enumerated()), id: \.element.id) { index, ext in
                if index > 0 {
                    SourcesDivider()
                }
                row(ext, repo: repo)
            }
        }
        .sourcesCard()
        .padding(.horizontal, 16)
    }

    private func row(_ ext: LocalAvailableExtension, repo: LocalRepositoryRecord) -> some View {
        let installed = hub.installedRecord(ext.pkg)
        let reason = ext.isSupportedLib ? hub.unsupported[ext.pkg] : "Built for an extension library this runtime doesn't run"
        return HStack(spacing: 12) {
            SourceIcon(name: ext.displayName, size: 40)
                .opacity(reason == nil ? 1 : 0.5)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(ext.displayName)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(reason == nil ? .primary : .secondary)
                    if ext.isAnime {
                        // Aniyomi: runs here too, and shows up in Anime as an add-on.
                        Text("Anime")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(palette.readableAccent(on: palette.background))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(palette.primary.opacity(0.14), in: RoundedRectangle(cornerRadius: 5))
                    }
                }
                if let reason, installed == nil {
                    Text("NOT SUPPORTED ON IPHONE YET")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(0.4)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 5))
                    Text(reason).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                } else {
                    Text(detail(ext, installed: installed)).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            trailing(ext, installed: installed, unsupported: reason != nil, repo: repo)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(minHeight: 60)
        .contextMenu {
            if installed != nil {
                Button("Uninstall", role: .destructive) {
                    Task { try? await hub.uninstall(ext.pkg) }
                }
            }
        }
    }

    private func detail(_ ext: LocalAvailableExtension, installed: LocalInstalledRecord?) -> String {
        let language = Locale.current
            .localizedString(forLanguageCode: ext.lang) ?? (ext.lang == "all" ? "Multi" : ext.lang)
        if let installed, installed.info.versionCode < ext.versionCode {
            return "\(language) · \(installed.info.versionName) → \(ext.versionName)"
        }
        return "\(language) · \(ext.versionName)"
    }

    @ViewBuilder
    private func trailing(
        _ ext: LocalAvailableExtension,
        installed: LocalInstalledRecord?,
        unsupported: Bool,
        repo: LocalRepositoryRecord
    ) -> some View {
        if hub.installing.contains(ext.pkg) {
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("Converting…").font(.caption).foregroundStyle(.secondary)
            }
        } else if let installed, installed.info.versionCode < ext.versionCode {
            pill("Update", filled: false) { install(ext, repo) }
        } else if installed != nil {
            Label("Installed", systemImage: "checkmark")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
        } else if unsupported {
            Image(systemName: "info.circle")
                .foregroundStyle(.secondary)
                .accessibilityLabel("Not supported on iPhone yet")
        } else {
            pill("Install", filled: true) { install(ext, repo) }
        }
    }

    private func pill(_ title: String, filled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(filled ? palette.onPrimary : palette.readableAccent(on: palette.background))
                .padding(.horizontal, 14)
                .frame(minHeight: 32)
                .background(filled ? palette.primary : palette.primary.opacity(0.16), in: Capsule())
        }
        .buttonStyle(.plain)
        .frame(minHeight: 44)
    }

    private func install(_ ext: LocalAvailableExtension, _ repo: LocalRepositoryRecord) {
        Task {
            do {
                try await hub.install(ext, from: repo)
            } catch {
                failure = "\(ext.displayName): \(error.localizedDescription)"
            }
        }
    }
}
