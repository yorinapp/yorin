import Foundation

/// The old Settings → Watching → "When I press Play" (no longer shown or consulted: Play follows Watching from).
///
/// Stored as an Int under `player_play_press`, written only when the viewer picks a value (nothing else writes the
/// key). Migration to Continue with last source as the default: a missing value (never touched) reads as the new
/// default, 1 stays Play the best stream, and 0, which only an explicit pick of the old "Ask where to watch" wrote,
/// stays Always ask.
public enum PlayPressBehavior: Int, CaseIterable, Identifiable, Sendable {
    /// Play starts the episode from the source this title last played on; Where to watch when there is none, when it
    /// doesn't have the episode or when it fails to start.
    case lastSource = 2
    /// Play opens Where to watch (Play best match and Continue with … at its top).
    case ask = 0
    /// Play starts the best stream at once.
    case best = 1

    /// A missing setting reads as Continue with last source.
    public static let `default`: PlayPressBehavior = .lastSource

    public var id: Int {
        rawValue
    }

    public var title: String {
        switch self {
        case .lastSource: "Continue with last source"
        case .ask: "Always ask"
        case .best: "Play the best stream"
        }
    }

    public var detail: String {
        switch self {
        case .lastSource: "Plays from the source you last watched this title on; asks when there is none"
        case .ask: "Opens Where to watch every time"
        case .best: "Starts the best stream from your sources and add-ons"
        }
    }

    /// The stored value; a missing or unknown value falls back to the default.
    public init(stored: Int?) {
        self = stored.flatMap(PlayPressBehavior.init(rawValue:)) ?? .default
    }
}

/// What pressing Play (on a title page, a Continue watching card or Recents) does.
public enum PlayPressAction: Equatable, Sendable {
    /// Open Where to watch, with an optional short note on top ("Seeder doesn't have this episode").
    case ask(note: String?)
    /// Start the episode from this source (its best stream), without a sheet.
    case playFrom(String)
    /// Start the best stream from every source.
    case playBest
}

/// What "Watching from" names on a title page, when it names one source (not "All sources", not unset).
public enum WatchingFromChoice: Equatable, Sendable {
    /// The page itself is the source (an installed anime source): every stream it loads is that source's, whatever
    /// its labels say ("1080p", "Server 2").
    case ownPage
    /// An add-on or extension searched by title: its streams are labelled with its name ("Name", "Name · Server",
    /// "Name · P2P").
    case named(String)
}

public enum PlayPress {
    /// The first decision, before any streams are known. `secondary` is the long press (Choose source): always
    /// the source sheet. Otherwise Play follows "Watching from" when it names a source, then the source the title
    /// last played on, and starts the best match without either. The stored "When I press Play" value
    /// (`PlayPressBehavior`) is no longer consulted; it stays readable for backups.
    public static func decide(
        remembered: String?,
        watching: WatchingFromChoice? = nil,
        secondary: Bool = false
    ) -> PlayPressAction {
        if secondary { return .ask(note: nil) }
        switch watching {
        case .ownPage: return .playBest
        case let .named(name) where !name.trimmingCharacters(in: .whitespaces).isEmpty: return .playFrom(name)
        default: break
        }
        guard let remembered, !remembered.isEmpty else { return .playBest }
        return .playFrom(remembered)
    }

    public enum Resolution: Equatable, Sendable {
        /// The source's own streams, in the order given (best first).
        case play([MediaStream])
        case ask(note: String)
    }

    /// The remembered source's streams for the episode play when there are any; otherwise Where to watch opens with
    /// a note. Never another source's streams. Its P2P torrents ("Seeder · P2P") are its streams too.
    public static func resolve(_ streams: [MediaStream], source: String) -> Resolution {
        let own = streams.filter { StreamProvider.matches($0.label, provider: source) }
        return own.isEmpty ? .ask(note: missingNote(source)) : .play(own)
    }

    public static func missingNote(_ source: String) -> String {
        "\(source) doesn't have this episode"
    }

    public static func failedNote(_ source: String) -> String {
        "\(source) couldn't play it"
    }

    /// The source a title last played on: the stream label the player remembered when playback started, else the
    /// add-on picked for it in Where to watch. Never a metadata provider (`ResumeSource`).
    public static func rememberedSource(played: String?, picked: String?) -> String? {
        ResumeSource.remembered(played: played, picked: picked)
    }
}

/// The source a Continue (a Continue watching card, Recents, Continue on) plays from
/// (`contracts/fixtures/playback/resume-source.json`). Metadata providers give titles, art and episode lists, never
/// streams: a title added from Discover, an import or a tracker has one as its origin, and it is never a source to
/// install or to play from.
public enum ResumeSource {
    public static let metadataProviders: Set<String> = [
        "anilist", "myanimelist", "mal", "tmdb", "themoviedb", "trakt", "simkl", "kitsu", "cinemeta",
    ]

    /// Whether `name` (a source name or a stream label, "Name · Server") is a metadata provider's.
    public static func isMetadataOnly(_ name: String) -> Bool {
        let provider = name.components(separatedBy: " · ").first ?? name
        let key = String(
            provider.lowercased().unicodeScalars
                .filter { ("a" ... "z").contains($0) || ("0" ... "9").contains($0) }
                .map(Character.init)
        )
        return !key.isEmpty && metadataProviders.contains(key)
    }

    /// The source the title last played from (`played`), else the add-on picked for it (`picked`); blanks and
    /// metadata providers are skipped.
    public static func remembered(played: String?, picked: String?) -> String? {
        [played, picked].compactMap(\.self).first { name in
            !name.trimmingCharacters(in: .whitespaces).isEmpty && !isMetadataOnly(name)
        }
    }

    /// Play from the remembered source; without one, a title whose own source (`origin`) is a metadata provider opens
    /// the source picker, any other plays its own source.
    public static func decide(origin: String, played: String?, picked: String?) -> PlayPressAction {
        if let source = remembered(played: played, picked: picked) {
            return .playFrom(source)
        }
        return isMetadataOnly(origin) ? .ask(note: nil) : .playBest
    }
}

/// Plugin streams (Nuvio, SkyStream) are never the automatic first pick while an add-on, source or server has a
/// stream: they rank after them for autoplay and for Best match, in both Play modes. They stay selectable.
public enum PluginStreamOrder {
    /// The streams with the plugins' after everyone else's, each part in its own order.
    public static func pluginsLast(_ streams: [MediaStream], plugins: Set<String>) -> [MediaStream] {
        guard !plugins.isEmpty else { return streams }
        let isPlugin = { (stream: MediaStream) in stream.label.map(plugins.contains) ?? false }
        return streams.filter { !isPlugin($0) } + streams.filter(isPlugin)
    }

    /// The same for anything with a provider name (the picker's rows).
    public static func pluginsLast<Item>(_ items: [Item], plugins: Set<String>, name: (Item) -> String?) -> [Item] {
        guard !plugins.isEmpty else { return items }
        var others: [Item] = []
        var last: [Item] = []
        for item in items {
            if let label = name(item), plugins.contains(label) {
                last.append(item)
            } else {
                others.append(item)
            }
        }
        return others + last
    }

    /// Whether Play keeps waiting before starting: only plugin streams are there so far while an add-on (or
    /// source, server) is still searching.
    public static func waitsForOthers(playable: [MediaStream], plugins: Set<String>, othersSearching: Bool) -> Bool {
        guard othersSearching else { return false }
        return !playable.contains { stream in !(stream.label.map(plugins.contains) ?? false) }
    }
}
