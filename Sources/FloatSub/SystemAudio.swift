import AVFoundation
import CoreAudio

/// Delivers the sound of every app as mono 48 kHz samples. It taps audio and never the screen:
/// while any app captures the display, even only for its sound, protected video can go blank.
final class SystemAudio {
    private static let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 1)!
    private static let system = AudioObjectID(kAudioObjectSystemObject)
    private let receive: ([Float]) -> Void
    private let fail: (Error) -> Void
    // Core Audio waits for the IO queue, so stopping from that queue or doing slow work there would stall it.
    private let control = DispatchQueue(label: "floatsub.audio.control")
    private let io = DispatchQueue(label: "floatsub.audio.io", qos: .userInteractive)
    private let output = DispatchQueue(label: "floatsub.audio.output")
    private var tap = AudioObjectID(kAudioObjectUnknown)
    private var device = AudioObjectID(kAudioObjectUnknown)
    private var callback: AudioDeviceIOProcID?
    private var rate = 0.0
    private var outputChanged: AudioObjectPropertyListenerBlock?

    /// Calls both closures on a private serial queue.
    init(receive: @escaping ([Float]) -> Void, fail: @escaping (Error) -> Void) {
        self.receive = receive
        self.fail = fail
    }

    func start() throws {
        try control.sync {
            try open()
            let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.reopen() }
            var address = Self.address(kAudioHardwarePropertyDefaultOutputDevice)
            try Self.check(AudioObjectAddPropertyListenerBlock(Self.system, &address, control, listener))
            outputChanged = listener
        }
    }

    func stop() {
        control.sync {
            if let outputChanged {
                var address = Self.address(kAudioHardwarePropertyDefaultOutputDevice)
                AudioObjectRemovePropertyListenerBlock(Self.system, &address, control, outputChanged)
            }
            outputChanged = nil
            close()
        }
    }

    private func reopen() {
        guard outputChanged != nil else { return }
        close()
        do { try open() } catch { output.async { self.fail(error) } }
    }

    private func open() throws {
        let description = CATapDescription(monoGlobalTapButExcludeProcesses: [])
        description.isPrivate = true
        description.muteBehavior = .unmuted
        try Self.check(AudioHardwareCreateProcessTap(description, &tap))
        try Self.check(AudioHardwareCreateAggregateDevice([
            kAudioAggregateDeviceNameKey: "FloatSub",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: description.uuid.uuidString]]
        ] as CFDictionary, &device))

        var stream = try tapFormat()
        rate = stream.mSampleRate
        // Headphones can change their sample rate during a call. Destroying the tap removes this listener.
        var address = Self.address(kAudioTapPropertyFormat)
        try Self.check(AudioObjectAddPropertyListenerBlock(tap, &address, control) { [weak self] _, _ in
            guard let self, let now = try? self.tapFormat(), now.mSampleRate != self.rate else { return }
            self.reopen()
        })
        guard let source = AVAudioFormat(streamDescription: &stream),
              let converter = AVAudioConverter(from: source, to: Self.format)
        else { throw Self.failure(kAudioHardwareUnsupportedOperationError) }

        try Self.check(AudioDeviceCreateIOProcIDWithBlock(&callback, device, io) { [weak self] _, input, _, _, _ in
            guard let self,
                  let borrowed = AVAudioPCMBuffer(pcmFormat: source, bufferListNoCopy: input),
                  borrowed.frameLength > 0,
                  let buffer = borrowed.copy() as? AVAudioPCMBuffer else { return }
            self.output.async { self.convert(buffer, using: converter) }
        })
        try Self.check(AudioDeviceStart(device, callback))
    }

    private func tapFormat() throws -> AudioStreamBasicDescription {
        var stream = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout.size(ofValue: stream))
        var address = Self.address(kAudioTapPropertyFormat)
        try Self.check(AudioObjectGetPropertyData(tap, &address, 0, nil, &size, &stream))
        return stream
    }

    private func close() {
        if let callback {
            AudioDeviceStop(device, callback)
            AudioDeviceDestroyIOProcID(device, callback)
        }
        callback = nil
        if device != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(device) }
        device = AudioObjectID(kAudioObjectUnknown)
        if tap != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tap) }
        tap = AudioObjectID(kAudioObjectUnknown)
    }

    private func convert(_ buffer: AVAudioPCMBuffer, using converter: AVAudioConverter) {
        let ratio = Self.format.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up)) + 64
        guard let converted = AVAudioPCMBuffer(pcmFormat: Self.format, frameCapacity: capacity) else { return }
        var pending: AVAudioPCMBuffer? = buffer
        var error: NSError?
        converter.convert(to: converted, error: &error) { _, status in
            defer { pending = nil }
            status.pointee = pending == nil ? .noDataNow : .haveData
            return pending
        }
        if let error { return fail(error) }
        guard let samples = converted.floatChannelData, converted.frameLength > 0 else { return }
        receive(Array(UnsafeBufferPointer(start: samples[0], count: Int(converted.frameLength))))
    }

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    private static func check(_ status: OSStatus) throws {
        guard status == noErr else { throw failure(status) }
    }

    private static func failure(_ status: OSStatus) -> Failure {
        Failure("Couldn’t capture system audio (error \(String(status))).")
    }
}
