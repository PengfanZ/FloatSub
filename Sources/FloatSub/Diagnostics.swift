import AVFoundation
import CaptionCore

extension Session {
    /// Only explicit command-line checks exit the app. Never log live dialogue.
    func runCheck(file: URL?, input: String = "ja", outputs: [String] = ["zh-Hans", "en"]) async {
        busy = true
        stopping = true
        do {
            guard input == "auto" || CaptionLanguage.spoken.contains(where: { $0.id == input }),
                  outputs.allSatisfy({ code in code == "original" || CaptionLanguage.subtitles.contains { $0.id == code } })
            else { throw Failure("Unknown audio or subtitle language.") }
            let translate = outputs.contains { $0 != "original" && $0 != input }
            let clip: [Float]
            if let file {
                clip = try readClip(file)
            } else {
                clip = try await capturePhrase()
            }
            let engine = models
            let start = ContinuousClock.now
            try await engine.prepare(translation: translate) { print(String(localized: $0)) }
            print("Models ready after", start.duration(to: .now))
            if await engine.hasCachedFiles() {
                let restart = ContinuousClock.now
                try await engine.prepare(translation: translate) { _ in }
                print("Reusing loaded models took", restart.duration(to: .now))
            }
            let recognitionStart = ContinuousClock.now
            let line = try await engine.recognize(clip, source: input == "auto" ? nil : input)
            print("Qwen3-ASR took", recognitionStart.duration(to: .now))
            guard !line.text.isEmpty else { throw Failure("No speech recognized.") }
            if file != nil { print(line.language, line.text) }
            for code in outputs {
                let target = CaptionLanguage.subtitles.first { $0.id == code }
                var dialogue = Dialogue()
                let translationStart = ContinuousClock.now
                if let prompt = dialogue.prompt(for: line.text, source: line.language, target: target) {
                    var text = ""
                    for try await translation in engine.translate(prompt) { text = translation.text }
                    print(code, "took", translationStart.duration(to: .now))
                    guard !text.isEmpty else { throw Failure("Empty translation.") }
                    if file != nil { print(code, text) }
                    show(line.text, text)
                } else {
                    show("", line.text)
                }
                try await Task.sleep(for: .seconds(2))
                guard overlayVisible && overlayPassesClicks else { throw Failure("Overlay unavailable or blocking clicks.") }
            }
            try await Task.sleep(for: .seconds(4))
            guard !overlayVisible else { throw Failure("Overlay did not expire.") }
            print("Caption and overlay checks passed.")
            exit(0)
        } catch {
            print(error.localizedDescription)
            exit(1)
        }
    }

    /// Replay 10 ms blocks. This measures the first usable source text, excluding model startup,
    /// translation, rendering and contention from other phrases.
    func checkDraft(_ file: URL, input: String) async {
        busy = true
        stopping = true
        do {
            guard input == "auto" || CaptionLanguage.spoken.contains(where: { $0.id == input })
            else { throw Failure("Unknown audio language.") }
            let audio = try readClip(file)
            try await models.prepare(translation: false) { _ in }
            let capture = Audio()
            try capture.prepareDetector()
            let start = ContinuousClock.now
            for offset in stride(from: 0, to: audio.count, by: 160) {
                let end = min(offset + 160, audio.count)
                let deadline = start.advanced(by: .microseconds(end * 1_000_000 / 16000))
                try await Task.sleep(until: deadline, clock: .continuous)
                capture.receive(Array(audio[offset..<end]))
                guard let clip = capture.next() else { continue }
                if clip.finished { break }
                let line = try await models.recognize(clip.samples, source: input == "auto" ? nil : input)
                guard clip.accepts(line.text) else { continue }
                print("Audio at draft:", end * 1000 / 16000, "ms")
                print("First source draft after", start.duration(to: .now), line.language, line.text)
                exit(0)
            }
            throw Failure("No usable draft in the first phrase.")
        } catch {
            print(error.localizedDescription)
            exit(1)
        }
    }

    private func readClip(_ url: URL) throws -> [Float] {
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        guard format.channelCount == 1, format.sampleRate == 16000,
              file.length > 0, file.length <= 480000,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(file.length))
        else { throw Failure("Expected mono 16 kHz audio up to 30 seconds.") }
        try file.read(into: buffer)
        guard let samples = buffer.floatChannelData else { throw Failure("No audio data.") }
        return Array(UnsafeBufferPointer(start: samples[0], count: Int(buffer.frameLength)))
    }

    private func capturePhrase() async throws -> [Float] {
        let audio = Audio()
        do {
            try await audio.start()
            print("Listening")
            fflush(stdout)
            let timeout = Task {
                try await Task.sleep(for: .seconds(12))
                audio.feed.continuation.finish(throwing: Failure("No speech detected in 12 seconds."))
            }
            defer { timeout.cancel() }
            var iterator = audio.feed.stream.makeAsyncIterator()
            var line: [Float]?
            while line == nil {
                guard try await iterator.next() != nil else { throw Failure("Capture ended early.") }
                while line == nil, let clip = audio.next() { line = clip.finished ? clip.samples : nil }
            }
            guard let clip = line else { throw Failure("Capture ended early.") }
            await audio.stop()
            print("Captured", clip.count, "samples")
            return clip
        } catch {
            await audio.stop()
            throw error
        }
    }
}

extension Session {
    /// File-only replay for regression tests and demo timelines. Never opens an audio tap.
    func replay(_ file: URL, input: String, output: String, engine: String) async {
        busy = true
        stopping = true
        do {
            guard let mode = RecognitionMode(rawValue: engine),
                  let source = CaptionLanguage.spoken.first(where: { $0.id == input }),
                  let target = CaptionLanguage.subtitles.first(where: { $0.id == output }) else {
                throw CocoaError(.fileReadInvalidFileName)
            }
            let samples = try readClip(file) + Array(repeating: Float.zero, count: 12800)
            let audio = Audio()
            audio.streaming = try await models.session(source: input, mode: mode, translate: true) { _ in }
            try audio.prepareDetector()
            var captions = Captions()
            var received = false
            let start = ContinuousClock.now
            let feeder = Task.detached(priority: .userInitiated) {
                for end in stride(from: 160, through: samples.count, by: 160) {
                    try await Task.sleep(until: start.advanced(by: .milliseconds(end / 16)), tolerance: .zero, clock: .continuous)
                    audio.receive(Array(samples[end-160..<end]))
                }
                audio.streaming?.drain()
                audio.feed.continuation.finish()
            }
            defer { feeder.cancel() }
            try await present(audio, source: source, target: target, translateDrafts: true) { change in
                let old = captions
                change(&captions)
                guard old != captions else { return }
                received = received || !captions.translation.isEmpty
                let elapsed = start.duration(to: .now).components
                let ms = Double(elapsed.seconds) * 1000 + Double(elapsed.attoseconds) / 1e15
                let event: [String: Any] = ["ms": ms, "previous": captions.previous, "source": captions.source,
                                            "translation": captions.translation]
                if let bytes = try? JSONSerialization.data(withJSONObject: event) {
                    print(String(decoding: bytes, as: UTF8.self))
                }
            }
            try await feeder.value
            exit(received ? 0 : 1)
        } catch {
            fputs("Replay failed: \(error)\n", stderr)
            exit(1)
        }
    }
}
