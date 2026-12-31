import Foundation

public struct CaptionLanguage: Identifiable, Sendable {
    public let id: String
    public let name: String
    public let sample: String

    private init(_ id: String, _ name: String, _ sample: String) {
        self.id = id
        self.name = name
        self.sample = sample
    }

    public static let japanese = CaptionLanguage("ja", "Japanese", "明日は東京に行きます。")
    public static let english = CaptionLanguage("en", "English", "I'm going to Tokyo tomorrow.")
    public static let simplified = CaptionLanguage("zh-Hans", "Simplified Chinese (简体中文)", "我明天去东京。")
    public static let traditional = CaptionLanguage("zh-Hant", "Traditional Chinese (繁體中文)", "我明天去東京。")
    private static let chinese = CaptionLanguage("zh", "Chinese", "我明天去东京。")
    private static let others: [CaptionLanguage] = [
        .init("ko", "Korean", "내일 도쿄에 갑니다."),
        .init("yue", "Cantonese", "我聽日去東京。"),
        .init("es", "Spanish", "Mañana voy a Tokio."),
        .init("fr", "French", "Demain, je vais à Tokyo."),
        .init("de", "German", "Morgen fahre ich nach Tokio."),
        .init("it", "Italian", "Domani vado a Tokyo."),
        .init("pt", "Portuguese", "Amanhã vou a Tóquio."),
        .init("ru", "Russian", "Завтра я еду в Токио."),
        .init("ar", "Arabic", "سأذهب إلى طوكيو غدًا."),
        .init("hi", "Hindi", "मैं कल टोक्यो जा रहा हूँ।"),
        .init("id", "Indonesian", "Besok saya pergi ke Tokyo."),
        .init("vi", "Vietnamese", "Ngày mai tôi đi Tokyo."),
        .init("th", "Thai", "พรุ่งนี้ฉันจะไปโตเกียว"),
        .init("nl", "Dutch", "Morgen ga ik naar Tokio."),
        .init("pl", "Polish", "Jutro jadę do Tokio."),
        .init("tr", "Turkish", "Yarın Tokyo’ya gidiyorum."),
        .init("uk", "Ukrainian", "Завтра я їду до Токіо.")
    ]

    public static let spoken = [japanese, english, chinese] + others.filter { $0.id != "uk" }
    public static let subtitles = [simplified, traditional, english, japanese] + others

    public static func sourceName(_ code: String) -> String {
        spoken.first { $0.id == code }?.name
            ?? Locale(identifier: "en").localizedString(forLanguageCode: code)
            ?? "spoken"
    }

    /// The subtitle language to start with, from the Mac's preferred languages.
    public static func firstSubtitles(for preferences: [String]) -> String {
        // English comes first because macOS returns the first choice when nothing matches.
        Bundle.preferredLocalizations(from: ["en"] + subtitles.map(\.id), forPreferences: preferences).first ?? "en"
    }

    /// The name to show in the app. Prompts keep the English `name`.
    public static func displayName(_ code: String, in language: String) -> String {
        if language.hasPrefix("en") { return (spoken + subtitles).first { $0.id == code }?.name ?? sourceName(code) }
        return Locale(identifier: language).localizedString(forIdentifier: code) ?? sourceName(code)
    }
}
