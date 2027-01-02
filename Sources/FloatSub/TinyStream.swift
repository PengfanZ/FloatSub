import Foundation
import CaptionCore
import os

/// Detector frames arrive serially. Decode off the tap thread and drop superseded drafts.
/// Auto-detect can decode speculatively. Only publish after the language check.
final class TinyStream: @unchecked Sendable {
    typealias Load = @Sendable (_ language: String) async throws -> TinyDecoder
    private struct Queue {
        var lines = [(clip: Clip, text: String, language: String)]()
        var draft: (text: String, language: String)?
        var missing: MissingPack?
        var generation = 0
        var stopped = false
        var loading: Task<Void, Never>?
    }
    private let queue = OSAllocatedUnfairLock(initialState: Queue())
    private let worker = DispatchQueue(label: "FloatSub.TinyASR", qos: .userInitiated)
    private let feed = AsyncThrowingStream<Void, Error>.makeStream(bufferingPolicy: .bufferingNewest(1))
    private var phrases = Phrases()
    private var voiced = 0, quiet = 0, recent = [Float]()
    private var offered = ""
    private var decoder: TinyDecoder?
    private let auto: (detector: LanguageDetector, load: Load)?
    private var detection = LanguageDetection()
    private var loading = false, draining = false
    /// Keep 11–12 s while loading. Trim in batches to avoid a shift on every silent frame.
    private var held = [(frame: [Float], speech: Bool)]()

    init(_ decoder: TinyDecoder) {
        self.decoder = decoder
        auto = nil
    }

    private var remember = false
    /// Before the first confirmation, retain complete phrases in case the seed is wrong.
    /// Once confirmed, replay only the current unfinished phrase on a language switch.
    private var lastBoundary = 0
    private var pending = [(samples: [Float], text: String)]()
    private var replay = [(frame: [Float], speech: Bool)]()
    init(_ detector: LanguageDetector, speculative: TinyDecoder?, remember: Bool, load: @escaping Load) {
        decoder = speculative
        detection = LanguageDetection(seed: speculative?.language)
        self.remember = remember
        auto = (detector, load)
    }

    func enqueue(_ frame: [Float], speech: Bool) {
        worker.async { [self] in
            guard !queue.withLock({ $0.stopped }) else { return }
            do {
                identify(frame, speech: speech)
                if let decoder { return try process(frame, speech: speech, with: decoder) }
                held.append((frame, speech))
                if held.count > 375 { held.removeFirst(32) }
            } catch { stop(error) }
        }
    }

    private func identify(_ frame: [Float], speech: Bool) {
        guard let auto, !loading, let audio = detection.append(frame, speech: speech),
              let language = detection.hear(auto.detector.identify(audio)) else { return }
        if language == decoder?.language {
            save(language)
            for line in pending { publish(line.samples, line.text, language) }
            replay.removeFirst(min(lastBoundary, replay.count))
            pending.removeAll()
            return
        }
        if decoder != nil { held = replay }
        pending.removeAll()
        loading = true
        decoder = nil
        queue.withLock {
            $0.generation += 1
            $0.draft = nil
            $0.loading = Task { [self] in
                do {
                    let next = try await auto.load(language)
                    worker.async {
                        self.begin(next)
                        self.save(next.language)
                    }
                } catch {
                    guard let missing = error as? MissingPack, !Task.isCancelled else { return stop(error) }
                    worker.async { self.skip(missing) }
                }
            }
        }
    }

    private func save(_ language: String) {
        if remember && !queue.withLock({ $0.stopped }) { UserDefaults.standard.set(language, forKey: "lastSpeechLanguage") }
    }

    /// Without its pack, perhaps offline, another language's pack would only write nonsense.
    /// Say so and detect again: the language may change, or the connection may return.
    private func skip(_ missing: MissingPack) {
        guard !queue.withLock({ $0.stopped }) else { return }
        loading = false
        held = []
        detection.restore(nil)
        queue.withLock { $0.missing = missing }
        feed.continuation.yield()
        if draining { feed.continuation.finish() }
    }

    /// Decode what was said while the pack was loading, faster than it was spoken.
    private func begin(_ next: TinyDecoder) {
        guard !queue.withLock({ $0.stopped }) else { return }
        decoder = next
        loading = false
        queue.withLock { $0.missing = nil }
        replay = []
        phrases = Phrases()
        voiced = 0
        quiet = 0
        recent = []
        offered = ""
        let waiting = held
        held = []
        do {
            try next.reset()
            for (frame, speech) in waiting { try process(frame, speech: speech, with: next) }
        } catch { return stop(error) }
        if draining { feed.continuation.finish() }
    }

    private func process(_ frame: [Float], speech: Bool, with decoder: TinyDecoder) throws {
        let speculative = auto != nil && detection.language == nil
        // Keep the lead-in before speech. Dropping it can clip the first syllable on replay.
        if auto != nil {
            replay.append((frame, speech))
            if replay.count > 375 {
                replay.removeFirst(32)
                lastBoundary = max(0, lastBoundary - 32)
            }
        }
        let line = phrases.append(frame, speech: speech)
        if speech { voiced += frame.count; quiet = 0 } else { quiet += frame.count }
        recent = Array((recent + frame).suffix(2560))
        let ended = line != nil || (voiced > 0 && quiet >= 3584)
        let partial = decoder.push(frame)
        if ended {
            if let line {
                let final = decoder.finish()
                let text = Phrases.isPlausible(final, for: line) ? final : ""
                if speculative {
                    if pending.count == 2 { pending.removeFirst() }
                    pending.append((line, text))
                    lastBoundary = replay.count
                } else {
                    publish(line, text, decoder.language)
                }
            }
            if !speculative { replay.removeAll() }
            try decoder.reset()
            offered = ""
            voiced = 0
            quiet = min(quiet, 2560)
            if quiet > 0 { _ = decoder.push(Array(recent.suffix(quiet))) }
        } else if voiced > 0 && (auto == nil || !detection.uncertain) {
            let text = partial.replacingOccurrences(of: "...", with: "")
            let key = text.lowercased().filter { $0.isLetter || $0.isNumber }
            guard key.count > 1, key != offered else { return }
            offered = key
            queue.withLock { $0.draft = (text, decoder.language) }
            feed.continuation.yield()
        }
    }

    private func publish(_ samples: [Float], _ text: String, _ language: String) {
        queue.withLock {
            $0.generation += 1
            $0.draft = nil
            if $0.lines.count == 2 { $0.lines.removeFirst() }
            $0.lines.append((Clip(samples: samples, finished: true), text, language))
        }
        feed.continuation.yield()
    }

    func stop(_ error: Error? = nil) {
        queue.withLock {
            $0.stopped = true
            $0.loading?.cancel()
        }
        feed.continuation.finish(throwing: error)
    }

    func drain() {
        worker.async { [self] in
            draining = true
            if !loading { feed.continuation.finish() }
        }
    }

    func next() async throws -> Audio.Recognition? {
        var iterator = feed.stream.makeAsyncIterator()
        while !Task.isCancelled {
            let (final, draft, generation) = queue.withLock { q in
                let final = q.lines.isEmpty ? nil : q.lines.removeFirst()
                defer { if final == nil { q.draft = nil } }
                return (final, final == nil ? q.draft : nil, q.generation)
            }
            if let final {
                return Audio.Recognition(clip: final.clip, text: final.text, language: final.language, outdated: { false })
            }
            if let missing = queue.withLock({ q in defer { q.missing = nil }; return q.missing }) {
                return Audio.Recognition(clip: Clip(samples: [], finished: true), text: "", language: missing.language,
                                         outdated: { false }, missing: missing)
            }
            if let draft {
                return Audio.Recognition(clip: Clip(samples: [], finished: false), text: draft.text,
                    language: draft.language, outdated: { [queue] in queue.withLock { $0.generation != generation } },
                    newest: { [queue] in queue.withLock { q in
                        guard q.generation == generation else { return nil }
                        defer { q.draft = nil }
                        return q.draft?.text
                    } })
            }
            guard try await iterator.next() != nil else { return nil }
        }
        return nil
    }
}
