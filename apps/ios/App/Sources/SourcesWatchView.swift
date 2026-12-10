// swiftlint:disable file_length type_body_length function_body_length line_length cyclomatic_complexity
import MediaCore
import SwiftUI

/// Movies & TV and Anime start with "How you watch": find with catalogs, stream with the stream sources, faster
/// streams with debrid, and the stream order. Then the groups: your sources, add-ons (on/off, reorder), providers and
/// plugins (Nuvio and SkyStream, one row each with a count), your servers, and faster streams (TorBox).
struct SourcesWatchSection: View {
    let tab: ExtensionsTab
    let items: [SourceListItem]
    let open: (SourceListItem) -> Void

    @Environment(AppModel.self) private var app
    @Environment(\.navigate) private var navigate
    @Environment(\.palette) private var palette
    @State private var reordering = false
    @State private var pluginsOpen = false
    private var torBox = TorBoxService.shared

    init(tab: ExtensionsTab, items: [SourceListItem], open: @escaping (SourceListItem) -> Void) {
        self.tab = tab
        self.items = items
        self.open = open
    }

    /// What the steps and the plugin rows count. The board's numbers stand in for it in screenshot runs.
    private struct Facts {
        var catalogAddons = 0
        var streamSources = 0
        var torBoxConnected = false
        var nuvioCount = 0
        var nuvioRepos: [String] = []
        var skyCount = 0
        var skyRepos: [String] = []
    }

    private var facts: Facts {
        #if DEBUG
            if SourcesDebugSample.enabled {
                return Facts(
                    catalogAddons: 2, streamSources: 9, torBoxConnected: true,
                    nuvioCount: 6, nuvioRepos: ["Example Nuvio repo"], skyCount: 3, skyRepos: ["Example Plugins"]
                )
            }
        #endif
        let hub = app.media.stremio
        let plugins = app.media.plugins
        var seen = Set<String>()
        let providers = (plugins.providers(.movie) + plugins.providers(.tv)).filter { seen.insert($0.key).inserted }
            .count
        let streamAddons = hub.addons.filter { addon in
            addon.ref.enabled && addon.manifest.resourceNames.contains { $0.lowercased() == "stream" }
        }.count
        let nuvio = plugins.repos.filter { plugins.manifest($0)?.format != "skystream" }
        let sky = plugins.repos.filter { plugins.manifest($0)?.format == "skystream" }
        func count(_ repos: [NuvioRepoState]) -> Int {
            repos.reduce(0) { $0 + $1.providers.filter(\.enabled).count }
        }
        return Facts(
            catalogAddons: hub.addons.filter { !$0.manifest.catalogs.isEmpty && $0.ref.enabled }.count,
            streamSources: streamAddons + providers + sources.count,
            torBoxConnected: torBox.connected,
            nuvioCount: count(nuvio),
            nuvioRepos: nuvio.map { plugins.manifest($0)?.name ?? "your repos" },
            skyCount: count(sky),
            skyRepos: sky.map { plugins.manifest($0)?.name ?? "your repos" }
        )
    }

    private var mine: [SourceListItem] {
        items.filter { $0.tabs.contains(tab) }
    }

    private var addons: [SourceListItem] {
        mine.filter {
            if case .addon = $0.target {
                true
            } else {
                false
            }
        }
    }

    private var servers: [SourceListItem] {
        mine.filter(\.isServer)
    }

    private var sources: [SourceListItem] {
        mine.filter(\.isSource)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            howYouWatch
            if !sources.isEmpty {
                group("SOURCES", hint: tab == .anime ? "Anime sites" : "Movie and TV sites") {
                    rows(sources) { _ in
                        Image(systemName: "chevron.right").font(.footnote.weight(.bold)).foregroundStyle(.tertiary)
                    }
                }
            }
            group(
                "ADD-ONS",
                hint: "Stremio-compatible",
                trailing: addons.count > 1 ? ("Reorder", { reordering = true }) : nil
            ) {
                if addons.isEmpty {
                    emptyRow("No add-ons yet. Paste an add-on's link in the box above.")
                } else {
                    rows(addons) { item in addonToggle(item) }
                }
            }
            providers
            if !servers.isEmpty {
                group("YOUR SERVERS", hint: "Jellyfin, Emby, folders") {
                    rows(servers) { item in
                        if let action = item.health.action, item.health.tone == .bad {
                            Text(action.title).font(.footnote.weight(.bold))
                                .foregroundStyle(palette.readableAccent(on: palette.background))
                        } else {
                            Image(systemName: "chevron.right").font(.footnote.weight(.bold)).foregroundStyle(.tertiary)
                        }
                    }
                }
            }
            group("FASTER STREAMS", hint: "Debrid") {
                NavigationLink { TorBoxSettingsView() } label: {
                    row(
                        name: "TorBox",
                        detail: torBox
                            .connected ? "Connected · key stays on this device" :
                            "Not set up · cached torrents play fast",
                        tone: torBox.connected ? .ok : .quiet,
                        trailing: Image(systemName: "chevron.right").font(.footnote.weight(.bold))
                            .foregroundStyle(.tertiary)
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .sheet(isPresented: $reordering) { AddonOrderSheet() }
        .navigationDestination(isPresented: $pluginsOpen) { NuvioPluginsView() }
    }

    // MARK: How you watch

    private var howYouWatch: some View {
        let facts = facts
        let streams = facts.streamSources == 1 ? "1 stream source" : "\(facts.streamSources) stream sources"
        return VStack(alignment: .leading, spacing: 0) {
            SourcesSectionLabel("HOW YOU WATCH")
            VStack(spacing: 0) {
                HStack(alignment: .top, spacing: 0) {
                    step(
                        "1 · FIND", "Catalogs",
                        facts.catalogAddons > 0
                            ? "Built-in discovery plus \(facts.catalogAddons) add-on\(facts.catalogAddons == 1 ? "" : "s")"
                            : "Built-in discovery"
                    )
                    step("2 · STREAM", streams, "Add-ons, providers, plugins")
                    step("3 · BOOST", "TorBox", facts.torBoxConnected ? "Cached streams start faster" : "Not set up")
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 12)
                Divider()
                Button { navigate(.watchingSettings) } label: {
                    HStack {
                        Text("Stream order: quality first, then your languages").font(.footnote)
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 8)
                        Text("Change").font(.footnote.weight(.bold))
                            .foregroundStyle(palette.readableAccent(on: palette.background))
                    }
                    .padding(.horizontal, 14)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .sourcesCard()
            .padding(.horizontal, 16)
        }
    }

    private func step(_ label: String, _ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(.system(size: 10, weight: .bold)).tracking(0.5)
                .foregroundStyle(palette.readableAccent(on: palette.background))
            Text(title).font(.subheadline.weight(.bold)).fixedSize(horizontal: false, vertical: true)
            Text(detail).font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8)
        .accessibilityElement(children: .combine)
    }

    // MARK: Groups

    private func group(
        _ title: String,
        hint: String,
        trailing: (String, () -> Void)? = nil,
        @ViewBuilder content: () -> some View
    ) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            SourcesSectionLabel(title) {
                if let trailing {
                    Button(trailing.0, action: trailing.1)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(palette.readableAccent(on: palette.background))
                } else {
                    Text(hint).font(.caption).foregroundStyle(.secondary)
                }
            }
            VStack(spacing: 0) { content() }
                .sourcesCard()
                .padding(.horizontal, 16)
        }
    }

    private func rows(
        _ list: [SourceListItem],
        @ViewBuilder trailing: @escaping (SourceListItem) -> some View
    ) -> some View {
        ForEach(Array(list.enumerated()), id: \.element.id) { index, item in
            if index > 0 {
                SourcesDivider()
            }
            Button { open(item) } label: {
                row(item: item, trailing: trailing(item))
            }
            .buttonStyle(.plain)
        }
    }

    private func row(item: SourceListItem, trailing: some View) -> some View {
        row(
            name: item.name,
            detail: item.detail,
            tone: item.health.tone,
            health: item.health,
            iconURL: item.iconURL,
            trailing: trailing
        )
    }

    private func row(
        name: String,
        detail: String,
        tone: SourceHealthLine.Tone,
        health: SourceHealthLine = .none,
        iconURL: URL? = nil,
        trailing: some View
    ) -> some View {
        HStack(spacing: 12) {
            SourceMark(name: name, url: iconURL, tone: tone)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.body.weight(.semibold)).lineLimit(1)
                SourceMetaLine(detail: detail, health: health)
            }
            Spacer(minLength: 8)
            trailing
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(minHeight: 60)
        .contentShape(Rectangle())
    }

    private func emptyRow(_ text: String) -> some View {
        Text(text).font(.subheadline).foregroundStyle(.secondary).padding(14).frame(
            maxWidth: .infinity,
            alignment: .leading
        )
    }

    @ViewBuilder
    private func addonToggle(_ item: SourceListItem) -> some View {
        if case let .addon(key) = item.target,
           let addon = app.media.stremio.addons.first(where: { $0.key == key }) {
            if let action = item.health.action, item.health.tone == .warn {
                Text(action.title).font(.footnote.weight(.bold))
                    .foregroundStyle(palette.readableAccent(on: palette.background))
            } else {
                Toggle("Enabled", isOn: Binding {
                    addon.ref.enabled
                } set: { on in
                    Task { await app.media.stremio.setEnabled(addon, on) }
                })
                .labelsHidden()
                .tint(palette.primary)
                // The row is a button; the switch must not open the add-on.
                .onTapGesture {}
            }
        }
    }

    /// Nuvio and SkyStream, each folded into one row with a count.
    @ViewBuilder
    private var providers: some View {
        let facts = facts
        if !facts.nuvioRepos.isEmpty || !facts.skyRepos.isEmpty {
            group("PROVIDERS AND PLUGINS", hint: "Nuvio, SkyStream") {
                if !facts.nuvioRepos.isEmpty {
                    pluginRow("Nuvio providers", count: facts.nuvioCount, repos: facts.nuvioRepos)
                }
                if !facts.nuvioRepos.isEmpty, !facts.skyRepos.isEmpty {
                    SourcesDivider()
                }
                if !facts.skyRepos.isEmpty {
                    pluginRow("SkyStream plugins", count: facts.skyCount, repos: facts.skyRepos)
                }
            }
        }
    }

    private func pluginRow(_ title: String, count: Int, repos: [String]) -> some View {
        let more = repos.count > 1 ? " and \(repos.count - 1) more" : ""
        return Button { pluginsOpen = true } label: {
            row(
                name: title,
                detail: "\(count) provider\(count == 1 ? "" : "s") from \(repos.first ?? "your repos")\(more)",
                tone: .ok,
                trailing: HStack(spacing: 4) {
                    Text("\(count)").font(.subheadline).foregroundStyle(.secondary)
                    Image(systemName: "chevron.right").font(.footnote.weight(.bold)).foregroundStyle(.tertiary)
                }
            )
        }
        .buttonStyle(.plain)
    }
}

/// Drag the add-ons into the order streams are listed in.
private struct AddonOrderSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            let hub = app.media.stremio
            List {
                Section {
                    ForEach(hub.addons) { addon in
                        HStack(spacing: 12) {
                            StremioAddonLogo(url: addon.manifest.logo)
                            Text(addon.name)
                        }
                    }
                    .onMove { source, destination in
                        var ordered = hub.addons
                        ordered.move(fromOffsets: source, toOffset: destination)
                        Task { await hub.reorder(ordered) }
                    }
                } footer: {
                    Text("Streams are listed in this order. Drag to change it.")
                }
            }
            .environment(\.editMode, .constant(.active))
            .themedBackground()
            .navigationTitle("Add-on order")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}
