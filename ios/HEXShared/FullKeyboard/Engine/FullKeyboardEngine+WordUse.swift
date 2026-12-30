import Foundation

/// The keys' side of counting the words you use (`WordUseStore`). With Learn how I type off
/// there is no store: nothing is counted and every reading is as without it.
@MainActor
extension FullKeyboardEngine {
    struct WordUse {
        var store: WordUseStore?
        /// The word lists the keys read, in any language (`WordLeans.models`).
        var models: [TypingDecoderModel] = []
        /// The end of the text before the last word that went in, until the next one goes in
        /// right after it.
        var staged: String?
        /// Typing logs: what the last swipe would have typed without the lean, when it changed it.
        var leanedFrom: String?

        static let tailLength = 48
        /// A space and up to two marks may stand between two words.
        static let maxSeparators = 3
    }

    /// The list to count in and lean on, and the word lists the keys read.
    func setWordUse(_ store: WordUseStore?, models: [TypingDecoderModel]) {
        if store == nil { wordUse.staged = nil }
        wordUse.store = store
        wordUse.models = models
        syncWordLeans()
    }

    private func syncWordLeans() {
        autocorrect.wordLeans = wordUse.store.map { WordLeans(uses: $0.uses, day: $0.today, models: wordUse.models) }
    }

    /// A word went in, typed, corrected, picked or swiped: `before` is the text before it. The
    /// one before that has stood if it is all there is between its own start and this one,
    /// as the field reads now, so a word corrected or revised in the meantime counts as what
    /// it became. Called again for the same word, it counts nothing twice.
    func wordWentIn(after before: String?) {
        guard let store = wordUse.store else { return }
        let staged = wordUse.staged
        wordUse.staged = nil
        guard learning != nil, target.isSecureTextEntry != true, let before else { return }
        wordUse.staged = String(before.suffix(WordUse.tailLength))
        guard let staged, let word = Self.word(between: staged, and: before), countsUse(of: word) else { return }
        store.note(word)
        syncWordLeans()
    }

    /// A swiped word stood (`SwipeLessons`) where swipes had typed other words first, each
    /// taken back or replaced in the strip: the word that stood was what those swipes
    /// meant, and the words they typed were not. Counted for the next swipe that reads both
    /// about as well (`WordLeans.correctionNats`). Only words a word list has, as for uses.
    func countSwipeCorrection(_ lesson: SwipeLessons.Lesson) {
        guard let store = wordUse.store, learning != nil, target.isSecureTextEntry != true else { return }
        let word = lesson.word.lowercased()
        let rejected = Set(lesson.rejected.map { $0.lowercased() }).subtracting([word]).filter(countsUse)
        guard !lesson.rejected.isEmpty, lesson.rejected.contains(where: { $0.lowercased() != word }) else { return }
        let fixed = countsUse(of: word) ? word : nil
        guard fixed != nil || !rejected.isEmpty else { return }
        store.noteCorrection(to: fixed, from: rejected)
        syncWordLeans()
    }

    /// The one word between the text that ended in `tail` and the end of `before`, when only
    /// a space and marks follow it. A space or a new line must be among them, as for a word
    /// of your own (`follows`).
    static func word(between tail: String, and before: String) -> String? {
        var rest = Substring(before)
        var separators = 0
        var spaced = false
        while let last = rest.last, !last.isLetter, last != "'" {
            rest = rest.dropLast()
            separators += 1
            spaced = spaced || last.isWhitespace
        }
        guard spaced, separators <= WordUse.maxSeparators,
              let word = AutocorrectEngine.currentToken(in: String(rest)), rest.hasSuffix(word) else { return nil }
        let start = rest.dropLast(word.count)
        // A short tail is the whole text there was, so it must be all there is again.
        return tail.count < WordUse.tailLength ? (start == tail ? word : nil) : (start.hasSuffix(tail) ? word : nil)
    }

    /// Two letters or more, in a word list, and nothing Hex never suggests.
    private func countsUse(of word: String) -> Bool {
        let key = word.lowercased()
        return key.count >= 2 && !autocorrect.offensiveWords.blocks(key, allowSwearing: autocorrect.allowsSwearing)
            && WordLeans.cost(of: key, in: wordUse.models) != nil
    }

    /// The text moved by another path than the keys: no word before the cursor is known to
    /// have stood.
    func forgetStagedWords() {
        stagedOwnWord = nil
        wordUse.staged = nil
    }
}
