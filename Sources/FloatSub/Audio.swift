import ScreenCaptureKit
import AVFoundation
import os
import CaptionCore

final class Audio: NSObject, SCStreamOutput, SCStreamDelegate {
    /// Signals new audio. The clips wait in the queue, where a finished line replaces its draft.
    let feed = AsyncThrowingStream<Void, Error>.makeStream(bufferingPolicy: .bufferingNewest(1))
    private let queue = OSAllocatedUnfairLock(initialState: ClipQueue())
    struct Recognition: Sendable {
        let clip: Clip
        let text: String
        let language: String
        let outdated: @Sendable () -> Bool
    }

    /// Only one reader consumes the feed. Take the draft and its generation
    /// under the same lock so even a final arriving during recognition wins.
    func recognizeNext(using models: Models, source: String?) async throws -> Recognition? {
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

    private var stream: SCStream?
    private var resampler = SpeechResampler()
    private var phrases = Phrases()
    private var detector: SpeechDetector?

    func prepareDetector(in folder: URL? = nil) throws {
        guard let folder = folder ?? Bundle.main.url(forResource: "silero", withExtension: "mlmodelc")
        else { throw CocoaError(.fileNoSuchFile) }
        detector = try SpeechDetector(folder: folder)
    }

    static func requestDisplay() async throws -> SCDisplay {
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        guard let display = content.displays.first else { throw Failure("No display available.") }
        return display
    }

    func start(on display: SCDisplay) async throws {
        try prepareDetector()
        let config = SCStreamConfiguration()
        config.width = 2
        config.height = 2
        config.minimumFrameInterval = CMTime(value: 1, timescale: 1)
        config.capturesAudio = true
        config.excludesCurrentProcessAudio = true
        config.channelCount = 1
        config.sampleRate = 48000
        let filter = SCContentFilter(display: display, excludingWindows: [])
        let capture = SCStream(filter: filter, configuration: config, delegate: self)
        try capture.addStreamOutput(self, type: .audio, sampleHandlerQueue: DispatchQueue(label: "FloatSub.Audio"))
        stream = capture
        try await capture.startCapture()
    }

    func next() -> Clip? { queue.withLock { $0.next() } }

    func stop() async {
        feed.continuation.finish()
        try? await stream?.stopCapture()
        stream = nil
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        feed.continuation.finish(throwing: error)
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .audio, buffer.isValid, buffer.numSamples > 0,
              let description = buffer.formatDescription,
              let format = CMAudioFormatDescriptionGetStreamBasicDescription(description)?.pointee,
              let data = buffer.dataBuffer else { return }
        guard format.mSampleRate == 48000, format.mChannelsPerFrame == 1,
              format.mBitsPerChannel == 32, format.mFormatFlags & kAudioFormatFlagIsFloat != 0 else {
            feed.continuation.finish(throwing: Failure("Expected mono 48 kHz floating-point audio."))
            return
        }
        var floats = [Float](repeating: 0, count: buffer.numSamples)
        let status = floats.withUnsafeMutableBytes {
            CMBlockBufferCopyDataBytes(data, atOffset: 0, dataLength: $0.count, destination: $0.baseAddress!)
        }
        guard status == noErr else { return }
        receive(resampler.convert(floats))
    }

    func receive(_ mono: [Float]) {
        do {
            guard let detector else { throw CocoaError(.fileNoSuchFile) }
            try detector.process(mono) { frame, speech in
                enqueue(frame, speech: speech)
            }
        } catch {
            feed.continuation.finish(throwing: error)
        }
    }

    private func enqueue(_ frame: [Float], speech: Bool) {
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
