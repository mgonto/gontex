import Foundation

/// The typing model's own spellings (`HEXKeyboard/TypingModel/<lang>.spellings`, written by
/// `scripts/build-typing-model.py` and byte-identical to Android's): words people write with
/// capitals the model's lowercase word list can't hold ("chatgpt" -> "ChatGPT", "github" ->
/// "GitHub", "figma" -> "Figma"), whatever the phone's dictionary knows.
@MainActor
extension AutocorrectEngine {
    /// `word`, all lowercase, as the layout language's model spells it; nil when it has no
    /// spelling of its own.
    func modelSpelling(of word: String) -> String? {
        guard word == word.lowercased(), let model = contextModel ?? decoder?.model,
              model.language == language.rawValue else { return nil }
        return HexWordList.bundled(model.language, "spellings")?.text(of: word)
    }

    /// A model word (lowercase) as the strip offers it before it is cased like what you typed:
    /// its own spelling, or the capital of a name the dictionary knows only capitalised ("mary"
    /// -> "Mary"), as space and Swipe typing put them in.
    func stripSpelling(of word: String) -> String {
        if let spelled = modelSpelling(of: word) { return spelled }
        guard word.count >= 2, word == word.lowercased(), let first = word.first else { return word }
        let capitalised = first.uppercased() + word.dropFirst()
        return checker.isWordValid(capitalised) && !checker.isWordValid(word) ? capitalised : word
    }

    /// `properNoun`, with German's noun list in front of the dictionary: a word the books write
    /// with a capital almost always takes one anywhere ("haus" -> "Haus"), and one they write
    /// that way half the time takes one after an article or determiner ("das leben" -> "das
    /// Leben"; "zu leben" stays). Without a determiner a 50-94% word still takes a capital
    /// where only the capital is a word ("abbas" -> "Abbas", "heute abend" -> "heute Abend").
    /// `typed` is what you typed, which finds the word before it when a correction changed
    /// `word`. Words the list doesn't know, and every other language, keep the dictionary's
    /// rule.
    func nounCapitalised(for word: String, typed token: String) -> String? {
        guard language == .german, let capitals = germanNouns,
              let capitalise = capitals.capitalises(word, after: Self.previousWord(beforeInput ?? "", token: token)),
              capitalise, let first = word.first
        else { return modelSpelling(of: word) ?? properNoun(for: word) }
        return first.uppercased() + word.dropFirst()
    }
}
