/// Decides when Auto-detect has heard enough speech to choose a language, or to change it.
/// Audio is 16 kHz, mono. The detector is often wrong after 1 s of speech and dependable after 2 to 4 s,
/// so 1 s is only enough to confirm the language of the last session.
public struct LanguageDetection {
    private typealias Guess = (language: String, probability: Float)
    private static let second = 16000

    public private(set) var language: String?
    /// The latest check leaves the language in doubt, so drafts should wait.
    public private(set) var uncertain = true
    private var seed: String?
    private var audio = [Float]()
    private var voiced = 0, quiet = 0, nextCheck = second
    /// The latest answer in this phrase.
    private var last: Guess?
    /// Another language, named by the phrases just before this one, and their total confidence.
    private var rival: Guess?

    public init(seed: String? = nil) { self.seed = seed }

    /// Returns this phrase so far after 1, 2 and 4 s of speech. Pass the answer to `hear`.
    public mutating func append(_ frame: [Float], speech: Bool) -> [Float]? {
        if speech {
            quiet = 0
            voiced += frame.count
        } else {
            quiet += frame.count
            // The next speaker may use another language, so check each phrase on its own.
            if quiet >= 3584 && voiced > 0 && language != nil {
                endPhrase()
                uncertain = false
            }
            if quiet > 5120 { return nil }
        }
        audio += frame
        guard speech, voiced >= nextCheck else { return nil }
        nextCheck *= 2
        return audio
    }

    /// Takes the most likely language, or nil if there was no speech. Returns a newly chosen language.
    public mutating func hear(_ guess: (language: String, probability: Float)?) -> String? {
        let previous = last
        last = guess
        if let guess, guess.language != language {
            guard language == nil ? isFirst(guess) : replaces(guess, after: previous) else {
                uncertain = language == nil || guess.probability > 0.25
                if voiced >= 4 * Self.second { endPhrase() }
                return nil
            }
            restore(guess.language)
            return language
        }
        if guess != nil {
            rival = nil
            uncertain = false
        }
        if voiced >= 4 * Self.second { endPhrase() }
        return nil
    }

    private func isFirst(_ guess: Guess) -> Bool {
        guess.language == seed && guess.probability >= 0.3
            || voiced >= 2 * Self.second && guess.probability >= 0.65
            || voiced >= 4 * Self.second
    }

    /// A wrong change turns the captions to nonsense, so one unsure check is never enough.
    /// It takes a near-certain check, two checks of this phrase that agree, or agreement with earlier phrases.
    private func replaces(_ guess: Guess, after previous: Guess?) -> Bool {
        func total(_ other: Guess?) -> Float {
            other?.language == guess.language ? other!.probability + guess.probability : 0
        }
        return voiced >= 2 * Self.second && guess.probability >= 0.95 || total(previous) >= 1.5 || total(rival) >= 1.3
    }

    /// Start over with this language, or with none.
    public mutating func restore(_ language: String?) {
        self.language = language
        uncertain = language == nil
        seed = nil
        rival = nil
        last = nil
        endPhrase()
    }

    /// Each phrase counts once towards a change, with its latest answer.
    private mutating func endPhrase() {
        if let last, last.language != language {
            let total = rival?.language == last.language ? rival!.probability : 0
            rival = (last.language, total + last.probability)
        }
        last = nil
        audio = []
        voiced = 0
        nextCheck = Self.second
    }
}
