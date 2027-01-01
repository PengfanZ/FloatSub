import Foundation
import TinyASR

/// Not safe to share. TinyStream uses it on one queue after loading.
final class TinyDecoder: @unchecked Sendable {
    private let models: OpaquePointer
    private var session: OpaquePointer
    let language: String
    private var committed: [Word] = []
    private var lastPartialWords: [Word] = []

    init(model: URL, vad: URL, language: String) throws {
        var err = [CChar](repeating: 0, count: 512)
        guard let m = tinyasr_load_file(model.path, vad.path, &err, 512) else {
            throw NSError(domain: "TinyDecoder", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: String(cString: err)])
        }
        tinyasr_set_threads(m, 4)
        guard let s = tinyasr_session_new(m, language, nil, 0, 0, &err, 512) else {
            tinyasr_free(m)
            throw NSError(domain: "TinyDecoder", code: 2,
                          userInfo: [NSLocalizedDescriptionKey: String(cString: err)])
        }
        models = m; session = s; self.language = language
    }

    deinit { tinyasr_session_free(session); tinyasr_free(models) }

    func push(_ frame: [Float]) -> String {
        guard let raw = tinyasr_session_push(session, frame, frame.count),
              let events = parse(raw) else { return currentText() }
        apply(events); return currentText()
    }

    func finish() -> String {
        guard let raw = tinyasr_session_finish(session),
              let events = parse(raw) else { return currentText() }
        apply(events); lastPartialWords = []
        return currentText()
    }

    func reset() throws {
        var err = [CChar](repeating: 0, count: 512)
        guard let next = tinyasr_session_new(models, language, nil, 0, 0, &err, 512) else {
            throw NSError(domain: "TinyDecoder", code: 3,
                          userInfo: [NSLocalizedDescriptionKey: String(cString: err)])
        }
        tinyasr_session_free(session)
        session = next
        committed = []
        lastPartialWords = []
    }

    private struct Word: Decodable {
        let text: String
        let join: Bool?
    }

    private struct Event: Decodable {
        let type: String
        let words: [Word]?
        let open: [Word]?
        let tail: [Word]?
    }

    private func parse(_ raw: UnsafePointer<CChar>) -> [Event]? {
        let data = Data(bytes: raw, count: strlen(raw))
        return try? JSONDecoder().decode([Event].self, from: data)
    }

    private func apply(_ events: [Event]) {
        for event in events {
            switch event.type {
            case "commit":
                if let words = event.words { committed.append(contentsOf: words) }
                lastPartialWords = []
            case "replace":
                if let words = event.words { committed = words }
                lastPartialWords = []
            case "partial":
                lastPartialWords = (event.open ?? []) + (event.tail ?? [])
            default: break
            }
        }
    }

    private func currentText() -> String {
        (committed + lastPartialWords).reduce(into: "") { line, word in
            if !line.isEmpty && word.join != true { line += " " }
            line += word.text
        }
    }
}
