import Foundation

/// One row per source, whatever its languages (contracts/fixtures/sources/language-groups.json).
public enum SourceLanguageGroups {
    /// One source of one language, as grouping reads it.
    public struct Source: Sendable, Equatable {
        public var id: String
        public var name: String
        public var lang: String
        /// The repository it came from; empty when unknown.
        public var repository: String
        /// The extension package, for Mihon and Aniyomi APKs only.
        public var package: String?

        public init(id: String, name: String, lang: String, repository: String = "", package: String? = nil) {
            self.id = id
            self.name = name
            self.lang = lang
            self.repository = repository
            self.package = package
        }
    }

    public struct Group: Sendable, Equatable, Identifiable {
        /// Stable across launches: the key pinning and the remembered language use.
        public var id: String
        public var name: String
        /// Input order.
        public var sources: [Source]

        public init(id: String, name: String, sources: [Source]) {
            self.id = id
            self.name = name
            self.sources = sources
        }
    }

    /// Trimmed, lowercased, `_` as `-`; empty and `multi` are `all`.
    public static func code(_ language: String) -> String {
        let code = language.trimmingCharacters(in: .whitespaces).lowercased().replacingOccurrences(of: "_", with: "-")
        return code.isEmpty || code == "multi" ? "all" : code
    }

    // MARK: Grouping

    /// The names a repository may write as a source's language suffix.
    public static let languageNames: [String: [String]] = [
        "ar": ["arabic", "العربية"],
        "de": ["german", "deutsch"],
        "en": ["english"],
        "es": ["spanish", "español"],
        "es-419": ["latin american spanish", "español latinoamérica"],
        "fr": ["french", "français"],
        "id": ["indonesian", "bahasa indonesia"],
        "it": ["italian", "italiano"],
        "ja": ["japanese", "日本語"],
        "ko": ["korean", "한국어"],
        "pl": ["polish", "polski"],
        "pt": ["portuguese", "português"],
        "pt-br": ["portuguese (brazil)", "português (brasil)"],
        "ru": ["russian", "русский"],
        "th": ["thai", "ไทย"],
        "tr": ["turkish", "türkçe"],
        "vi": ["vietnamese", "tiếng việt"],
        "zh": ["chinese", "中文"],
        "zh-hans": ["chinese (simplified)", "简体中文"],
        "zh-hant": ["chinese (traditional)", "繁體中文"],
    ]

    /// The name without one trailing `(x)` or `[x]` that says the source's own language.
    public static func strippedName(_ name: String, lang: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let last = trimmed.last, last == ")" || last == "]",
              let open = trimmed.lastIndex(of: last == ")" ? "(" : "[") else { return trimmed }
        let inner = trimmed[trimmed.index(after: open) ..< trimmed.index(before: trimmed.endIndex)]
        guard !inner.contains(where: { "()[]".contains($0) }) else { return trimmed }
        let written = inner.trimmingCharacters(in: .whitespaces).lowercased()
        guard !written.isEmpty else { return trimmed }
        let own = code(lang)
        let codes = [own, String(own.prefix { $0 != "-" })]
        let matches = codes.contains(code(written))
            || codes.contains { languageNames[$0]?.contains(written) == true }
            || (own == "all" && written == "multi")
        let rest = trimmed[..<open].trimmingCharacters(in: .whitespaces)
        return matches && !rest.isEmpty ? rest : trimmed
    }

    /// Sources that are the same source in different languages, in input order.
    public static func group(_ sources: [Source]) -> [Group] {
        var groups: [Group] = []
        var index: [String: Int] = [:]
        var seen: [String: Int] = [:]
        for source in sources {
            let name = strippedName(source.name, lang: source.lang)
            let key = source.package.map { "pkg:\($0)" } ?? "name:\(source.repository):\(name.lowercased())"
            // The k-th source of one language under a key goes to the key's k-th group.
            let language = "\(key)\u{0}\(code(source.lang))"
            let turn = (seen[language] ?? 0) + 1
            seen[language] = turn
            let id = turn == 1 ? key : "\(key)#\(turn)"
            if let at = index[id] {
                groups[at].sources.append(source)
            } else {
                index[id] = groups.count
                groups.append(Group(id: id, name: name, sources: [source]))
            }
        }
        return groups
    }

    // MARK: Languages

    /// Whether a source in `lang` shows: `all` always does, and no chosen languages means no filter.
    public static func isVisible(_ lang: String, languages: [String], showEvery: Bool) -> Bool {
        let code = code(lang)
        return showEvery || languages.isEmpty || code == "all" || languages.contains { self.code($0) == code }
    }

    /// The order of a source's languages: the user's (without `all`), then `all`, then the rest by code.
    public static func ordered<Item>(_ items: [Item], languages: [String], lang: (Item) -> String) -> [Item] {
        var rank: [String: Int] = [:]
        for language in languages.map(code) where language != "all" && rank[language] == nil {
            rank[language] = rank.count
        }
        rank["all"] = rank.count
        let other = rank.count
        return items.enumerated().sorted { lhs, rhs in
            let (left, right) = (code(lang(lhs.element)), code(lang(rhs.element)))
            let (first, second) = (rank[left] ?? other, rank[right] ?? other)
            if first != second {
                return first < second
            }
            return left != right ? left < right : lhs.offset < rhs.offset
        }.map(\.element)
    }

    /// The sources of a group that show, in menu order; empty hides the group.
    public static func visible(_ group: Group, languages: [String], showEvery: Bool) -> [Source] {
        ordered(
            group.sources.filter { isVisible($0.lang, languages: languages, showEvery: showEvery) },
            languages: languages,
            lang: \.lang
        )
    }

    /// The source a row opens: the language used last for this group, else the first in menu order.
    public static func opens(_ visible: [Source], lastUsed: String?) -> Source? {
        let last = lastUsed.map(code)
        return visible.first { code($0.lang) == last } ?? visible.first
    }

    /// The Add repo pick list names up to two languages and counts more.
    public static let namedLanguages = 2
}
