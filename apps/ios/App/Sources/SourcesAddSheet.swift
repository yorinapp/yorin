// swiftlint:disable file_length type_body_length function_body_length line_length cyclomatic_complexity
import AixRuntime
import ExtensionRuntime
import MangaCore
import MediaCore
import MediaRuntime
import NovelRuntime
import SourceRuntime
import SwiftUI

/// "Add": one box for everything. A pasted link is detected (`SourceLinks.detectLink`) and gets the one step it
/// needs: a repo shows a preview and a pick list (Add repo and install N), an add-on its catalogs, a server its
/// sign-in. The page that opened it reads again when it closes.
struct SourcesAddSheet: View {
    var initialLink = ""
    var onChanged: () -> Void = {}

    private enum Stage {
        case input
        case detecting
        case repo(RepoPreview)
        case addon(StremioAddonPreview)
        case server(ServerPreview)
        /// One Sora module (docs/sources-everywhere.md, step 2).
        case sora(SoraPreview)
        /// A Hayase manifest: its torrent, subtitle and web-seed extensions.
        case hayase(HayasePreview)
        /// Paperback, Mana, Suwatte, Seanime or IReader JS (docs/sources-everywhere.md, step 3 and 5).
        case shim(ShimPreview)
        case message(String)
        /// The repository couldn't be read: Try again or Edit link.
        case failed(String)
        /// A Mihon or Aniyomi link while extensions on this iPhone are off: the switch is needed.
        case needsExtensions(String)
    }

    private struct RepoPreview {
        let kind: SourceLinkKind
        let url: URL
        let name: String
        /// Checked by hash (true), not checked (false), or not applicable (nil).
        let signed: Bool?
        let items: [AvailableItem]
        let plugins: [NuvioRepositoryPreview]
        /// Other repositories of the same address that exist too; adding the repository adds them.
        var siblings: [Sibling] = []
        /// A Mihon or Aniyomi repository that runs on this iPhone, added with the same link.
        var localLink: String?
    }

    /// A repository found beside the one pasted (its other index files), with how many sources it lists.
    private struct Sibling {
        let kind: SourceLinkKind
        let url: URL
        let count: Int

        var message: String {
            let noun = switch kind {
            case .mediaRepo: "anime and movie"
            case .novelRepo: "book"
            default: "manga"
            }
            return "This repository also has \(count) \(noun) source\(count == 1 ? "" : "s")"
        }
    }

    private struct SoraPreview {
        let module: SoraModule
        let json: Data
        let address: URL
    }

    private struct HayasePreview {
        let manifest: HayaseManifest
        /// The extensions Yorin can run (not Usenet or code-less ones).
        var runnable: [HayaseEntry] {
            manifest.entries.filter(\.supported)
        }
    }

    private struct ServerPreview {
        let kind: SourceLinkKind
        let url: URL
        let name: String
    }

    @Environment(AppModel.self) private var app
    @Environment(AppPreferences.self) private var preferences
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    @State private var link = ""
    @State private var stage = Stage.input
    @State private var ticked: Set<String> = []
    /// Rows installed from an already added repository that doesn't use the install queue.
    @State private var got: Set<String> = []
    @State private var getting: Set<String> = []
    @State private var search = ""
    @Environment(\.horizontalSizeClass) private var sizeClass
    @FocusState private var editingLink: Bool
    @State private var working = false
    @State private var error: String?
    @State private var showInDiscover = true
    @State private var user = ""
    @State private var password = ""
    @State private var addingBookServer = false
    @State private var model = SourcesPageModel()
    /// A connected Yorin server that can take the pasted Mihon or CloudStream repository (`YorinServerHub.offer`).
    @State private var yorinOffer: YorinServerHub.RepoOffer?
    @State private var yorinAdded = false
    @State private var yorinAdding = false
    /// The pasted CloudStream repository's name and extensions, shown on the offer card.
    @State private var yorinPreview: YorinServerHub.RepoPreview?
    private var queue = SourceInstallQueue.shared
    /// Opens a Yorin server's page (where its CloudStream extensions are installed); the sheet closes first.
    private let openServer: ((Int64) -> Void)?
    private let openRepo: ((Int64, String) -> Void)?

    init(
        initialLink: String = "",
        onChanged: @escaping () -> Void = {},
        openServer: ((Int64) -> Void)? = nil,
        openRepo: ((Int64, String) -> Void)? = nil
    ) {
        self.openRepo = openRepo
        self.initialLink = initialLink
        self.onChanged = onChanged
        self.openServer = openServer
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if let content = pickContent, wide {
                        columns(content)
                    } else {
                        field
                        stageView
                    }
                    if let yorinOffer {
                        yorinOfferCard(yorinOffer)
                    }
                    if let error {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote)
                            .foregroundStyle(.orange)
                            .padding(.horizontal, 20)
                            .padding(.top, 12)
                    }
                }
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.interactively)
            .themedBackground()
            .navigationTitle("Add")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                        .accessibilityLabel("Close")
                }
            }
            .safeAreaInset(edge: .bottom) { buttons }
        }
        .presentationDetents([.large])
        .modifier(AddSheetSizing())
        .sheet(isPresented: $addingBookServer) {
            if case let .server(preview) = stage {
                BookServerSheet(saved: {
                    onChanged()
                    dismiss()
                }, initialAddress: preview.url.absoluteString)
            }
        }
        .onAppear {
            #if DEBUG
                if SourcesDebugSample.scene == "add" || SourcesDebugSample.scene == "add-added" {
                    link = "https://example.org/manga/index.min.json"
                    let preview = RepoPreview(
                        kind: .mangaRepo, url: URL(string: link) ?? URL(fileURLWithPath: "/"), name: "Moonlit Repo",
                        signed: true, items: SourcesDebugSample.addItems, plugins: [], localLink: link
                    )
                    stage = .repo(preview)
                    seedTicks()
                    return
                }
                switch SourcesDebugSample.scene {
                case "add-loading":
                    link = "https://example.org/repo/index.min.json"
                    stage = .detecting
                    return
                case "add-error":
                    link = "https://example.org/repo/index.min.json"
                    stage = .failed(Self.answered(503))
                    return
                default:
                    break
                }
            #endif
            if link.isEmpty, !initialLink.isEmpty {
                link = initialLink
                Task { await detect() }
            }
        }
    }

    // MARK: Field

    private var field: some View {
        HStack(spacing: 8) {
            Image(systemName: "link").foregroundStyle(.secondary)
            TextField("Search, or paste any link", text: $link)
                .focused($editingLink)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
                .submitLabel(.go)
                .onSubmit { Task { await detect() } }
            Button(link.isEmpty ? "Paste" : "Check") {
                if link.isEmpty {
                    link = UIPasteboard.general.string ?? ""
                }
                Task { await detect() }
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.primary)
            .padding(.horizontal, 10)
            .frame(minHeight: 32)
            .background(Color.primary.opacity(0.1), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .frame(height: 46)
        .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .padding(.horizontal, 20)
        .padding(.top, 8)
    }

    private func hint(_ text: String) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 22)
            .padding(.top, 10)
    }

    private var takes: some View {
        VStack(alignment: .leading, spacing: 0) {
            SourcesSectionLabel("THE SAME BOX ALSO TAKES")
            ChipFlow(spacing: 6, maxRows: 4) {
                ForEach(
                    [
                        "Manga repos", "Anime and movie repos", "Stremio add-ons", "Aidoku lists",
                        "Book plugin lists", "Nuvio and SkyStream", "OPDS book servers", "Jellyfin and Emby",
                        "Suwayomi", "Sora and Hayase", "Paperback", "Mana", "Suwatte", "Seanime", "IReader",
                    ],
                    id: \.self
                ) { name in
                    Text(name)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 10)
                        .frame(minHeight: 30)
                        .background(Color.primary.opacity(0.08), in: Capsule())
                }
            }
            .padding(.horizontal, 20)
        }
    }

    // MARK: Stages

    @ViewBuilder
    private var stageView: some View {
        switch stage {
        case .input:
            hint("One box for everything: repos, add-ons, plugin lists and servers. Yorin works out what "
                + "the link is.")
            takes
        case .detecting:
            SourcePickSkeleton()
        case .repo, .shim, .sora, .hayase:
            if let content = pickContent {
                pickScreen(content)
            }
        case let .addon(preview):
            addonView(preview)
        case let .server(preview):
            serverView(preview)
        case let .needsExtensions(text):
            Label(text, systemImage: "info.circle")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .padding(20)
            Button("Turn on extensions on this iPhone") {
                Task {
                    await app.localExtensions.setEnabled(true)
                    await detect()
                }
            }
            .buttonStyle(SourcesPrimaryButtonStyle())
            .padding(.horizontal, 16)
            .accessibilityIdentifier("sources.add.turnOnExtensions")
        case let .message(text):
            // A repository a Yorin server takes is described on its card instead.
            if yorinOffer == nil {
                Label(text, systemImage: "info.circle")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(20)
                takes
            }
        case let .failed(message):
            if yorinOffer == nil {
                SourcePickError(message: message) {
                    Task { await detect() }
                } edit: {
                    stage = .input
                    editingLink = true
                }
            }
        }
    }

    // MARK: Pick what to install

    /// What the one result screen shows, whatever the format.
    private struct PickContent {
        var name: String
        var iconURL: URL?
        var format: String
        var signed: Bool?
        var picks: [SourcePick]
        var siblings: [String] = []
        var notes: [String] = []
        /// The address it is added as, to see whether it is there already.
        var address: String
        /// A repository (more than one source may come), not a single module.
        var isRepository = true
    }

    private var pickContent: PickContent? {
        switch stage {
        case let .repo(preview):
            let format = preview.localLink != nil
                ? (preview.kind == .mediaRepo ? "Aniyomi extensions" : "Mihon extensions")
                : formatLabel(preview.kind)
            var notes: [String] = []
            if preview.signed == false {
                notes.append("Unverified: Yorin can't check these sources' scripts. They run in their own sandbox, "
                    + "but only install sources you trust.")
            }
            return PickContent(
                name: preview.name, format: format, signed: preview.signed,
                picks: preview.items.map(SourcePick.init), siblings: preview.siblings.map(\.message), notes: notes,
                address: preview.url.absoluteString
            )
        case let .shim(preview):
            let picks = preview.entries.map { entry in
                SourcePick(
                    id: entry.id, name: entry.name, lang: entry.lang,
                    languages: entry.lang.isEmpty ? [] : [entry.lang],
                    lead: entry.kind, tail: entry.version.isEmpty ? "" : "v\(entry.version)",
                    iconURL: entry.iconURL, repository: preview.url.absoluteString, reason: entry.reason,
                    installed: entry.installed || got.contains(entry.id)
                )
            }
            return PickContent(
                name: preview.name, format: preview.formatName, picks: picks,
                notes: [preview.note, "Unverified: the source's own code runs on this device."].compactMap(\.self),
                address: preview.url.absoluteString, isRepository: preview.isRepository
            )
        case let .hayase(preview):
            let picks = preview.manifest.entries.map { entry in
                SourcePick(
                    id: entry.id, name: entry.name, lang: "", languages: [],
                    lead: Self.hayaseKind(entry.kind), tail: entry.version.isEmpty ? "" : "v\(entry.version)",
                    iconURL: entry.iconURL, repository: preview.manifest.url.absoluteString,
                    reason: entry.supported ? nil : (entry.reason ?? "Not supported")
                )
            }
            return PickContent(
                name: preview.manifest.name ?? preview.manifest.url.host ?? "Extensions",
                format: "Hayase extensions", picks: picks,
                notes: ["Torrent sources add streams to the anime player; subtitle sources add subtitles."],
                address: preview.manifest.url.absoluteString
            )
        case let .sora(preview):
            let entry = preview.module.entry
            return PickContent(
                name: entry.name, iconURL: entry.iconURL, format: "Sora module",
                picks: [SourcePick(
                    id: String(entry.id), name: entry.name, lang: entry.lang, languages: [entry.lang],
                    tail: "v\(entry.version)", iconURL: entry.iconURL, repository: preview.address.absoluteString
                )],
                notes: ["Unverified: the module's own script runs on this device."],
                address: preview.address.absoluteString, isRepository: false
            )
        default:
            return nil
        }
    }

    private func pickList(_ content: PickContent) -> SourcePickList {
        SourcePickList(content.picks, preferences: preferences)
    }

    private func isAdded(_ content: PickContent) -> Bool {
        #if DEBUG
            if SourcesDebugSample.scene == "add-added" {
                return true
            }
        #endif
        guard content.isRepository else { return false }
        var known = SourcesPageModel.shared.repos.map(\.url)
        known += preferences.extensionRepositories + AidokuSourceLists.shared.urls
        known += ShimRepositoryStore().items.map(\.url) + HostedRepositoryStore().items.map(\.url)
        known += app.localExtensions.repositories.map(\.url)
        return known.map(SourcesPageModel.key).contains(SourcesPageModel.key(content.address))
    }

    private var wide: Bool {
        sizeClass == .regular && UIDevice.current.userInterfaceIdiom == .pad
    }

    private func actions(added: Bool) -> SourcePickActions {
        SourcePickActions(
            added: added,
            toggle: { group in
                if group.isTicked(ticked) {
                    ticked.subtract(group.picks.map(\.id))
                } else {
                    ticked.formUnion(group.ids)
                }
                Haptics.play(.selection)
            },
            get: { group in get(group) },
            state: { group in
                if group.picks.contains(where: { getting.contains($0.id) }) {
                    return .working
                }
                let states = group.picks.map { queue.state($0.id) }
                return states.first(where: \.isActive) ?? states.first { $0 == .done } ?? .idle
            }
        )
    }

    /// "Get" on a row of a repository that is added already.
    private func get(_ group: SourcePickGroup) {
        let ids = Set(group.ids)
        switch stage {
        case let .repo(preview):
            queue.enqueue(preview.items.filter { ids.contains($0.id) }, app: app)
        case let .shim(preview):
            getting.formUnion(ids)
            Task {
                defer { getting.subtract(ids) }
                do {
                    let failed = try await ShimPreviewLoader.add(
                        preview, chosen: preview.entries.filter { ids.contains($0.id) }, app: app
                    )
                    if failed.isEmpty {
                        got.formUnion(ids)
                        onChanged()
                    } else {
                        error = failed.joined(separator: "\n")
                    }
                } catch {
                    self.error = error.localizedDescription
                }
            }
        case let .hayase(preview):
            getting.formUnion(ids)
            Task {
                defer { getting.subtract(ids) }
                for entry in preview.runnable where ids.contains(entry.id) {
                    do {
                        _ = try await app.media.hayase.install(entry, from: preview.manifest.url)
                        got.insert(entry.id)
                    } catch {
                        self.error = error.localizedDescription
                    }
                }
                onChanged()
            }
        default:
            break
        }
    }

    private func labelText(_ list: SourcePickList) -> some View {
        SourcesSectionLabel("PICK WHAT TO INSTALL") {
            let count = list.shown.count { !$0.ids.isEmpty }
            Button("Select all \(count)") {
                ticked = Set(list.shown.flatMap(\.ids))
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(palette.readableAccent(on: palette.background))
            .disabled(count == 0)
        }
    }

    private func headerCard(_ content: PickContent, _ list: SourcePickList) -> some View {
        SourcePickHeaderCard(header: SourcePickHeader(
            name: content.name, iconURL: content.iconURL, line: SourcePickHeader.line(content.format, list),
            signed: content.signed
        ))
    }

    @ViewBuilder
    private func notes(_ content: PickContent) -> some View {
        if !content.siblings.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(content.siblings, id: \.self) { message in
                    Label(message, systemImage: "plus.circle.fill").font(.footnote.weight(.medium))
                }
                Text("Adding the repository adds these too.").font(.footnote).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 20)
            .padding(.top, 10)
        }
        ForEach(content.notes, id: \.self) { hint($0) }
    }

    /// The first rows, then a way to the whole list (and the other languages).
    private func rows(_ content: PickContent, _ list: SourcePickList, added: Bool) -> some View {
        let limit = wide ? 7 : 6
        let preview = Array(list.shown.prefix(limit))
        let remaining = list.shown.count - preview.count
        let actions = actions(added: added)
        return SourcePickCard(groups: preview, ticked: ticked, actions: actions) {
            if remaining > 0 || list.hiddenEntries > 0 {
                if !preview.isEmpty {
                    Divider().padding(.leading, 14)
                }
                NavigationLink {
                    SourcePickPage(title: content.name, list: list, ticked: $ticked, actions: actions)
                } label: {
                    HStack {
                        Text(remaining > 0 ? "\(remaining) more in your languages"
                            : "\(list.hiddenEntries) more in other languages")
                        Spacer()
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
                    }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 46)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            if content.picks.isEmpty {
                Text("This repo lists no sources.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(14)
            }
        }
    }

    private func addedBanner(_ list: SourcePickList) -> some View {
        SourcePickAddedBanner(installed: list.all.count(where: \.installed))
    }

    private func pickScreen(_ content: PickContent) -> some View {
        let list = pickList(content)
        let added = isAdded(content)
        return VStack(alignment: .leading, spacing: 0) {
            headerCard(content, list)
                .padding(.horizontal, 16)
                .padding(.top, 14)
            if added {
                addedBanner(list)
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
            }
            notes(content)
            labelText(list)
            SourceLanguageChips(list: list)
                .padding(.horizontal, 20)
                .padding(.bottom, 10)
            rows(content, list, added: added)
                .padding(.horizontal, 16)
        }
    }

    /// iPad: the link, the repository and its languages on the left; the pick list with search on the right.
    private func columns(_ content: PickContent) -> some View {
        let list = pickList(content)
        let added = isAdded(content)
        let text = search.trimmingCharacters(in: .whitespaces)
        var shown = list
        if !text.isEmpty {
            shown.shown = list.all.filter { $0.name.localizedCaseInsensitiveContains(text) }
            shown.others = []
            shown.hiddenEntries = 0
        }
        return HStack(alignment: .top, spacing: 4) {
            VStack(alignment: .leading, spacing: 12) {
                field
                headerCard(content, list).padding(.horizontal, 16)
                SourcesSectionLabel("LANGUAGES").padding(.bottom, -12)
                SourceLanguageChips(list: list).padding(.horizontal, 20)
                notes(content)
            }
            .frame(width: 280)
            VStack(alignment: .leading, spacing: 0) {
                if added {
                    addedBanner(list).padding(.horizontal, 16).padding(.top, 8)
                }
                labelText(list).padding(.top, -12)
                SourcePickSearchField(query: $search, count: list.entries).padding(.bottom, 8)
                rows(content, shown, added: added).padding(.horizontal, 16)
            }
        }
        .padding(.top, 4)
    }

    private func factChip(_ text: String, systemImage: String?, tint: Color) -> some View {
        SourceFactChip(text: text, systemImage: systemImage, tint: tint)
    }

    private func formatLabel(_ kind: SourceLinkKind) -> String {
        SourceRepoItem(url: "", name: "", kind: kind).formatLabel
    }

    // MARK: Add-on

    private func addonView(_ preview: StremioAddonPreview) -> some View {
        let manifest = preview.manifest
        let catalogs = manifest.catalogs.count
        var provides: [String] = []
        if manifest.resourceNames.contains(where: { $0.lowercased() == "stream" }) {
            provides.append("Streams")
        }
        if catalogs > 0 {
            provides.append("\(catalogs) catalog\(catalogs == 1 ? "" : "s")")
        }
        if manifest.resourceNames.contains(where: { $0.lowercased() == "subtitles" }) {
            provides.append("Subtitles")
        }
        return VStack(alignment: .leading, spacing: 0) {
            SourcesSectionLabel("A STREMIO ADD-ON")
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    StremioAddonLogo(url: manifest.logo, size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(manifest.name).font(.headline)
                        Text(
                            "Add-on · \(manifest.types.map(TVDiscoverModel.typeName).joined(separator: " and ").lowercased())"
                        )
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    }
                }
                ChipFlow(spacing: 6, maxRows: 2) {
                    ForEach(provides, id: \.self) { factChip(
                        $0,
                        systemImage: nil,
                        tint: palette.readableAccent(on: palette.background)
                    ) }
                }
                if manifest.configurationRequired {
                    Label("This add-on needs setting up on its site first", systemImage: "gearshape.fill")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }
                if catalogs > 0 {
                    Toggle("Show its catalogs in Discover", isOn: $showInDiscover)
                        .tint(palette.primary)
                }
            }
            .padding(14)
            .sourcesCard()
            .padding(.horizontal, 16)
        }
    }

    // MARK: Sora and Hayase

    private static func hayaseKind(_ kind: HayaseEntry.Kind) -> String {
        switch kind {
        case .torrent: "Torrent source"
        case .subtitle: "Subtitle source"
        case .webseed: "Web-seed source"
        case .nzb: "Usenet source"
        case .unknown: "Unknown"
        }
    }

    private func addSora(_ preview: SoraPreview) async {
        working = true
        error = nil
        defer { working = false }
        do {
            _ = try await app.media.manager.installSoraModule(json: preview.json, address: preview.address)
            await app.media.refresh()
            Haptics.play(.success)
            onChanged()
            dismiss()
        } catch {
            self.error = error.localizedDescription
            Haptics.play(.failure)
        }
    }

    private func addHayase(_ preview: HayasePreview, install: Bool) async {
        working = true
        error = nil
        defer { working = false }
        var failed: [String] = []
        do {
            _ = try await app.media.hayase.addManifest(preview.manifest.url)
        } catch {
            self.error = error.localizedDescription
            Haptics.play(.failure)
            return
        }
        for entry in preview.runnable where install && ticked.contains(entry.id) {
            do {
                _ = try await app.media.hayase.install(entry, from: preview.manifest.url)
            } catch {
                failed.append("\(entry.name): \(error.localizedDescription)")
            }
        }
        await app.media.refresh()
        onChanged()
        if failed.isEmpty {
            Haptics.play(.success)
            dismiss()
        } else {
            self.error = failed.joined(separator: "\n")
            Haptics.play(.failure)
        }
    }

    // MARK: Server

    private func serverView(_ preview: ServerPreview) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            SourcesSectionLabel(label(preview.kind).uppercased())
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    SourceIcon(name: preview.name, url: nil, size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(preview.name).font(.headline)
                        Text("\(label(preview.kind)) · \(preview.url.host ?? preview.url.absoluteString)")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                if preview.kind != .opdsServer {
                    inputField(
                        preview.kind == .jellyfinServer ? "User" : "User (only if it has a password)",
                        text: $user,
                        secure: false
                    )
                    inputField("Password", text: $password, secure: true)
                } else {
                    Text("Book servers need their own sign-in details next.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(14)
            .sourcesCard()
            .padding(.horizontal, 16)
        }
    }

    private func label(_ kind: SourceLinkKind) -> String {
        switch kind {
        case .jellyfinServer: "A Jellyfin or Emby server"
        case .opdsServer: "An OPDS book server"
        default: "A Suwayomi server"
        }
    }

    private func inputField(_ title: String, text: Binding<String>, secure: Bool) -> some View {
        Group {
            if secure {
                SecureField(title, text: text)
            } else {
                TextField(title, text: text).textContentType(.username)
            }
        }
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .padding(.horizontal, 12)
        .frame(height: 46)
        .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    // MARK: Buttons

    @ViewBuilder
    private var buttons: some View {
        switch stage {
        case .repo, .shim, .sora, .hayase:
            if let content = pickContent, !isAdded(content) {
                pickButtons(content)
            }
        case let .addon(preview):
            let replacing = app.media.stremio.replaced(by: preview) != nil
            bottom {
                Button { Task { await installAddon(preview) } } label: {
                    if working {
                        ProgressView()
                    } else {
                        Text(replacing ? "Update add-on" : "Install add-on")
                    }
                }
                .buttonStyle(SourcesPrimaryButtonStyle())
                .disabled(working)
            }
        case let .server(preview):
            bottom {
                Button { Task { await addServer(preview) } } label: {
                    if working {
                        ProgressView()
                    } else {
                        Text(preview.kind == .jellyfinServer ? "Sign in and add" : preview
                            .kind == .opdsServer ? "Continue" : "Add")
                    }
                }
                .buttonStyle(SourcesPrimaryButtonStyle())
                .disabled(working || (preview.kind == .jellyfinServer && user.isEmpty))
            }
        default:
            EmptyView()
        }
    }

    /// "Add repo and install N" and "Only add the repo".
    private func pickButtons(_ content: PickContent) -> some View {
        let list = pickList(content)
        let count = list.chosen(ticked)
        let title = if content.isRepository {
            count == 0 ? "Add repo" : "Add repo and install \(count)"
        } else {
            "Add source"
        }
        let primary = Button { Task { await add(install: true) } } label: {
            if working {
                ProgressView()
            } else {
                Text(title)
            }
        }
        .buttonStyle(SourcesPrimaryButtonStyle())
        .disabled(working || (!content.isRepository && count == 0))
        let secondary = Button("Only add the repo") { Task { await add(install: false) } }
            .buttonStyle(SourcesSecondaryButtonStyle())
            .disabled(working)
        return Group {
            if wide {
                HStack(spacing: 10) {
                    Spacer()
                    if count > 0, content.isRepository {
                        secondary.frame(maxWidth: 240)
                    }
                    primary.frame(maxWidth: 300)
                }
            } else {
                VStack(spacing: 8) {
                    primary
                    if count > 0, content.isRepository {
                        secondary
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
    }

    private func add(install: Bool) async {
        switch stage {
        case let .repo(preview): await addRepository(preview, install: install)
        case let .shim(preview): await addShim(preview, install: install)
        case let .sora(preview): await addSora(preview)
        case let .hayase(preview): await addHayase(preview, install: install)
        default: break
        }
    }

    private func bottom(@ViewBuilder _ content: () -> some View) -> some View {
        content()
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.bar)
    }

    // MARK: Actions

    private func detect() async {
        var text = link.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        error = nil
        ticked = []
        got = []
        search = ""
        yorinOffer = nil
        yorinAdded = false
        yorinPreview = nil
        stage = .detecting
        // A deep link of another format (hayase://, aidoku:// ...) names its repository in `url`.
        if let scheme = URL(string: text)?.scheme?.lowercased(), scheme != "http", scheme != "https" {
            let found = SourceFormats.detectFormat(text)
            if ["tachiyomi", "mihon"].contains(scheme) {
                // `mihon://extension-store?url=…` and `tachiyomi://add-repo?url=…`: the repository is the address.
                if let repo = URLComponents(string: text)?.queryItems?.first(where: { $0.name == "url" })?.value?
                    .trimmingCharacters(in: .whitespacesAndNewlines), !repo.isEmpty {
                    text = repo
                }
            } else if !found.viaDetectLink, let format = found.format {
                guard let repo = found.repoURL, URL(string: repo) != nil else {
                    stage = .message(SourceFormats.info(for: format)?.message ?? Self.works)
                    return
                }
                text = repo
            }
        }
        let lower = text.lowercased()
        let special = lower.hasPrefix("stremio://") || lower.hasPrefix("cloudstreamrepo:")
        var address = special ? nil : MediaRepoInput.normalize(text)
        if let blob = address.flatMap(RepositorySiblings.rawURL(forGitHubBlob:)) {
            address = blob
        }
        guard special || address != nil else {
            stage = .message("That doesn't look like a web address. " + Self.works)
            return
        }
        var body = if let address {
            await Self.fetchText(address)
        } else {
            nil as String?
        }
        // A Kotatsu list of sites or catalog of parser repositories is no repository: say so.
        if let notice = SourceNotices.notice(forBody: body) {
            stage = .message(notice)
            return
        }
        // Formats by the shape of what the link answers (Sora, Hayase, and the ones this device cannot run yet).
        let found = SourceFormats.detectFormat(address?.absoluteString ?? text, fetched: body)
        if !found.viaDetectLink, let format = found.format, let address, await openFormat(
            format,
            address: address,
            body: body
        ) {
            return
        }
        // A repository shared as its folder or its page (which may answer HTML or 404): the index file inside it, found
        // by
        // its JSON shape (RepoPageResolver). A format with its own step opens it; the rest go the usual way on that
        // file.
        if found.format == nil, let page = address, page.scheme?.hasPrefix("http") == true {
            switch await RepoPageResolver.resolve(page.absoluteString, pageBody: body, fetch: { link in
                guard let url = URL(string: link) else { return nil }
                return await Self.fetchText(url)
            }) {
            case let .notice(message)?:
                stage = .message(message)
                return
            case let .index(format, url, indexBody)?:
                if let indexURL = URL(string: url) {
                    if await openFormat(format, address: indexURL, body: indexBody) {
                        return
                    }
                    address = indexURL
                    // Mihon's `index.pb` is taken by its address alone.
                    body = indexBody.isEmpty ? nil : indexBody
                }
            case nil:
                break
            }
        }
        var kind = SourceLinks.detectLink(address?.absoluteString ?? text, fetched: body)
        var siblingCandidates = address.map(RepositorySiblings.siblings(of:)) ?? []
        var target = address
        if kind == .unknown, let address {
            // A GitHub repository page: its raw index files on the default branch and on a branch named `repo`.
            let found = await Self.probeRepositories(RepositorySiblings.candidates(forGitHubPage: address))
            // Mihon's `index.pb` names the repository when it answers: an `index.json` beside it is the same store.
            if let first = found.first(where: { $0.kind == .unsupported }) ?? found.first {
                kind = first.kind
                target = first.url
                siblingCandidates = found.filter { $0.url != first.url }.map { .init(kind: $0.kind, urls: [$0.url]) }
            } else if let probe = await Self.probeServer(address) {
                kind = probe
            }
        }
        // A link that didn't answer at all is an error to try again, not an unknown kind.
        if kind == .unknown, body == nil, let address, address.scheme?.hasPrefix("http") == true {
            stage = await .failed(Self.failure(of: address))
            await loadYorinOffer(text)
            return
        }
        // A CloudStream repository shows its card at once; the engine that runs it starts meanwhile.
        if kind == .skystreamRepo, await offerCloudStream(text) {
            return
        }
        do {
            try await open(kind, text: target?.absoluteString ?? text, address: target)
            // A Mihon repository found behind a page or folder is offered to a Yorin server as the file it found.
            await loadYorinOffer(kind == .unsupported ? (target?.absoluteString ?? text) : text)
            if !siblingCandidates.isEmpty, let target {
                await attachSiblings(siblingCandidates, to: target)
            }
        } catch is CancellationError {
            stage = .input
        } catch {
            // Keep the spinner while a Yorin server (this iPhone's engine takes a few seconds to start) is asked:
            // a CloudStream link must not say "can't add" first and show its card later.
            let original = error.localizedDescription
            stage = .detecting
            await loadYorinOffer(text)
            if case .detecting = stage {
                stage = .failed(original)
            }
        }
    }

    /// The formats of `docs/sources-everywhere.md`: Sora and Hayase get their step; a format this device cannot run
    /// says
    /// so in words (`SourceFormats.formats`). False for a format the usual flow already handles.
    private func openFormat(_ format: String, address: URL, body: String?) async -> Bool {
        guard let info = SourceFormats.info(for: format) else { return false }
        switch format {
        case "sora":
            guard let body else { return false }
            do {
                let module = try SoraModule(json: Data(body.utf8), address: address)
                stage = .sora(SoraPreview(module: module, json: Data(body.utf8), address: address))
                seedTicks()
            } catch {
                stage = .message(error.localizedDescription)
            }
            return true
        case "hayase":
            guard let body else { return false }
            do {
                stage = try await .hayase(HayasePreview(manifest: HayaseManifestReader.parse(body, url: address)))
                seedTicks()
            } catch {
                stage = .message(error.localizedDescription)
            }
            return true
        case _ where ShimPreviewLoader.formats.contains(format):
            guard info.status == .works else {
                stage = .message(info.message)
                return true
            }
            guard let body else { return false }
            do {
                let preview = try await ShimPreviewLoader.load(format: format, address: address, body: body, app: app)
                stage = .shim(preview)
                seedTicks()
            } catch {
                stage = .message(error.localizedDescription)
            }
            return true
        case "kotatsu", "shosetsu":
            // Run by the shared Kotlin host: this iPhone's runtime (the switch) or a connected Yorin server.
            guard info.status == .works else {
                stage = .message(info.message)
                return true
            }
            if HostedTarget.available(app: app) == nil {
                stage = app.localExtensions.isInBuild && !app.localExtensions.enabled
                    ? .needsExtensions(HostedTarget.unavailableMessage(app: app))
                    : .message(HostedTarget.unavailableMessage(app: app))
                return true
            }
            do {
                let preview = format == "kotatsu"
                    ? try ShimPreviewLoader.loadKotatsu(address: address, app: app)
                    : try await ShimPreviewLoader.loadShosetsu(address: address, app: app)
                stage = .shim(preview)
                seedTicks()
            } catch {
                stage = .message(error.localizedDescription)
            }
            return true
        case "tsundoku":
            // A Mihon-style repository whose extensions have novel sources: the Mihon flow installs them.
            return false
        default:
            guard info.status == .missing || info.status == .never else { return false }
            stage = .message(info.message)
            return true
        }
    }

    /// Shows a CloudStream repository's card without waiting for an engine: a connected server that runs
    /// CloudStream takes it, else this iPhone's engine, which starts now in the background (Add waits for it).
    /// False when the link isn't a CloudStream repository (a SkyStream one goes the usual way).
    private func offerCloudStream(_ text: String) async -> Bool {
        guard let found = await app.yorinServer.classifyRepository(text), found.kind == .cloudstream else {
            return false
        }
        var offer = app.yorinServer.quickCloudStreamOffer(url: found.url)
        if offer?.serverID == YorinServerHub.thisIPhonePending, !app.localExtensions.enabled {
            offer = nil
        }
        guard let offer else {
            stage = app.localExtensions.enabled ? .message(Self.cloudStreamUnavailable(app.localExtensions))
                : .needsExtensions("This is a CloudStream repository. Its extensions run on this iPhone, "
                    + "with Run extensions on this iPhone turned on.")
            return true
        }
        yorinOffer = offer
        stage = .message("")
        if offer.serverID == YorinServerHub.thisIPhonePending {
            let hub = app.yorinServer
            Task { _ = await hub.connectOnThisIPhone() }
        }
        yorinPreview = await YorinServerHub.cloudStreamPreview(found.url)
        return true
    }

    private func loadYorinOffer(_ text: String) async {
        let offer = await app.yorinServer.offer(for: text)
        if let offer, offer.kind == .cloudstream {
            yorinPreview = await YorinServerHub.cloudStreamPreview(offer.url)
        }
        yorinOffer = offer
        if offer == nil, case .detecting = stage,
           let found = await app.yorinServer.classifyRepository(text), found.kind == .cloudstream {
            stage = .message(Self.cloudStreamUnavailable(app.localExtensions))
        }
    }

    /// Why a CloudStream repository can't be added here: the beta is off, the runtime isn't ready, or the engine
    /// failed to start (with its reason).
    static func cloudStreamUnavailable(_ hub: LocalExtensionsHub) -> String {
        guard hub.enabled else {
            return "CloudStream repositories run on this iPhone: turn on Run extensions on this iPhone in "
                + "Settings \u{203A} Sources \u{203A} Manga, then add the link again."
        }
        if hub.download.isBusy {
            return "Updating extensions on this iPhone…"
        }
        if let error = hub.cloudStreamError {
            return "Extensions on this iPhone couldn't start the CloudStream engine (\(error)). Close the app "
                + "fully and open it again, then add the link again."
        }
        switch hub.runtime {
        case let .failed(error):
            return "The extension runtime on this iPhone couldn't start (\(error))."
        case .running:
            return YorinServerNoAnswer.message(isOnThisIPhone: true, serverName: "This iPhone", engine: .running).text
                + " Close the app fully and open it again, or try again in a moment."
        default:
            return "The extension runtime is still getting ready on this iPhone. Try again in a moment."
        }
    }

    /// The pasted Mihon or CloudStream repository, and the Yorin server that runs its extensions (this iPhone's
    /// CloudStream engine, or a connected server): what it is, what's in it, where it runs, Add, then Open.
    private func yorinOfferCard(_ offer: YorinServerHub.RepoOffer) -> some View {
        let engine = offer.kind == .mihon ? "Mihon" : "CloudStream"
        let onThisIPhone = offer.serverID == YorinServerHub.thisIPhonePending
            || app.yorinServer.server(offer.serverID)?.isOnThisIPhone == true
        let name = yorinPreview?.name ?? "\(engine) repository"
        let count = yorinPreview.map { "\($0.extensions.count) extension\($0.extensions.count == 1 ? "" : "s")" }
        let names = yorinPreview.map { preview in
            let shown = preview.extensions.prefix(4).joined(separator: ", ")
            return preview.extensions.count > 4 ? shown + " and \(preview.extensions.count - 4) more" : shown
        }
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                SourceIcon(name: name, size: 44)
                VStack(alignment: .leading, spacing: 3) {
                    Text(name).font(.headline).lineLimit(2)
                    HStack(spacing: 6) {
                        SourceKindBadge(text: engine.uppercased())
                        Text(count.map { "Repository · \($0)" } ?? "Repository")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            if let description = yorinPreview?.description {
                Text(description).font(.subheadline).foregroundStyle(.secondary).lineLimit(3)
            }
            if let names, !names.isEmpty {
                Text(names).font(.subheadline).lineLimit(3)
            }
            Label(
                onThisIPhone ? "Its extensions run on this iPhone (beta)." :
                    "Its extensions run on \(offer.serverName).",
                systemImage: onThisIPhone ? "iphone" : "server.rack"
            )
            .font(.footnote)
            .foregroundStyle(.secondary)
            if yorinAdded {
                Label(
                    offer.kind == .cloudstream ? "Added. Install its extensions from its list."
                        : "Added. Install its extensions on \(offer.serverName)'s page.",
                    systemImage: "checkmark.circle.fill"
                )
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.green)
                if offer.kind == .cloudstream, let openRepo {
                    Button("Open \(name)") {
                        dismiss()
                        openRepo(offer.serverID, offer.url)
                    }
                    .buttonStyle(SourcesPrimaryButtonStyle())
                    .accessibilityIdentifier("sources.add.yorinServer.open")
                } else if let openServer {
                    Button("Open \(offer.serverName)") {
                        dismiss()
                        openServer(offer.serverID)
                    }
                    .buttonStyle(SourcesPrimaryButtonStyle())
                    .accessibilityIdentifier("sources.add.yorinServer.open")
                }
            } else if yorinAdding {
                HStack(spacing: 8) {
                    ProgressView()
                    Text(offer.serverID == YorinServerHub.thisIPhonePending
                        ? "Starting CloudStream on this iPhone…" : "Adding…")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            } else {
                Button("Add repository") { Task { await addToYorinServer(offer) } }
                    .buttonStyle(SourcesPrimaryButtonStyle())
                    .accessibilityIdentifier("sources.add.yorinServer")
            }
        }
        .padding(16)
        .sourcesCard()
        .padding(.horizontal, 16)
        .padding(.top, 16)
    }

    private func addToYorinServer(_ offer: YorinServerHub.RepoOffer) async {
        yorinAdding = true
        defer { yorinAdding = false }
        do {
            yorinOffer = try await app.yorinServer.add(offer)
            yorinAdded = true
            error = nil
            onChanged()
        } catch {
            self.error = offer.serverID == YorinServerHub.thisIPhonePending
                ? Self.cloudStreamUnavailable(app.localExtensions) : error.localizedDescription
        }
    }

    /// Looks for the other repositories beside the one on screen and lists the ones that exist.
    private func attachSiblings(_ candidates: [RepositorySiblings.Candidate], to primary: URL) async {
        let found = await Self.probeRepositories(candidates)
        var siblings: [Sibling] = []
        for entry in found {
            guard let preview = try? await repoPreview(entry.kind, address: entry.url, text: entry.url.absoluteString),
                  !preview.items.isEmpty else { continue }
            siblings.append(Sibling(kind: entry.kind, url: entry.url, count: preview.items.count))
        }
        guard !siblings.isEmpty, case var .repo(preview) = stage, preview.url == primary else { return }
        preview.siblings = siblings
        stage = .repo(preview)
    }

    private static let works = "Links that work: manga, anime, novel and plugin repos, Aidoku lists, Stremio add-ons, "
        + "and Jellyfin, Emby, OPDS or Suwayomi servers."

    private func open(_ kind: SourceLinkKind, text: String, address: URL?) async throws {
        switch kind {
        case .unsupported:
            let check = RepositoryLinkCheck.kind(url: text) ?? .unusable
            // Mihon and Aniyomi repositories (the shared check: index.min.json, repo.json, index.pb) run on this
            // iPhone when the beta switch is on (docs/ios-on-device-extensions.md, Layout): they join the Extension
            // repositories of Manga or Anime, like any other.
            let hub = app.localExtensions
            if hub.isInBuild, hub.enabled {
                do {
                    stage = try await .repo(localPreview(text, address: address))
                    seedTicks()
                    return
                } catch {
                    if check != .unusable {
                        stage = .failed(error.localizedDescription)
                        return
                    }
                }
            }
            if hub.isInBuild, !hub.enabled, check != .unusable {
                stage = .needsExtensions("This is a Mihon or Aniyomi repository. Its extensions run on this iPhone, "
                    + "which needs extensions on this iPhone turned on.")
                return
            }
            stage = .message(RepositoryLinkCheck.message(check == .unusable ? .mihonManga : check, field: .manga))
        case .unknown:
            stage = .message(address?.scheme?.hasPrefix("http") == true
                ? SourceNotices.noIndex : "Yorin can't tell what this link is. " + Self.works)
        case .stremioAddon:
            stage = try await .addon(app.media.stremio.preview(text))
        case .jellyfinServer, .opdsServer, .suwayomiServer:
            guard let address else { return }
            stage = .server(.init(kind: kind, url: address, name: address.host ?? "Server"))
        default:
            guard let address else { return }
            stage = try await .repo(repoPreview(kind, address: address, text: text))
            seedTicks()
        }
    }

    private func repoPreview(_ kind: SourceLinkKind, address: URL, text: String) async throws -> RepoPreview {
        let name = URL(string: address.absoluteString).map(AppModel.repositoryLabel) ?? address.absoluteString
        switch kind {
        case .mangaRepo:
            let index = try await app.extensions.fetchIndex(from: address, reload: true)
            let installed = await Set(app.extensions.installedExtensions().map { "js:\($0.info.pkg)" })
            let items = index.map { AvailableItem(
                SourceEntry(origin: .javaScript($0, repository: address)),
                installed: installed.contains("js:\($0.pkg)"),
                hasUpdate: false
            ) }
            return RepoPreview(kind: kind, url: address, name: name, signed: true, items: items, plugins: [])
        case .aidokuList:
            let list = try await app.aidoku.fetchList(address, reload: true)
            let installed = await Set(app.aidoku.installedSources().map { "aix:\($0.entry.id)" })
            let items = list.sources.map { AvailableItem(
                SourceEntry(origin: .aidoku($0, list: address)),
                installed: installed.contains("aix:\($0.id)"),
                hasUpdate: false
            ) }
            return RepoPreview(kind: kind, url: address, name: list.name, signed: nil, items: items, plugins: [])
        case .mediaRepo:
            let index = try await app.media.manager.fetchIndex(address, reload: true)
            let installed = Set(app.media.installed.map(\.id))
            let items = index.entries.map { AvailableItem($0, installed: installed.contains($0.id), hasUpdate: false) }
            return RepoPreview(
                kind: kind,
                url: address,
                name: index.name.isEmpty ? name : index.name,
                signed: index.format == .shiori,
                items: items,
                plugins: []
            )
        case .novelRepo:
            let index = try await app.novels.manager.fetchIndex(address)
            let installed = Set(app.novels.installed.map(\.pluginID))
            let items = index.entries.map { AvailableItem(
                $0,
                installed: installed.contains($0.pluginID),
                hasUpdate: false
            ) }
            return RepoPreview(
                kind: kind,
                url: address,
                name: index.name.isEmpty ? name : index.name,
                signed: nil,
                items: items,
                plugins: []
            )
        case .nuvioRepo, .skystreamRepo:
            var previews: [NuvioRepositoryPreview] = []
            var failure: Error?
            for (_, result) in try await app.media.plugins.previews(text) {
                switch result {
                case let .success(preview): previews.append(preview)
                case let .failure(why): failure = why
                }
            }
            if previews.isEmpty {
                throw failure ?? RepositoryLinkCheckError.unusable
            }
            let items = previews.flatMap { preview in
                preview.manifest.providers.map { AvailableItem(provider: $0, repository: preview.url) }
            }
            // The label comes from what the repository actually is, not from its address.
            let actual: SourceLinkKind = previews.first?.manifest.format == "skystream" ? .skystreamRepo : .nuvioRepo
            return RepoPreview(
                kind: actual,
                url: address,
                name: previews.first?.manifest.name ?? name,
                signed: nil,
                items: items,
                plugins: previews
            )
        default:
            throw RepositoryLinkCheckError.unusable
        }
    }

    /// A Mihon or Aniyomi repository read by this iPhone's runtime, not added yet.
    private func localPreview(_ text: String, address: URL?) async throws -> RepoPreview {
        let hub = app.localExtensions
        let repo = try await hub.previewRepository(text)
        let items = repo.extensions.map { ext in
            let record = hub.installedRecord(ext.pkg)
            return AvailableItem(
                ext, repository: repo.url, installed: record != nil,
                hasUpdate: record.map { ext.versionCode > $0.info.versionCode } ?? false
            )
        }
        let anime = repo.extensions.contains(where: \.isAnime) && !repo.extensions.contains { !$0.isAnime }
        let url = address ?? URL(string: text) ?? URL(fileURLWithPath: "/")
        return RepoPreview(
            kind: anime ? .mediaRepo : .mangaRepo, url: url,
            name: repo.name.isEmpty ? AppModel.repositoryLabel(url) : repo.name,
            signed: repo.signingKey != nil, items: items, plugins: [], localLink: text
        )
    }

    /// Why a link that didn't answer can't be read, in words.
    nonisolated static func answered(_ status: Int) -> String {
        "The site answered with an error (\(status)). Check the link, or try again in a minute."
    }

    nonisolated static func failure(of url: URL) async -> String {
        let request = URLRequest(url: url, timeoutInterval: 8)
        do {
            let (_, response) = try await RepositoryRedirects.data(for: request)
            if let status = (response as? HTTPURLResponse)?.statusCode, status >= 400 {
                return answered(status)
            }
            return "The link answered with something that isn't a repo. Check the link."
        } catch {
            return "\(error.localizedDescription) Check the link, or try again in a minute."
        }
    }

    private enum RepositoryLinkCheckError: LocalizedError {
        case unusable

        var errorDescription: String? {
            RepositoryLinkCheck.message(.unusable, field: .plugins)
        }
    }

    /// Your languages' popular sources are ticked; a short list ticks all of it; a single module itself.
    private func seedTicks() {
        guard let content = pickContent else { return }
        let list = pickList(content)
        ticked = content.isRepository ? list.seed : Set(list.all.flatMap(\.ids))
        switch stage {
        case let .repo(preview) where preview.kind == .nuvioRepo || preview.kind == .skystreamRepo:
            ticked = Set(preview.items.filter(\.runnable).map(\.id))
        case .hayase:
            ticked = Set(list.all.flatMap(\.ids))
        default:
            break
        }
    }

    private func addRepository(_ preview: RepoPreview, install: Bool) async {
        working = true
        error = nil
        defer { working = false }
        let chosen = install ? preview.items.filter { ticked.contains($0.id) && !$0.installed && $0.runnable } : []
        if preview.kind == .nuvioRepo || preview.kind == .skystreamRepo {
            for plugin in preview.plugins {
                await app.media.plugins.add(url: plugin.url, manifest: plugin.manifest, text: plugin.text)
            }
            if install {
                let wanted = Set(chosen.map(\.id))
                for item in preview.items where item.runnable && !wanted.contains(item.id) {
                    if case let .provider(repo, id) = item.origin {
                        app.media.plugins.setEnabled(repoURL: repo, id: id, false)
                    }
                }
            }
        } else if let link = preview.localLink {
            do {
                try await app.localExtensions.addRepository(link)
            } catch {
                self.error = error.localizedDescription
                Haptics.play(.failure)
                return
            }
        } else if let message = await model.addRepository(
            preview.url,
            kind: preview.kind,
            app: app,
            preferences: preferences
        ) {
            error = message
            Haptics.play(.failure)
            return
        }
        // The repository's other index files, found when it was checked. A failure here doesn't undo the repository.
        for sibling in preview.siblings {
            _ = await model.addRepository(sibling.url, kind: sibling.kind, app: app, preferences: preferences)
        }
        queue.enqueue(chosen, app: app)
        Haptics.play(.success)
        onChanged()
        dismiss()
    }

    private func addShim(_ preview: ShimPreview, install: Bool) async {
        working = true
        error = nil
        defer { working = false }
        do {
            let chosen = preview.entries.filter { install && ticked.contains($0.id) && $0.runnable && !$0.installed }
            let failed = try await ShimPreviewLoader.add(preview, chosen: chosen, app: app)
            onChanged()
            if failed.isEmpty {
                Haptics.play(.success)
                dismiss()
            } else {
                error = failed.joined(separator: "\n")
                Haptics.play(.failure)
            }
        } catch {
            self.error = error.localizedDescription
            Haptics.play(.failure)
        }
    }

    private func installAddon(_ preview: StremioAddonPreview) async {
        working = true
        defer { working = false }
        do {
            try await app.media.stremio.install(preview)
            if !showInDiscover {
                let discover = TVDiscoverPreferences.shared
                for catalog in preview.manifest.catalogs {
                    if let row = TvDiscoverRows.rowId(manifestID: preview.manifest.id, catalog: catalog),
                       !discover.hidden.contains(row) {
                        discover.toggle(row)
                    }
                }
            }
            Haptics.play(.success)
            onChanged()
            dismiss()
        } catch {
            self.error = error.localizedDescription
            Haptics.play(.failure)
        }
    }

    private func addServer(_ preview: ServerPreview) async {
        if preview.kind == .opdsServer {
            addingBookServer = true
            return
        }
        working = true
        error = nil
        defer { working = false }
        do {
            let address = preview.url.absoluteString
            if preview.kind == .jellyfinServer {
                try await app.media.jellyfin.add(address: address, username: user, password: password)
            } else {
                try await app.suwayomi.add(name: "", address: address, username: user, password: password)
            }
            Haptics.play(.success)
            onChanged()
            dismiss()
        } catch {
            self.error = error.localizedDescription
            Haptics.play(.failure)
        }
    }

    // MARK: Network

    /// What the link answers, as text; nil when it can't be fetched. The Add step needs only the first megabytes.
    nonisolated static func fetchText(_ url: URL) async -> String? {
        var request = URLRequest(url: url, timeoutInterval: 12)
        request.setValue("application/json, application/atom+xml, */*", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await RepositoryRedirects.data(for: request),
              (response as? HTTPURLResponse).map({ (200 ..< 300).contains($0.statusCode) }) ?? true,
              data.count < 8_000_000 else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// The first address of each candidate that answers like an index (JSON), in the candidates' order, probed in
    /// parallel with short timeouts and only the first bytes read.
    nonisolated static func probeRepositories(_ candidates: [RepositorySiblings.Candidate]) async
        -> [(kind: SourceLinkKind, url: URL)] {
        await withTaskGroup(of: (Int, URL?).self) { group in
            for (index, candidate) in candidates.enumerated() {
                group.addTask {
                    for url in candidate.urls where await looksLikeIndex(url) {
                        return (index, url)
                    }
                    return (index, nil)
                }
            }
            var found: [Int: URL] = [:]
            for await (index, url) in group {
                if let url {
                    found[index] = url
                }
            }
            return candidates.indices.compactMap { index in found[index].map { (candidates[index].kind, $0) } }
        }
    }

    /// Whether `url` answers with JSON (or, for Mihon's `index.pb`, a protobuf store index): a ranged GET of the first
    /// bytes, so a missing file or a page that answers everything with HTML is told apart without downloading a whole
    /// index.
    private nonisolated static func looksLikeIndex(_ url: URL) async -> Bool {
        var request = URLRequest(url: url, timeoutInterval: 6)
        request.setValue("bytes=0-255", forHTTPHeaderField: "Range")
        request.setValue("application/json, */*", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await RepositoryRedirects.data(for: request),
              let status = (response as? HTTPURLResponse)?.statusCode, status == 200 || status == 206,
              let first = data.first(where: { !" \n\r\t".utf8.contains($0) }) else { return false }
        if url.lastPathComponent.lowercased() == RepositorySiblings.mihonStoreFile {
            return MihonStoreIndex.looksLikeStore(prefix: data)
        }
        return first == UInt8(ascii: "[") || first == UInt8(ascii: "{")
    }

    /// A server's root address does not say what it is; Jellyfin and Emby answer a public info page.
    nonisolated static func probeServer(_ address: URL) async -> SourceLinkKind? {
        guard var parts = URLComponents(url: address, resolvingAgainstBaseURL: false) else { return nil }
        parts.path = "/System/Info/Public"
        parts.query = nil
        guard let probe = parts.url, let body = await fetchText(probe) else { return nil }
        let kind = SourceLinks.detectLink(address.absoluteString, fetched: body)
        return kind == .jellyfinServer ? kind : nil
    }
}

/// iPad: a wider sheet for the two columns.
private struct AddSheetSizing: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.presentationSizing(.page)
        } else {
            content
        }
    }
}
