/// Decides when Auto-detect has heard enough speech to choose a language, or to change it.
/// On real recordings the detector was unreliable after 1 s of speech and dependable after 2 to 4 s.
public struct LanguageDetection {
    /// After 2, 4 and 8 s of speech at 16 kHz. The last check takes the best guess.
    private static let checks = [32000, 64000, 128000]
    private static let later = 64000
    private static let sure: Float = 0.8
    /// Total confidence of the checks in a row that it takes to change the language.
    private static let agreed: Float = 1

    public private(set) var language: String?
    private var audio = [Float]()
    private var voiced = 0
    private var quiet = 0
    private var check = 0
    /// Another language, heard in the latest checks, and their total confidence.
    private var rival: (language: String, probability: Float)?

    public init() {}

    /// Returns the speech so far when it is time to identify it. Pass the answer to `hear`.
    public mutating func append(_ frame: [Float], speech: Bool) -> [Float]? {
        audio += frame
        guard speech else {
            quiet += frame.count
            // Shorten pauses to 640 ms, so silence and music never pile up.
            if quiet > 10240 {
                let end = audio.count - 5120
                audio.removeSubrange(end - frame.count..<end)
            }
            return nil
        }
        quiet = 0
        voiced += frame.count
        return voiced >= (language == nil ? Self.checks[check] : Self.later) ? audio : nil
    }

    /// Takes the most likely language, or nil if there was no speech. Returns a newly chosen language.
    public mutating func hear(_ guess: (language: String, probability: Float)?) -> String? {
        guard let guess else {
            rival = nil
            restart()
            return nil
        }
        if language == nil {
            guard guess.probability >= Self.sure || check == Self.checks.count - 1 else {
                check += 1
                return nil
            }
        } else {
            restart()
            guard guess.language != language else {
                rival = nil
                return nil
            }
            // One wrong check must not interrupt the captions.
            guard let heard = rival, heard.language == guess.language else {
                rival = guess
                return nil
            }
            let total = heard.probability + guess.probability
            rival?.probability = total
            guard total >= Self.agreed else { return nil }
        }
        language = guess.language
        rival = nil
        restart()
        return language
    }

    private mutating func restart() {
        audio = []
        voiced = 0
        quiet = 0
        check = 0
    }
}
