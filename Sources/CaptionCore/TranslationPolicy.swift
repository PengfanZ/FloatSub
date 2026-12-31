/// The source can be displayed immediately, even when its meaning is still changing.
public enum CaptionAction: Equatable, Sendable {
    case original
    case pending
    case translate(String)
}

extension Dialogue {
    public static let defaultTranslateDrafts = true

    /// Only a finished utterance belongs in the next line's context.
    public mutating func action(for text: String, source: String, target: CaptionLanguage?,
                                finished: Bool, translateDrafts: Bool = Dialogue.defaultTranslateDrafts) -> CaptionAction {
        if finished {
            return prompt(for: text, source: source, target: target).map(CaptionAction.translate) ?? .original
        }
        guard let target, target.id != source else { return .original }
        guard translateDrafts else { return .pending }
        var draft = Dialogue()
        return draft.prompt(for: text, source: source, target: target).map(CaptionAction.translate) ?? .original
    }
}
