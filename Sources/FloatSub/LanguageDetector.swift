import CaptionCore
import Foundation
import TinyASR

/// Names the language being spoken. The model never changes after loading, so threads can share it.
final class LanguageDetector: @unchecked Sendable {
    private static let candidates = CaptionLanguage.spoken.map(\.id).joined(separator: ",")
    private let model: OpaquePointer

    init(model file: Data, vad: Data) throws {
        let loaded = file.withUnsafeBytes { tinylid_load($0.bindMemory(to: UInt8.self).baseAddress, $0.count) }
        guard let loaded else { throw CocoaError(.fileReadCorruptFile) }
        guard vad.withUnsafeBytes({ tinylid_set_vad(loaded, $0.bindMemory(to: UInt8.self).baseAddress, $0.count) }) == 0 else {
            tinylid_free(loaded)
            throw CocoaError(.fileReadCorruptFile)
        }
        model = loaded
    }

    deinit { tinylid_free(model) }

    /// The likeliest spoken language FloatSub knows, or nil without speech. A low probability can mean any other language.
    func identify(_ audio: [Float]) -> (language: String, probability: Float)? {
        var code = [CChar](repeating: 0, count: 32)
        var probability: Float = 0
        guard tinylid_detect(model, audio, audio.count, Self.candidates, &code, code.count, &probability) == 1 else { return nil }
        return (String(cString: code), probability)
    }
}
