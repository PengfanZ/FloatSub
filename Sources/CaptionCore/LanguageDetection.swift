/// Check early, then require stronger evidence for replacing an active decoder.
/// Audio is 16 kHz, mono. Pause boundaries reset the evidence for the next speaker.
public struct LanguageDetection {
    public private(set) var language: String?
    private var audio = [Float]()
    private var voiced = 0, quiet = 0, nextCheck = 16000
    private var last: (language: String, probability: Float)?
    private var seed: String?
    public private(set) var uncertain = true
    public init(seed: String? = nil) { self.seed = seed }

    public mutating func append(_ frame: [Float], speech: Bool) -> [Float]? {
        if speech {
            quiet = 0
            voiced += frame.count
        } else {
            quiet += frame.count
            if quiet >= 3584 && voiced > 0 {
                if language != nil {
                    restart()
                    uncertain = false
                }
            }
            if quiet > 5120 { return nil }
        }
        audio += frame
        guard speech, voiced >= nextCheck else { return nil }
        nextCheck *= 2
        return audio
    }

    public mutating func hear(_ guess: (language: String, probability: Float)?) -> String? {
        guard let guess else {
            last = nil
            if voiced >= 64000 { restart() }
            return nil
        }
        let agrees = last?.language == guess.language
        let strong = guess.probability >= 0.88
        let consistent = agrees && guess.probability + (last?.probability ?? 0) >= 0.85
        last = guess
        if guess.language == language {
            uncertain = false
            if voiced >= 64000 { restart() }
            return nil
        }
        let supportedSeed = guess.language == seed && guess.probability >= 0.30
        let initial = language == nil && (supportedSeed ||
            (voiced >= 32000 && guess.probability >= 0.65) || voiced >= 64000)
        uncertain = language == nil || guess.probability > 0.25
        guard strong || consistent || initial else {
            if voiced >= 64000 { restart() }
            return nil
        }
        seed = nil
        language = guess.language
        uncertain = false
        restart()
        return guess.language
    }

    public mutating func restore(_ old: String?) {
        language = old
        uncertain = old == nil
        restart()
        seed = nil
    }

    private mutating func restart() {
        voiced = 0
        audio = []
        nextCheck = 16000
        last = nil
    }
}
