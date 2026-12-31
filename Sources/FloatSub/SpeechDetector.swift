import CoreML
import Foundation

/// Silero v6 consumes 32 ms of new 16 kHz audio and the last 4 ms of context.
/// Each capture session has its own recurrent state, used on one serial queue.
final class SpeechDetector {
    private let model: MLModel
    private let input: MLMultiArray
    private var hidden: MLMultiArray
    private var cell: MLMultiArray
    private var pending = [Float]()
    private var active = false

    init(folder: URL) throws {
        let config = MLModelConfiguration()
        config.computeUnits = .cpuOnly
        model = try MLModel(contentsOf: folder, configuration: config)
        input = try MLMultiArray(shape: [1,576], dataType: .float32)
        hidden = try MLMultiArray(shape: [1,128], dataType: .float32)
        cell = try MLMultiArray(shape: [1,128], dataType: .float32)
        for tensor in [input, hidden, cell] {
            tensor.dataPointer.initializeMemory(as: Float.self, repeating: 0, count: tensor.count)
        }
    }

    func process(_ samples: [Float], onFrame: ([Float], Bool) -> Void) throws {
        pending.append(contentsOf: samples)
        while pending.count >= 512 {
            let frame = Array(pending.prefix(512))
            pending.removeFirst(512)
            let data = input.dataPointer.assumingMemoryBound(to: Float.self)
            data.advanced(by: 64).update(from: frame, count: 512)
            let features = try MLDictionaryFeatureProvider(dictionary: [
                "audio_input": input, "hidden_state": hidden, "cell_state": cell
            ])
            let out = try model.prediction(from: features)
            guard let h = out.featureValue(for: "new_hidden_state")?.multiArrayValue,
                  let c = out.featureValue(for: "new_cell_state")?.multiArrayValue,
                  let probability = out.featureValue(for: "vad_output")?.multiArrayValue?[0].floatValue
            else { throw CocoaError(.coderReadCorrupt) }
            hidden = h
            cell = c
            data.update(from: data.advanced(by: 512), count: 64)
            active = probability >= (active ? 0.30 : 0.50)
            onFrame(frame, active)
        }
    }
}
