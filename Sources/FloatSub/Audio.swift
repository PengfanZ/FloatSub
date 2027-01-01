import Foundation
import os
import CaptionCore

final class Audio {
    /// Signals new audio. The clips wait in the queue, where a finished line replaces its draft.
    let feed = AsyncThrowingStream<Void, Error>.makeStream(bufferingPolicy: .bufferingNewest(1))
    var streaming: TinyStream?
    private let queue = OSAllocatedUnfairLock(initialState: ClipQueue())
    struct Recognition: Sendable {
        let clip: Clip
        let text: String
        let language: String
        let outdated: @Sendable () -> Bool
        var newest: (@Sendable () -> String?)? = nil
    }

    /// Only one reader consumes the feed. Take the draft and its generation
    /// under the same lock so even a final arriving during recognition wins.
    func recognizeNext(using models: Models, source: String?) async throws -> Recognition? {
        if let streaming { return try await streaming.next(using: models) }
        var iterator = feed.stream.makeAsyncIterator()
        while !Task.isCancelled {
            let (clip, generation) = queue.withLock { ($0.next(), $0.finishedCount) }
            guard let clip else {
                guard try await iterator.next() != nil else { return nil }
                continue
            }
            let line = try await models.recognize(clip.samples, source: source)
            if !clip.finished && clip.accepts(line.text) {
                queue.withLock { $0.recognizedDraft(for: generation) }
            }
            return Recognition(clip: clip, text: line.text, language: line.language) { [queue] in
                !clip.finished && queue.withLock { $0.finishedCount != generation }
            }
        }
        return nil
    }

    private var system: SystemAudio?
    private let sound = OSAllocatedUnfairLock(initialState: false)
    /// Stays false while every sample is zero, which is also all that arrives without permission.
    var heardSound: Bool { sound.withLock { $0 } }
    private var resampler = SpeechResampler()
    private var phrases = Phrases()
    private var detector: SpeechDetector?

    func prepareDetector(in folder: URL? = nil) throws {
        guard let folder = folder ?? Bundle.main.url(forResource: "silero", withExtension: "mlmodelc")
        else { throw CocoaError(.fileNoSuchFile) }
        detector = try SpeechDetector(folder: folder)
    }

    /// Opens and closes a tap, so macOS asks for access before a long model download.
    static func requestAccess() async throws {
        let system = SystemAudio(receive: { _ in }, fail: { _ in })
        defer { system.stop() }
        try system.start()
    }

    func start() async throws {
        try prepareDetector()
        let system = SystemAudio(receive: { [weak self] samples in
            guard let self else { return }
            if samples.contains(where: { $0 != 0 }) { self.sound.withLock { $0 = true } }
            self.receive(self.resampler.convert(samples))
        }, fail: { [feed, streaming] in streaming?.stop($0); feed.continuation.finish(throwing: $0) })
        self.system = system
        try system.start()
    }

    func next() -> Clip? { queue.withLock { $0.next() } }

    func stop() async {
        streaming?.stop()
        feed.continuation.finish()
        system?.stop()
        system = nil
    }

    func receive(_ mono: [Float]) {
        do {
            guard let detector else { throw CocoaError(.fileNoSuchFile) }
            try detector.process(mono) { frame, speech in
                enqueue(frame, speech: speech)
            }
        } catch {
            streaming?.stop(error)
            feed.continuation.finish(throwing: error)
        }
    }

    private func enqueue(_ frame: [Float], speech: Bool) {
        if let streaming { streaming.enqueue(frame, speech: speech); return }
        if let line = phrases.append(frame, speech: speech) {
            queue.withLock { $0.finish(line) }
        } else if let draft = phrases.draft(hasRecognizedText: queue.withLock { $0.hasRecognizedText }) {
            queue.withLock { $0.update(draft) }
        } else {
            return
        }
        feed.continuation.yield()
    }
}

struct Failure: LocalizedError {
    let errorDescription: String?
    init(_ message: String.LocalizationValue) { errorDescription = String(localized: message) }
}
