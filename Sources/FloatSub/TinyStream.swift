import Foundation
import CaptionCore
import os

/// Detector frames arrive serially. Decode off the tap thread and drop superseded drafts.
final class TinyStream: @unchecked Sendable {
    private struct Queue {
        var lines = [(Clip, String)]()
        var draft: String?
        var generation = 0
        var stopped = false
    }
    private let queue = OSAllocatedUnfairLock(initialState: Queue())
    private let worker = DispatchQueue(label: "FloatSub.TinyASR", qos: .userInitiated)
    private let decoder: TinyDecoder
    private let hybrid: Bool
    private let language: String
    private let feed = AsyncThrowingStream<Void, Error>.makeStream(bufferingPolicy: .bufferingNewest(1))
    private var phrases = Phrases()
    private var voiced = 0, quiet = 0, recent = [Float]()
    private var offered = ""

    init(_ decoder: TinyDecoder, hybrid: Bool) {
        self.decoder = decoder
        language = decoder.language
        self.hybrid = hybrid
    }

    func enqueue(_ frame: [Float], speech: Bool) {
        worker.async { [self] in
            guard !queue.withLock({ $0.stopped }) else { return }
            do { try process(frame, speech: speech) }
            catch { stop(error) }
        }
    }

    private func process(_ frame: [Float], speech: Bool) throws {
        let line = phrases.append(frame, speech: speech)
        if speech { voiced += frame.count; quiet = 0 } else { quiet += frame.count }
        recent = Array((recent + frame).suffix(2560))
        let ended = line != nil || (voiced > 0 && quiet >= 3584)
        if hybrid, let line { publish(line, "") }
        let partial = decoder.push(frame)
        if ended {
            if !hybrid, let line {
                let final = decoder.finish()
                publish(line, Phrases.isPlausible(final, for: line) ? final : "")
            }
            try decoder.reset()
            offered = ""
            voiced = 0
            quiet = min(quiet, 2560)
            if quiet > 0 { _ = decoder.push(Array(recent.suffix(quiet))) }
        } else if voiced > 0 {
            let text = partial.replacingOccurrences(of: "...", with: "")
            let key = text.lowercased().filter { $0.isLetter || $0.isNumber }
            guard key.count > 1, key != offered else { return }
            offered = key
            queue.withLock { $0.draft = text }
            feed.continuation.yield()
        }
    }

    private func publish(_ samples: [Float], _ text: String) {
        queue.withLock {
            $0.generation += 1
            $0.draft = nil
            if $0.lines.count == 2 { $0.lines.removeFirst() }
            $0.lines.append((Clip(samples: samples, finished: true), text))
        }
        feed.continuation.yield()
    }

    func stop(_ error: Error? = nil) {
        queue.withLock { $0.stopped = true }
        feed.continuation.finish(throwing: error)
    }

    func drain() {
        worker.async { [self] in feed.continuation.finish() }
    }

    func next(using models: Models) async throws -> Audio.Recognition? {
        var iterator = feed.stream.makeAsyncIterator()
        while !Task.isCancelled {
            let (final, draft, generation) = queue.withLock { q -> ((Clip,String)?, String?, Int) in
                if !q.lines.isEmpty { return (q.lines.removeFirst(), nil, q.generation) }
                defer { q.draft = nil }
                return (nil, q.draft, q.generation)
            }
            if let (clip,text) = final {
                let result = hybrid ? try await models.recognize(clip.samples, source: language).text : text
                return Audio.Recognition(clip: clip, text: result, language: language, outdated: { false })
            }
            if let draft {
                return Audio.Recognition(clip: Clip(samples: [], finished: false), text: draft,
                    language: language, outdated: { [queue] in queue.withLock { $0.generation != generation } },
                    newest: { [queue] in queue.withLock { q in
                        guard q.generation == generation else { return nil }
                        defer { q.draft = nil }
                        return q.draft
                    } })
            }
            guard try await iterator.next() != nil else { return nil }
        }
        return nil
    }
}
