import Foundation
#if canImport(llama) && SPEAK_ON_DEVICE_LLM
import llama
#endif

struct OnDevicePhraseResult: Sendable {
    let phrases: [String]
    let latencyMs: Int
    let modelName: String
}

enum OnDeviceLLMError: LocalizedError {
    case frameworkUnavailable
    case modelFileMissing
    case failedToLoadModel
    case failedToCreateContext
    case decodeFailed
    case invalidJSONOutput(String)

    var errorDescription: String? {
        switch self {
        case .frameworkUnavailable: return "llama.xcframework is not linked for this architecture."
        case .modelFileMissing: return "Bundled GGUF model not found in app resources."
        case .failedToLoadModel: return "Failed to load GGUF weights into memory."
        case .failedToCreateContext: return "Failed to allocate llama.cpp context."
        case .decodeFailed: return "On-device inference decode failed."
        case .invalidJSONOutput(let raw): return "Model returned non-JSON output: \(raw.prefix(80))"
        }
    }
}

/// Runs the fine-tuned distil labs LFM2.5 GGUF model 100% locally on-device using llama.cpp + Metal.
/// DISABLED for the Nemotron/Nebius build: compiled only when the SPEAK_ON_DEVICE_LLM flag is set
/// (and llama.xcframework + the GGUF are re-added to the target). Archived in backup/.
actor OnDeviceLLMService {
    /// Verbatim system prompt the LFM2.5 model was trained and evaluated with.
    static let systemPrompt: String = """
    You are an assistive communication phrase suggester for a person with ALS who communicates by eye tracking.

    Given an input in one of two modes:
    - Mode: respond — generate 8 likely spoken responses to what the conversation partner just said. Cover a realistic range of intents (e.g., yes/accept, no/decline, a specific choice or preference, maybe/later, a follow-up question, a polite reaction, and a clarifying or alternative option).
    - Mode: initiate — generate 8 natural spoken conversation starters for the chosen topic (and context, if given). Cover practical needs, polite requests, feelings, and open-ended prompts relevant to that topic.

    Rules:
    1. Output a valid JSON object with a single key "phrases" containing an array of exactly 8 distinct strings: {"phrases": ["...", ...]}.
    2. Write every phrase in natural, concise first-person spoken English (typically 2 to 10 words) that an adult would actually say out loud via text-to-speech.
    3. Never sound like an AI assistant. Never repeat or paraphrase the same intent twice.
    4. Output ONLY the raw JSON object, with no markdown code fences or extra text.
    """

    /// Candidate bundled GGUF filenames in priority order (1.2B primary, 350M automatic fallback if swapped in).
    private static let candidateModels: [String] = [
        "speak-aac-1.2b-iter2-Q4_K_M",
        "speak-aac-1.2b-iter2-Q8_0",
        "speak-aac-1.2b-iter1-Q4_K_M",
        "speak-aac-350m-iter1-Q8_0",
        "speak-aac-350m-iter1-Q4_K_M",
    ]

    private var activeModelName: String = "none"
    private var isLoaded: Bool = false

#if canImport(llama) && SPEAK_ON_DEVICE_LLM
    private var model: OpaquePointer?
    private var context: OpaquePointer?
    private var vocab: OpaquePointer?
    private var batch: llama_batch?
#endif

    deinit {
#if canImport(llama) && SPEAK_ON_DEVICE_LLM
        if let batch { llama_batch_free(batch) }
        if let context { llama_free(context) }
        if let model { llama_model_free(model) }
        llama_backend_free()
#endif
    }

    static func locateBundledModelURL() -> (url: URL, name: String)? {
        for name in candidateModels {
            if let url = Bundle.main.url(forResource: name, withExtension: "gguf") {
                return (url, name)
            }
        }
        // Fallback: pick any .gguf bundled in main resources
        if let urls = Bundle.main.urls(forResourcesWithExtension: "gguf", subdirectory: nil),
           let first = urls.first {
            return (first, first.deletingPathExtension().lastPathComponent)
        }
        return nil
    }

    func loadedModelName() -> String? {
        isLoaded ? activeModelName : nil
    }

    func preload() throws -> String {
#if canImport(llama) && SPEAK_ON_DEVICE_LLM
        if isLoaded { return activeModelName }
        guard let found = Self.locateBundledModelURL() else {
            throw OnDeviceLLMError.modelFileMissing
        }

        llama_backend_init()

        var mparams = llama_model_default_params()
#if targetEnvironment(simulator)
        mparams.n_gpu_layers = 0
#else
        mparams.n_gpu_layers = 99
#endif

        guard let loadedModel = llama_model_load_from_file(found.url.path, mparams) else {
            throw OnDeviceLLMError.failedToLoadModel
        }

        let threads = Int32(max(2, min(6, ProcessInfo.processInfo.processorCount - 2)))
        var cparams = llama_context_default_params()
        cparams.n_ctx = 1024
        cparams.n_batch = 512
        cparams.n_threads = threads
        cparams.n_threads_batch = threads

        guard let loadedContext = llama_init_from_model(loadedModel, cparams) else {
            llama_model_free(loadedModel)
            throw OnDeviceLLMError.failedToCreateContext
        }

        self.model = loadedModel
        self.context = loadedContext
        self.vocab = llama_model_get_vocab(loadedModel)
        self.batch = llama_batch_init(512, 0, 1)
        self.activeModelName = found.name
        self.isLoaded = true
        return found.name
#else
        throw OnDeviceLLMError.frameworkUnavailable
#endif
    }

    func generatePhrases(
        mode: String,
        partner: String? = nil,
        topic: String? = nil,
        contextLine: String? = nil,
        regenerated: Bool = false
    ) throws -> OnDevicePhraseResult {
#if canImport(llama) && SPEAK_ON_DEVICE_LLM
        if !isLoaded {
            _ = try preload()
        }
        guard let context, let vocab, var batch = self.batch else {
            throw OnDeviceLLMError.failedToCreateContext
        }

        let userPrompt = Self.buildUserPrompt(
            mode: mode,
            partner: partner,
            topic: topic,
            contextLine: contextLine
        )
        // Exact LFM2.5 ChatML template verified against adapter chat_template.jinja
        let formattedPrompt =
            "<|im_start|>system\n\(Self.systemPrompt)<|im_end|>\n" +
            "<|im_start|>user\n\(userPrompt)<|im_end|>\n" +
            "<|im_start|>assistant\n"

        let t0 = CFAbsoluteTimeGetCurrent()

        llama_memory_clear(llama_get_memory(context), true)

        let promptTokens = Self.tokenize(vocab: vocab, text: formattedPrompt, addSpecial: true, parseSpecial: true)
        guard !promptTokens.isEmpty else {
            throw OnDeviceLLMError.decodeFailed
        }

        batch.n_tokens = 0
        for (idx, tok) in promptTokens.enumerated() {
            Self.batchAdd(&batch, token: tok, pos: Int32(idx), logits: idx == promptTokens.count - 1)
        }
        if llama_decode(context, batch) != 0 {
            throw OnDeviceLLMError.decodeFailed
        }

        let sparams = llama_sampler_chain_default_params()
        guard let sampler = llama_sampler_chain_init(sparams) else {
            throw OnDeviceLLMError.decodeFailed
        }
        defer { llama_sampler_free(sampler) }

        if regenerated {
            llama_sampler_chain_add(sampler, llama_sampler_init_top_p(0.9, 1))
            llama_sampler_chain_add(sampler, llama_sampler_init_temp(0.65))
            llama_sampler_chain_add(sampler, llama_sampler_init_dist(UInt32.random(in: 1...UInt32.max)))
        } else {
            llama_sampler_chain_add(sampler, llama_sampler_init_greedy())
        }

        var nCur = Int32(promptTokens.count)
        let maxNewTokens: Int32 = 190
        var generatedBytes: [CChar] = []
        var output = ""

        for _ in 0..<maxNewTokens {
            let nextToken = llama_sampler_sample(sampler, context, batch.n_tokens - 1)
            if llama_vocab_is_eog(vocab, nextToken) {
                break
            }

            let piece = Self.tokenToPiece(vocab: vocab, token: nextToken)
            generatedBytes.append(contentsOf: piece)
            if let decoded = String(validatingUTF8: generatedBytes + [0]) {
                output.append(decoded)
                generatedBytes.removeAll(keepingCapacity: true)
            }

            // Early exit as soon as complete JSON object closes cleanly
            if output.contains("]}") && output.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix("}") {
                break
            }

            batch.n_tokens = 0
            Self.batchAdd(&batch, token: nextToken, pos: nCur, logits: true)
            nCur += 1

            if llama_decode(context, batch) != 0 {
                break
            }
        }
        self.batch = batch

        if !generatedBytes.isEmpty {
            output.append(String(cString: generatedBytes + [0]))
        }

        let latencyMs = Int((CFAbsoluteTimeGetCurrent() - t0) * 1000)
        let phrases = try Self.parsePhrases(from: output)
        return OnDevicePhraseResult(phrases: phrases, latencyMs: latencyMs, modelName: activeModelName)
#else
        throw OnDeviceLLMError.frameworkUnavailable
#endif
    }

    // MARK: - Prompt & JSON Helpers

    private static func buildUserPrompt(
        mode: String,
        partner: String?,
        topic: String?,
        contextLine: String?
    ) -> String {
        var lines = ["Mode: \(mode)"]
        if mode == "respond" {
            if let ctx = contextLine?.trimmingCharacters(in: .whitespacesAndNewlines), !ctx.isEmpty {
                lines.append("Context: \(ctx)")
            }
            let p = partner?.trimmingCharacters(in: .whitespacesAndNewlines)
            lines.append("Partner: \((p?.isEmpty == false) ? p! : "How are you doing right now?")")
        } else {
            let t = topic?.trimmingCharacters(in: .whitespacesAndNewlines)
            lines.append("Topic: \((t?.isEmpty == false) ? t! : "Small Talk")")
            if let ctx = contextLine?.trimmingCharacters(in: .whitespacesAndNewlines), !ctx.isEmpty {
                lines.append("Context: \(ctx)")
            }
        }
        return lines.joined(separator: "\n")
    }

    private struct PhrasePayload: Decodable {
        let phrases: [String]
    }

    private static func parsePhrases(from raw: String) throws -> [String] {
        var cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let start = cleaned.firstIndex(of: "{"), let end = cleaned.lastIndex(of: "}") {
            cleaned = String(cleaned[start...end])
        }
        guard let data = cleaned.data(using: .utf8),
              let payload = try? JSONDecoder().decode(PhrasePayload.self, from: data) else {
            throw OnDeviceLLMError.invalidJSONOutput(raw)
        }
        var unique: [String] = []
        var seen = Set<String>()
        for phrase in payload.phrases {
            let text = phrase.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            let key = text.lowercased()
            if !seen.contains(key) {
                seen.insert(key)
                unique.append(text)
            }
            if unique.count == 8 { break }
        }
        guard !unique.isEmpty else {
            throw OnDeviceLLMError.invalidJSONOutput(raw)
        }
        return unique
    }

#if canImport(llama) && SPEAK_ON_DEVICE_LLM
    private static func batchAdd(_ batch: inout llama_batch, token: llama_token, pos: llama_pos, logits: Bool) {
        let idx = Int(batch.n_tokens)
        batch.token[idx] = token
        batch.pos[idx] = pos
        batch.n_seq_id[idx] = 1
        batch.seq_id[idx]![0] = 0
        batch.logits[idx] = logits ? 1 : 0
        batch.n_tokens += 1
    }

    private static func tokenize(
        vocab: OpaquePointer,
        text: String,
        addSpecial: Bool,
        parseSpecial: Bool
    ) -> [llama_token] {
        let utf8 = Array(text.utf8)
        let maxTokens = Int32(utf8.count + 16)
        let buffer = UnsafeMutablePointer<llama_token>.allocate(capacity: Int(maxTokens))
        defer { buffer.deallocate() }

        let count = text.withCString { cStr in
            llama_tokenize(vocab, cStr, Int32(utf8.count), buffer, maxTokens, addSpecial, parseSpecial)
        }
        guard count > 0 else { return [] }
        return Array(UnsafeBufferPointer(start: buffer, count: Int(count)))
    }

    private static func tokenToPiece(vocab: OpaquePointer, token: llama_token) -> [CChar] {
        var cap: Int32 = 16
        var buf = [CChar](repeating: 0, count: Int(cap))
        let n = buf.withUnsafeMutableBufferPointer { ptr in
            llama_token_to_piece(vocab, token, ptr.baseAddress, cap, 0, false)
        }
        if n < 0 {
            cap = -n
            buf = [CChar](repeating: 0, count: Int(cap))
            let n2 = buf.withUnsafeMutableBufferPointer { ptr in
                llama_token_to_piece(vocab, token, ptr.baseAddress, cap, 0, false)
            }
            return n2 > 0 ? Array(buf.prefix(Int(n2))) : []
        }
        return n > 0 ? Array(buf.prefix(Int(n))) : []
    }
#endif
}
