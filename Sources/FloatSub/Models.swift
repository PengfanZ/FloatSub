import Foundation
import CryptoKit
import WhisperKit
import CaptionCore
import llama

actor Models {
    private let base = URL.applicationSupportDirectory.appending(path: "FloatSub")
    private let variant = "openai_whisper-large-v3-v20240930_turbo_632MB"
    private let filename = "Qwen3-4B-Q4_K_M.gguf"
    private var whisper: WhisperKit?
    private var translator: Translator?

    func hasCachedFiles() -> Bool {
        guard let path = try? String(contentsOf: base.appending(path: "whisper-path"), encoding: .utf8),
              FileManager.default.fileExists(atPath: path) else { return false }
        let tokenizer = base.appending(path: "models/openai/whisper-large-v3")
        return [base.appending(path: filename), tokenizer.appending(path: "tokenizer.json"),
                tokenizer.appending(path: "tokenizer_config.json"), tokenizer.appending(path: "config.json")]
            .allSatisfy { FileManager.default.fileExists(atPath: $0.path) }
    }

    func prepare(translation: Bool = true, status: @Sendable (LocalizedStringResource) async -> Void) async throws {
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        if whisper == nil {
            let marker = base.appending(path: "whisper-path")
            let folder: URL
            if let path = try? String(contentsOf: marker, encoding: .utf8),
               FileManager.default.fileExists(atPath: path) {
                folder = URL(fileURLWithPath: path)
            } else {
                await status("Downloading Whisper Turbo…")
                folder = try await WhisperKit.download(variant: variant, downloadBase: base)
            }
            try Task.checkCancellation()
            await status("Loading Whisper · first run may take minutes")
            let config = WhisperKitConfig(modelFolder: folder.path, tokenizerFolder: base,
                                          verbose: false, load: true, download: false)
            let qwen = base.appending(path: filename)
            if translation && translator == nil && FileManager.default.fileExists(atPath: qwen.path) {
                // Native Qwen setup can overlap Core ML loading when both files are local.
                async let recognition = WhisperKit(config)
                translator = try Translator(qwen)
                whisper = try await recognition
            } else {
                whisper = try await WhisperKit(config)
            }
            try folder.path.write(to: marker, atomically: true, encoding: .utf8)
        }
        try Task.checkCancellation()
        if translation && translator == nil {
            let file = base.appending(path: filename)
            if !FileManager.default.fileExists(atPath: file.path) {
                await status("Downloading Qwen3 · 2.5 GB…")
                let url = URL(string: "https://huggingface.co/Qwen/Qwen3-4B-GGUF/resolve/main/" + filename)!
                let (temp, response) = try await URLSession.shared.download(from: url)
                guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                    throw Failure("Qwen download failed. Check the connection and retry.")
                }
                await status("Verifying Qwen3…")
                let handle = try FileHandle(forReadingFrom: temp)
                defer { try? handle.close() }
                var hash = SHA256()
                while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty {
                    try Task.checkCancellation()
                    hash.update(data: chunk)
                }
                let digest = hash.finalize().map { String(format: "%02x", $0) }.joined()
                guard digest == "7485fe6f11af29433bc51cab58009521f205840f5b4ae3a32fa7f92e8534fdf5" else {
                    throw Failure("Incomplete or changed Qwen model. Retry the download.")
                }
                try FileManager.default.moveItem(at: temp, to: file)
            }
            await status("Loading Qwen3…")
            translator = try Translator(file)
        }
    }

    func recognize(_ clip: [Float], source: String?) async throws -> (text: String, language: String) {
        guard let whisper else { throw Failure("Whisper unavailable.") }
        let options = DecodingOptions(language: source, temperatureFallbackCount: 0,
                                      sampleLength: 96, detectLanguage: source == nil, skipSpecialTokens: true)
        let results: [TranscriptionResult] = try await whisper.transcribe(audioArray: Phrases.padded(clip), decodeOptions: options)
        let line = results.flatMap(\.segments).filter { $0.noSpeechProb < 0.65 }
            .map(\.text).joined().trimmingCharacters(in: .whitespacesAndNewlines)
        return (Phrases.isPlausible(line, for: clip) ? line : "", source ?? results.first?.language ?? "und")
    }

    /// The translation as it is written. It ends with a complete one, unless the line became outdated.
    /// An update to a draft keeps the draft's wording where it still fits.
    nonisolated func translate(_ prompt: String, updatingDraft: Bool = false,
                               unless outdated: @escaping @Sendable () -> Bool = { false })
        -> AsyncThrowingStream<Translation, Error> {
        AsyncThrowingStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let work = Task {
                do {
                    try await generate(prompt, updatingDraft: updatingDraft, unless: outdated) { continuation.yield($0) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in work.cancel() }
        }
    }

    private func generate(_ prompt: String, updatingDraft: Bool, unless outdated: () -> Bool,
                          onText: (Translation) -> Void) throws {
        guard let translator else { throw Failure("Qwen unavailable.") }
        try translator.generate(prompt, updatingDraft: updatingDraft, unless: outdated, onText: onText)
    }
}

struct Translation: Sendable {
    let text: String
    let complete: Bool
}

// Only accessed through the Models actor, which serializes access to the native context.
private final class Translator {
    let model: OpaquePointer
    let context: OpaquePointer
    private var cachedPrompt = [llama_token]()
    private var shown = [llama_token]()

    init(_ file: URL) throws {
        llama_backend_init()
        var params = llama_model_default_params()
        params.n_gpu_layers = 99
        guard let loaded = llama_model_load_from_file(file.path, params) else {
            throw Failure("Cannot load Qwen3.")
        }
        var settings = llama_context_default_params()
        settings.n_ctx = 2048
        settings.n_batch = 2048
        guard let ctx = llama_init_from_model(loaded, settings) else {
            llama_model_free(loaded)
            throw Failure("Cannot allocate translation memory.")
        }
        model = loaded
        context = ctx
    }

    deinit {
        llama_free(context)
        llama_model_free(model)
        llama_backend_free()
    }

    func generate(_ prompt: String, updatingDraft: Bool, unless outdated: () -> Bool,
                  onText: (Translation) -> Void) throws {
        let vocab = llama_model_get_vocab(model)
        var tokens = [llama_token](repeating: 0, count: 1900)
        let count = llama_tokenize(vocab, prompt, Int32(prompt.utf8.count), &tokens, 1900, false, true)
        guard count > 0, let sampler = llama_sampler_init_greedy() else {
            throw Failure("Could not prepare subtitle text.")
        }
        defer { llama_sampler_free(sampler) }
        // Keep only the identical prompt prefix. Drop all generated tokens and
        // always decode the last prompt token to obtain fresh logits.
        let promptTokens = Array(tokens.prefix(Int(count)))
        let memory = llama_get_memory(context)
        var shared = zip(cachedPrompt, promptTokens.dropLast()).prefix { $0 == $1 }.count
        if shared == 0 || !llama_memory_seq_rm(memory, 0, Int32(shared), -1) {
            llama_memory_clear(memory, true)
            shared = 0
        }
        // Cancellation or a failed decode must never advertise an unevaluated prefix.
        cachedPrompt = []
        var length = count - Int32(shared)
        if !updatingDraft { shown = [] }
        var wording = SteadyWording(shown)
        var written = [llama_token]()
        var bytes = [UInt8]()
        var buffer = [CChar](repeating: 0, count: 1024)
        for _ in 0..<112 {
            try Task.checkCancellation()
            if outdated() { return }
            let result = tokens.withUnsafeMutableBufferPointer {
                llama_decode(context, llama_batch_get_one($0.baseAddress?.advanced(by: shared), length))
            }
            guard result == 0 else { throw Failure("Qwen could not decode the subtitle.") }
            cachedPrompt = promptTokens
            shared = 0
            let best = llama_sampler_sample(sampler, context, -1)
            let scores = llama_get_logits_ith(context, -1)
            let token = wording.pick(best: best) { scores?[Int($0)] ?? 0 }
            if llama_vocab_is_eog(vocab, token) { break }
            let size = llama_token_to_piece(vocab, token, &buffer, 1024, 0, false)
            guard size >= 0 else { throw Failure("Invalid translation output.") }
            bytes.append(contentsOf: buffer.prefix(Int(size)).map { UInt8(bitPattern: $0) })
            if buffer.prefix(Int(size)).contains(10), bytes.count > 2 { break }
            // A character can span two tokens, so wait until the text is valid.
            if let text = String(bytes: bytes, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
                onText(Translation(text: text, complete: false))
            }
            // The overlay keeps the older draft until the new one is longer.
            written.append(token)
            if written.count > shown.count { shown = written }
            tokens[0] = token
            length = 1
        }
        shown = written
        let text = String(decoding: bytes, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        onText(Translation(text: text, complete: true))
    }
}
