import ScreenCaptureKit
import AVFoundation
import os
import CaptionCore

final class Audio: NSObject, SCStreamOutput, SCStreamDelegate {
    /// Signals new audio. The clips wait in the queue, where a finished line replaces its draft.
    let feed = AsyncThrowingStream<Void, Error>.makeStream(bufferingPolicy: .bufferingNewest(1))
    private let queue = OSAllocatedUnfairLock(initialState: ClipQueue())
    var hasFinishedLine: Bool { queue.withLock { $0.hasFinished } }
    private var stream: SCStream?
    private var resampler = SpeechResampler()
    private var phrases = Phrases()

    static func requestDisplay() async throws -> SCDisplay {
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        guard let display = content.displays.first else { throw Failure("No display available.") }
        return display
    }

    func start(on display: SCDisplay) async throws {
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

    private func receive(_ mono: [Float]) {
        if let line = phrases.append(mono) {
            queue.withLock { $0.finish(line) }
        } else if let draft = phrases.draft() {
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
