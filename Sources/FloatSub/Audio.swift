import Foundation
import os
import CaptionCore

final class Audio {
    var streaming: TinyStream?
    struct Recognition: Sendable {
        let clip: Clip
        let text: String
        let language: String
        let outdated: @Sendable () -> Bool
        var newest: (@Sendable () -> String?)? = nil
        /// Set instead of any text when this language can't be captioned yet.
        var missing: MissingPack? = nil
    }

    private var system: SystemAudio?
    private let sound = OSAllocatedUnfairLock(initialState: false)
    /// Stays false while every sample is zero, which is also all that arrives without permission.
    var heardSound: Bool { sound.withLock { $0 } }
    private var resampler = SpeechResampler()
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
        }, fail: { [streaming] in streaming?.stop($0) })
        self.system = system
        try system.start()
    }

    func stop() async {
        streaming?.stop()
        system?.stop()
        system = nil
    }

    func receive(_ mono: [Float]) {
        do {
            guard let detector else { throw CocoaError(.fileNoSuchFile) }
            try detector.process(mono) { frame, speech in
                streaming?.enqueue(frame, speech: speech)
            }
        } catch {
            streaming?.stop(error)
        }
    }
}

struct Failure: LocalizedError {
    let errorDescription: String?
    init(_ message: String.LocalizationValue) { errorDescription = String(localized: message) }
}
