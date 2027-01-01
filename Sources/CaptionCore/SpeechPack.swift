/// Fixed languages use a compact speech pack. Language detection uses the multilingual recognizer.
public enum SpeechPack {
    public static func filename(_ language: String) -> String? {
        switch language {
        case "en", "ru": return "en-ru-uk.tzf"
        case "es", "it", "pt": return "en-es-it-pt.tzf"
        case "ja": return "ja.tzf"
        case "zh": return "zh.tzf"
        case "ko": return "ko.tzf"
        case "yue": return "yue.tzf"
        case "fr", "de": return "fr-de.tzf"
        case "ar": return "ar.tzf"
        case "hi": return "hi-mr-ur.tzf"
        case "id": return "id-ms.tzf"
        case "vi": return "vi.tzf"
        case "th": return "th-lo.tzf"
        case "nl": return "nl-sv-no-da-is-af.tzf"
        case "pl": return "pl-cs-sk.tzf"
        case "tr": return "tr-az.tzf"
        default: return nil
        }
    }
}
