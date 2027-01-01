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
            let start = ContinuousClock.now
            if translate { try await models.prepare { print(String(localized: $0)) } }
            print("Models ready after", start.duration(to: .now))
            let recognitionStart = ContinuousClock.now
            let line: (text: String, language: String)
            if let file {
                line = try await transcribe(readClip(file), source: input == "auto" ? nil : input)
                print("TinyASR took", recognitionStart.duration(to: .now))
            } else {
                line = try await capturePhrase(input)
            }
            guard !line.text.isEmpty else { throw Failure("No speech recognized.") }
            if file != nil { print(line.language, line.text) }
            for code in outputs {
                let target = CaptionLanguage.subtitles.first { $0.id == code }
                var dialogue = Dialogue()
                let translationStart = ContinuousClock.now
                if let prompt = dialogue.prompt(for: line.text, source: line.language, target: target) {
                    var text = ""
                    for try await translation in models.translate(prompt) { text = translation.text }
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

    /// The whole clip at once. Without a source, the first answer from the language detector counts.
    private func transcribe(_ clip: [Float], source: String?) async throws -> (text: String, language: String) {
        var language = source
        if language == nil { language = try await TinyAssets.detector().identify(clip)?.language }
        guard let language else { throw Failure("No speech recognized.") }
        let decoder = try await TinyAssets.load(language)
        for start in stride(from: 0, to: clip.count, by: 512) { _ = decoder.push(Array(clip[start..<min(start + 512, clip.count)])) }
        return (decoder.finish(), language)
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

    private func capturePhrase(_ source: String) async throws -> (text: String, language: String) {
        let audio = Audio()
        do {
            let stream = try await models.session(source: source, translate: false) { _ in }
            audio.streaming = stream
            try await audio.start()
            print("Listening")
            fflush(stdout)
            let timeout = Task {
                try await Task.sleep(for: .seconds(12))
                stream?.stop(Failure("No speech detected in 12 seconds."))
            }
            defer { timeout.cancel() }
            while let line = try await stream?.next() {
                guard line.clip.finished, !line.text.isEmpty else { continue }
                await audio.stop()
                print("Captured", line.clip.samples.count, "samples")
                return (line.text, line.language)
            }
            throw Failure("Capture ended early.")
        } catch {
            await audio.stop()
            throw error
        }
    }
}

extension Session {
    /// File-only replay for regression tests and demo timelines. Never opens an audio tap.
    func replay(_ file: URL, input: String, output: String) async {
        busy = true
        stopping = true
        do {
            let source = CaptionLanguage.spoken.first { $0.id == input }
            guard source != nil || input == "auto",
                  let target = CaptionLanguage.subtitles.first(where: { $0.id == output }) else {
                throw CocoaError(.fileReadInvalidFileName)
            }
            let samples = try readClip(file) + Array(repeating: Float.zero, count: 12800)
            let audio = Audio()
            audio.streaming = try await models.session(source: source?.id, translate: true) { _ in }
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
                                            "translation": captions.translation, "status": String(localized: self.status)]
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

extension Models {
    /// File replay uses isolated history so measuring a wrong guess cannot affect live captions.
    static var replaySeed: String? { ProcessInfo.processInfo.environment["FLOATSUB_SEED_LANGUAGE"] }
}
