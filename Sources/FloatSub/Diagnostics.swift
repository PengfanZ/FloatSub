import AVFoundation
import CaptionCore

extension Session {
    /// Only explicit command-line checks exit the app. Never log live dialogue.
    func runCheck(file: URL?) async {
        busy = true
        stopping = true
        do {
            let clip: [Float]
            if let file {
                clip = try readClip(file)
            } else {
                clip = try await capturePhrase()
            }
            let engine = models
            let start = ContinuousClock.now
            try await engine.prepare { print($0) }
            print("Models ready after", start.duration(to: .now))
            if await engine.hasCachedFiles() {
                let restart = ContinuousClock.now
                try await engine.prepare { _ in }
                print("Reusing loaded models took", restart.duration(to: .now))
            }
            let recognitionStart = ContinuousClock.now
            let line = try await engine.recognize(clip)
            print("Whisper took", recognitionStart.duration(to: .now))
            guard !line.isEmpty else { throw Failure("No speech recognized.") }
            if file != nil { print("JA", line) }
            for english in [false, true] {
                var dialogue = Dialogue()
                let translationStart = ContinuousClock.now
                let text = try await engine.translate(dialogue.prompt(for: line, english: english))
                print(english ? "English took" : "Chinese took", translationStart.duration(to: .now))
                guard !text.isEmpty else { throw Failure("Empty translation.") }
                if file != nil { print(english ? "EN" : "ZH", text) }
                show(line, text)
                try await Task.sleep(for: .seconds(2))
                guard overlayVisible && overlayPassesClicks else { throw Failure("Overlay unavailable or blocking clicks.") }
            }
            try await Task.sleep(for: .seconds(4))
            guard !overlayVisible else { throw Failure("Overlay did not expire.") }
            print("Recognition, both translations and overlay passed.")
            exit(0)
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
            try await audio.start(on: Audio.requestDisplay())
            print("Listening")
            fflush(stdout)
            let timeout = Task {
                try await Task.sleep(for: .seconds(12))
                audio.feed.continuation.finish(throwing: Failure("No speech detected in 12 seconds."))
            }
            defer { timeout.cancel() }
            var iterator = audio.feed.stream.makeAsyncIterator()
            guard let clip = try await iterator.next() else { throw Failure("Capture ended early.") }
            await audio.stop()
            print("Captured", clip.count, "samples")
            return clip
        } catch {
            await audio.stop()
            throw error
        }
    }
}
