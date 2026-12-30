import Foundation

/// A value in a shim settings row: the JSON the shim sends and takes back.
public enum ShimValue: Codable, Sendable, Hashable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([ShimValue])

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else {
            self = try .array(container.decode([ShimValue].self))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null: try container.encodeNil()
        case let .bool(value): try container.encode(value)
        case let .number(value): try container.encode(value)
        case let .string(value): try container.encode(value)
        case let .array(value): try container.encode(value)
        }
    }

    public var string: String? {
        if case let .string(value) = self { value } else { nil }
    }

    public var bool: Bool? {
        if case let .bool(value) = self { value } else { nil }
    }

    public var number: Double? {
        if case let .number(value) = self { value } else { nil }
    }

    public var strings: [String] {
        if case let .array(values) = self { values.compactMap(\.string) } else { [] }
    }
}

/// One row of a shim's settings form (contracts/source-shims/README.md, "Manga context").
public struct ShimFormRow: Decodable, Sendable, Hashable, Identifiable {
    public enum Kind: String, Decodable, Sendable {
        case select, multiSelect, toggle, text, stepper, label, unsupported
    }

    public struct Option: Decodable, Sendable, Hashable {
        public let value: String
        public let label: String
    }

    public let key: String
    public let type: Kind
    public let title: String
    public let subtitle: String?
    public let value: ShimValue?
    public let options: [Option]?
    public let minCount: Int?
    public let maxCount: Int?
    public let secret: Bool?
    public let placeholder: String?
    public let min: Double?
    public let max: Double?
    public let step: Double?

    public var id: String {
        key
    }

    private enum CodingKeys: String, CodingKey {
        case key, type, title, subtitle, value, options, minCount, maxCount, secret, placeholder, min, max, step
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        key = try container.decode(String.self, forKey: .key)
        // A kind this app does not know is shown greyed, like `unsupported`.
        type = (try? container.decode(Kind.self, forKey: .type)) ?? .unsupported
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? key
        subtitle = try container.decodeIfPresent(String.self, forKey: .subtitle)
        value = try container.decodeIfPresent(ShimValue.self, forKey: .value)
        options = try container.decodeIfPresent([Option].self, forKey: .options)
        minCount = try container.decodeIfPresent(Int.self, forKey: .minCount)
        maxCount = try container.decodeIfPresent(Int.self, forKey: .maxCount)
        secret = try container.decodeIfPresent(Bool.self, forKey: .secret)
        placeholder = try container.decodeIfPresent(String.self, forKey: .placeholder)
        min = try container.decodeIfPresent(Double.self, forKey: .min)
        max = try container.decodeIfPresent(Double.self, forKey: .max)
        step = try container.decodeIfPresent(Double.self, forKey: .step)
    }
}

public struct ShimFormSection: Decodable, Sendable, Hashable, Identifiable {
    public let title: String?
    public let footer: String?
    public let rows: [ShimFormRow]

    public var id: String {
        rows.first?.key ?? title ?? ""
    }
}

public struct ShimForm: Decodable, Sendable, Hashable {
    public let sections: [ShimFormSection]

    public static let empty = ShimForm(sections: [])

    public init(sections: [ShimFormSection]) {
        self.sections = sections
    }
}

/// The page the host opens in a visible WebView when a call failed with a Cloudflare error.
public struct ShimCloudflareRequest: Decodable, Sendable, Hashable {
    public let url: String
    public let headers: [String: String]?
}

/// A cookie the WebView ended with, handed back to the source (`saveCloudflareCookies`).
public struct ShimCookie: Codable, Sendable, Hashable {
    public let name: String
    public let value: String
    public let domain: String
    public let path: String

    public init(name: String, value: String, domain: String, path: String) {
        self.name = name
        self.value = value
        self.domain = domain
        self.path = path
    }
}
