import Foundation

/// One on-device AI model for translation (llama.cpp, GGUF). The catalogue is `contracts/fixtures/translation/
/// device-models.json`; a test keeps this copy equal to it.
public struct DeviceModel: Equatable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public let blurb: String
    public let url: String
    public let bytes: Int64
    public let sha256: String
    public let licence: String
    public let minMemoryGB: Int
    public let context: Int
    /// Qwen 3 style: thinking is switched off with `/no_think` and any `<think>` block is dropped.
    public let noThink: Bool

    public init(
        id: String, name: String, blurb: String, url: String, bytes: Int64, sha256: String, licence: String,
        minMemoryGB: Int, context: Int, noThink: Bool
    ) {
        self.id = id
        self.name = name
        self.blurb = blurb
        self.url = url
        self.bytes = bytes
        self.sha256 = sha256
        self.licence = licence
        self.minMemoryGB = minMemoryGB
        self.context = context
        self.noThink = noThink
    }

    /// The file name in the models folder.
    public var fileName: String {
        id + ".gguf"
    }

    /// The first letter, for the logo tile.
    public var tileLetter: String {
        String(name.first { $0.isLetter } ?? "?")
    }

    /// Whether a device with this much RAM (`ProcessInfo.physicalMemory`) can run the model. iPhones report a bit
    /// less than their nominal size (a 4 GB model reports about 3.7), so the check allows 15% under.
    public func isSupported(physicalMemory: UInt64) -> Bool {
        Double(physicalMemory) >= Double(minMemoryGB) * 1_073_741_824 * 0.85
    }

    /// On iOS the per-app memory limit is about half of the RAM and the increased-limit entitlement isn't
    /// available, so the 4B models (over 2 GB of weights) need an 8 GB iPhone. The catalogue minimum is unchanged.
    public var iosMinMemoryGB: Int {
        bytes > 2_000_000_000 ? max(minMemoryGB, 8) : minMemoryGB
    }

    public func isSupportedOnIOS(physicalMemory: UInt64) -> Bool {
        Double(physicalMemory) >= Double(iosMinMemoryGB) * 1_073_741_824 * 0.85
    }

    /// The context length iOS uses: at most 2048, to save KV cache.
    public var iosContext: Int {
        min(context, 2048)
    }
}

public enum DeviceModels {
    public static let all: [DeviceModel] = [
        DeviceModel(
            id: "gemma-3-1b",
            name: "Gemma 3 · 1B",
            blurb: "Fast but rough; short lines",
            url: "https://huggingface.co/ggml-org/gemma-3-1b-it-GGUF/resolve/main/gemma-3-1b-it-Q4_K_M.gguf",
            bytes: 806_058_240,
            sha256: "8ccc5cd1f1b3602548715ae25a66ed73fd5dc68a210412eea643eb20eb75a135",
            licence: "Gemma Terms of Use",
            minMemoryGB: 4,
            context: 4096,
            noThink: false
        ),
        DeviceModel(
            id: "qwen3-1.7b",
            name: "Qwen 3 · 1.7B",
            blurb: "Fast but rough; better for Japanese, Chinese and Korean",
            url: "https://huggingface.co/unsloth/Qwen3-1.7B-GGUF/resolve/main/Qwen3-1.7B-Q4_K_M.gguf",
            bytes: 1_107_409_472,
            sha256: "b139949c5bd74937ad8ed8c8cf3d9ffb1e99c866c823204dc42c0d91fa181897",
            licence: "Apache-2.0",
            minMemoryGB: 6,
            context: 4096,
            noThink: true
        ),
        DeviceModel(
            id: "gemma-3-4b",
            name: "Gemma 3 · 4B",
            blurb: "Best offline quality, most languages",
            url: "https://huggingface.co/ggml-org/gemma-3-4b-it-GGUF/resolve/main/gemma-3-4b-it-Q4_K_M.gguf",
            bytes: 2_489_757_856,
            sha256: "882e8d2db44dc554fb0ea5077cb7e4bc49e7342a1f0da57901c0802ea21a0863",
            licence: "Gemma Terms of Use",
            minMemoryGB: 6,
            context: 4096,
            noThink: false
        ),
        DeviceModel(
            id: "qwen3-4b",
            name: "Qwen 3 · 4B",
            blurb: "Very good offline quality; strong for Japanese, Chinese and Korean",
            url: "https://huggingface.co/unsloth/Qwen3-4B-Instruct-2507-GGUF/resolve/main/Qwen3-4B-Instruct-2507-Q4_K_M.gguf",
            bytes: 2_497_281_120,
            sha256: "3605803b982cb64aead44f6c1b2ae36e3acdb41d8e46c8a94c6533bc4c67e597",
            licence: "Apache-2.0",
            minMemoryGB: 6,
            context: 4096,
            noThink: false
        ),
    ]

    public static func model(_ id: String) -> DeviceModel? {
        all.first { $0.id == id }
    }

    /// A stored `translation.deviceModel` that is no longer in the catalogue (a removed model) becomes `""`, the
    /// system engine. `extra` are other valid values (Apple Intelligence).
    public static func resolvedID(_ id: String, extra: Set<String> = []) -> String {
        id.isEmpty || extra.contains(id) || model(id) != nil ? id : ""
    }

    /// The system prompt for a model: the line prompt, plus `/no_think` for models that think.
    public static func systemPrompt(for model: DeviceModel, _ prompt: String) -> String {
        model.noThink ? prompt + " /no_think" : prompt
    }

    /// The reply without any `<think>…</think>` block (and without an unfinished one at the end).
    public static func stripThinking(_ reply: String) -> String {
        var text = reply
        while let open = text.range(of: "<think>") {
            if let close = text.range(of: "</think>", range: open.upperBound ..< text.endIndex) {
                text.removeSubrange(open.lowerBound ..< close.upperBound)
            } else {
                text.removeSubrange(open.lowerBound ..< text.endIndex)
            }
        }
        // A reply that starts inside a block the chat template already opened.
        if let close = text.range(of: "</think>") {
            text.removeSubrange(text.startIndex ..< close.upperBound)
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
