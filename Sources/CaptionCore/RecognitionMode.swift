public enum RecognitionMode: String, Sendable {
    case fast, hybrid, qwen

    public func effective(source: String?) -> Self {
        source == nil ? .qwen : self
    }

    public var needsQwenASR: Bool { self != .fast }
}
