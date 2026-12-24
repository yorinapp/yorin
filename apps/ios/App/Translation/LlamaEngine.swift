import Foundation
import llama
import TranslationCore
import TranslationRuntime
#if canImport(UIKit)
    import UIKit
#endif

// llama.cpp release b13568 (ggml-org/llama.cpp), built by scripts/llama-cpp.sh. iOS pins b13568; Android pins
// b13649. Only the pieces below are used: model load, chat template, tokenize, decode, sample, free.

/// Runs one local GGUF model at a time. The model loads on the first request, is freed after 45 seconds without one
/// and on a memory warning, so the reader or player closing gives the memory back soon after.
actor LlamaEngine {
    static let shared = LlamaEngine()

    enum Failure: Error, LocalizedError {
        case loadFailed, contextFailed, promptTooLong, decodeFailed
        var errorDescription: String? {
            switch self {
            case .loadFailed: "The model couldn't be loaded. Try deleting and downloading it again."
            case .contextFailed: "Not enough memory to run the model. Close other apps and try again."
            case .promptTooLong: "This text is too long for the model."
            case .decodeFailed: "The model stopped unexpectedly."
            }
        }
    }

    private var model: OpaquePointer?
    private var context: OpaquePointer?
    private var loadedID: String?
    private var idle: Task<Void, Never>?
    private var observer: NSObjectProtocol?
    private var backendReady = false

    private init() {}

    var isLoaded: Bool {
        model != nil
    }

    /// Frees the model now (it reloads on the next request).
    func unload() {
        idle?.cancel()
        idle = nil
        if let context {
            llama_free(context)
        }
        if let model {
            llama_model_free(model)
        }
        context = nil
        model = nil
        loadedID = nil
    }

    func chat(
        _ def: DeviceModel, path: String, turns: [SmallModel.Turn], maxTokens: Int
    ) throws -> String {
        idle?.cancel()
        defer { scheduleUnload() }
        try load(def, path: path)
        guard let model, let context else { throw Failure.loadFailed }
        let vocab = llama_model_get_vocab(model)

        let prompt = Self.prompt(model: model, def: def, turns: turns)
        var tokens = try Self.tokenize(vocab, prompt)
        let room = def.iosContext - tokens.count - 1
        guard room > 16 else { throw Failure.promptTooLong }
        let limit = min(maxTokens, room)

        llama_memory_clear(llama_get_memory(context), true)
        var chain = llama_sampler_chain_default_params()
        chain.no_perf = true
        let sampler = llama_sampler_chain_init(chain)
        // Greedy, with a penalty on tokens among the last 64 generated (Gemma 3 1B loops on one word without it).
        llama_sampler_chain_add(sampler, llama_sampler_init_penalties(
            llama_vocab_n_tokens(vocab), Int32(SmallModel.penaltyWindow), SmallModel.repeatPenalty, 0, 0
        ))
        llama_sampler_chain_add(sampler, llama_sampler_init_greedy())
        defer { llama_sampler_free(sampler) }

        // The prompt, in pieces no bigger than the batch.
        let step = 512
        var start = 0
        while start < tokens.count {
            try Task.checkCancellation()
            let n = min(step, tokens.count - start)
            let status = tokens.withUnsafeMutableBufferPointer { buffer in
                llama_decode(context, llama_batch_get_one(buffer.baseAddress! + start, Int32(n)))
            }
            guard status == 0 else { throw Failure.decodeFailed }
            start += n
        }

        var bytes: [UInt8] = []
        var piece = [CChar](repeating: 0, count: 256)
        for _ in 0 ..< limit {
            try Task.checkCancellation()
            var token = llama_sampler_sample(sampler, context, -1)
            if llama_vocab_is_eog(vocab, token) {
                break
            }
            let n = llama_token_to_piece(vocab, token, &piece, Int32(piece.count), 0, false)
            if n > 0 {
                bytes.append(contentsOf: piece[0 ..< Int(n)].map { UInt8(bitPattern: $0) })
            }
            let status = withUnsafeMutablePointer(to: &token) { pointer in
                llama_decode(context, llama_batch_get_one(pointer, 1))
            }
            guard status == 0 else { throw Failure.decodeFailed }
        }
        let reply = String(decoding: bytes, as: UTF8.self)
        #if DEBUG
            // Simulator check: the last prompt and reply, next to the result file.
            let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            try? "PROMPT (\(tokens.count) tokens):\n\(prompt)\n\nREPLY (\(bytes.count) bytes):\n\(reply)\n"
                .write(to: docs.appendingPathComponent("last-reply.txt"), atomically: true, encoding: .utf8)
        #endif
        return reply
    }

    // MARK: Loading

    private func load(_ def: DeviceModel, path: String) throws {
        if loadedID == def.id, model != nil {
            return
        }
        unload()
        if !backendReady {
            backendReady = true
            llama_log_set({ _, _, _ in }, nil)
            llama_backend_init()
            #if canImport(UIKit)
                observer = NotificationCenter.default.addObserver(
                    forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: nil
                ) { _ in Task { await LlamaEngine.shared.unload() } }
            #endif
        }
        var mp = llama_model_default_params()
        // The simulator has no usable GPU for this: the CPU runs it there.
        #if targetEnvironment(simulator)
            mp.n_gpu_layers = 0
        #else
            mp.n_gpu_layers = 99
        #endif
        guard let loaded = llama_model_load_from_file(path, mp) else { throw Failure.loadFailed }
        var cp = llama_context_default_params()
        cp.n_ctx = UInt32(def.iosContext)
        cp.n_batch = 512
        cp.n_ubatch = 512
        let threads = Int32(max(2, min(6, ProcessInfo.processInfo.activeProcessorCount - 2)))
        cp.n_threads = threads
        cp.n_threads_batch = threads
        guard let ctx = llama_init_from_model(loaded, cp) else {
            llama_model_free(loaded)
            throw Failure.contextFailed
        }
        model = loaded
        context = ctx
        loadedID = def.id
    }

    private func scheduleUnload() {
        idle = Task { [weak self] in
            try? await Task.sleep(for: .seconds(45))
            guard !Task.isCancelled else { return }
            await self?.unload()
        }
    }

    // MARK: Prompt

    /// The model's own chat template through `llama_chat_apply_template`; a hand-written one when the template is
    /// missing or not one llama.cpp knows.
    private static func prompt(model: OpaquePointer, def: DeviceModel, turns: [SmallModel.Turn]) -> String {
        let template = llama_model_chat_template(model, nil)
        let roles = turns.map { strdup($0.role.rawValue) }
        let contents = turns.map { strdup($0.text) }
        defer { (roles + contents).forEach { free($0) } }
        var messages = zip(roles, contents)
            .map { llama_chat_message(role: UnsafePointer($0), content: UnsafePointer($1)) }
        var capacity = turns.reduce(0) { $0 + $1.text.utf8.count } * 2 + 512
        for _ in 0 ..< 2 {
            var buffer = [CChar](repeating: 0, count: capacity)
            let n = llama_chat_apply_template(template, &messages, messages.count, true, &buffer, Int32(capacity))
            if n < 0 {
                break
            }
            if Int(n) > capacity {
                capacity = Int(n) + 1; continue
            }
            return String(decoding: buffer[0 ..< Int(n)].map { UInt8(bitPattern: $0) }, as: UTF8.self)
        }
        // A hand-written template when the model's is missing or not one llama.cpp knows.
        let gemma = def.id.hasPrefix("gemma")
        var text = ""
        for (i, turn) in turns.enumerated() {
            if gemma {
                // Gemma has no system role: it leads the first user turn.
                let role = turn.role == .assistant ? "model" : "user"
                let lead = turn
                    .role == .system ? "" : (i == 1 && turns[0].role == .system ? turns[0].text + "\n\n" : "")
                if turn.role != .system {
                    text += "<start_of_turn>\(role)\n\(lead)\(turn.text)<end_of_turn>\n"
                }
            } else {
                text += "<|im_start|>\(turn.role.rawValue)\n\(turn.text)<|im_end|>\n"
            }
        }
        return text + (gemma ? "<start_of_turn>model\n" : "<|im_start|>assistant\n")
    }

    private static func tokenize(_ vocab: OpaquePointer?, _ text: String) throws -> [llama_token] {
        let length = Int32(text.utf8.count)
        let needed = -llama_tokenize(vocab, text, length, nil, 0, true, true)
        guard needed > 0 else { throw Failure.promptTooLong }
        var tokens = [llama_token](repeating: 0, count: Int(needed))
        let n = llama_tokenize(vocab, text, length, &tokens, needed, true, true)
        guard n > 0 else { throw Failure.promptTooLong }
        return Array(tokens[0 ..< Int(n)])
    }
}

/// A `LocalLLM` for one downloaded model, on the shared engine.
struct LlamaChat: LocalLLM {
    let model: DeviceModel
    let path: String

    func chat(turns: [SmallModel.Turn], maxTokens: Int) async throws -> String {
        try await LlamaEngine.shared.chat(model, path: path, turns: turns, maxTokens: maxTokens)
    }
}
