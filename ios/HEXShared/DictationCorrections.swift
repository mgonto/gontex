import Foundation

/// One learned dictation fix: words the speech model keeps getting wrong, and what you meant.
nonisolated struct DictationCorrection: Equatable, Sendable {
    let heard: String
    let meant: String
}

/// Applies learned dictation fixes after transcription, with word boundaries and case.
nonisolated enum DictationCorrections {
    static let maxPhraseWords = DictationEditClassifier.maxPairWords
    private static let joiners: Set<Character> = ["-", "_", "/", "\\", "@", "#", "&", "+", "=", "~", "*", "."]

    /// Replaces each heard word or phrase (matched ignoring case, whole words only, never
    /// inside a longer word or a hyphenated, dotted, or slashed token) with what you meant.
    /// The meant spelling is kept when it has capitals; otherwise it follows the original's
    /// capitalization, so a fix at a sentence start still starts the sentence. `maxWords` is
    /// the longest heard phrase that matches: Word replacements allow 8.
    static func apply(_ corrections: [DictationCorrection], to text: String, maxWords: Int = maxPhraseWords) -> String {
        guard !corrections.isEmpty, !text.isEmpty else { return text }
        var table: [[String]: String] = [:]
        var longest = 1
        for correction in corrections {
            let keys = DictationText.words(in: correction.heard).map { DictationText.key($0.text) }
            let meant = correction.meant.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !keys.isEmpty, keys.count <= maxWords, !meant.isEmpty, table[keys] == nil else { continue }
            table[keys] = meant
            longest = max(longest, keys.count)
        }
        guard !table.isEmpty else { return text }

        let words = DictationText.words(in: text)
        var output = ""
        output.reserveCapacity(text.count)
        var copied = text.startIndex
        var index = 0
        while index < words.count {
            var matched = 0
            for count in stride(from: min(longest, words.count - index), through: 1, by: -1) {
                let window = Array(words[index..<(index + count)])
                guard isJoinedBySpaces(window, in: text) else { continue }
                let lower = window[0].range.lowerBound
                var upper = window[count - 1].range.upperBound
                var keys = window.map { DictationText.key($0.text) }
                var suffix = ""
                var meant = table[keys]
                if meant == nil, let last = keys.last, last.count > 2, last.hasSuffix("'s") {
                    keys[count - 1] = String(last.dropLast(2))
                    if let stemMeant = table[keys] {
                        meant = stemMeant
                        suffix = String(window[count - 1].text.suffix(2))
                        upper = text.index(upper, offsetBy: -2)
                    }
                }
                guard let meant, isBounded(lower..<window[count - 1].range.upperBound, in: text) else { continue }
                output.append(contentsOf: text[copied..<lower])
                output.append(matchCase(meant, like: String(text[lower..<upper])))
                output.append(suffix)
                copied = window[count - 1].range.upperBound
                matched = count
                break
            }
            index += max(1, matched)
        }
        output.append(contentsOf: text[copied...])
        return output
    }

    /// The custom vocabulary terms, then the meant words of learned fixes, then the names
    /// you corrected a dictation to (`DictationLearningRule.names`), then the words the keys
    /// learned (`KeyboardWordsInDictation`, best first), without duplicates and within
    /// Apple's contextual-string limit: what you listed yourself is never crowded out by
    /// what Hex picked up.
    static func recognitionHints(
        vocabulary: [String],
        corrections: [DictationCorrection],
        names: [String] = [],
        keyboardWords: [String] = []
    ) -> [String] {
        var seen = Set<String>()
        var hints: [String] = []
        for term in vocabulary + corrections.map(\.meant) + names + keyboardWords {
            let key = VocabularySpelling.normalizedKey(term)
            guard key.count >= 2, seen.insert(key).inserted else { continue }
            hints.append(term)
            if hints.count == CustomVocabularySettings.maxTermCount { break }
        }
        return hints
    }

    /// Learned spellings with capitals ("Claude", "OpenCode"), which formatting must not undo.
    static func spellings(_ corrections: [DictationCorrection]) -> [String] {
        spellings(corrections.map(\.meant))
    }

    /// The `terms` with a capital: a spelling to keep. One in lower case is no spelling (a
    /// name you corrected at a sentence's start is kept without its capital), so it must not
    /// take the capital off a word the speech model wrote with one.
    static func spellings(_ terms: [String]) -> [String] {
        terms.filter { $0.contains(where: \.isUppercase) }
    }

    static func matchCase(_ meant: String, like original: String) -> String {
        let letters = original.filter(\.isLetter)
        if letters.count >= 2, letters == letters.uppercased(), letters != letters.lowercased() {
            return meant.uppercased()
        }
        if meant.contains(where: \.isUppercase) { return meant }
        if let first = original.first(where: \.isLetter), first.isUppercase, let head = meant.first {
            return head.uppercased() + meant.dropFirst()
        }
        return meant
    }

    private static func isJoinedBySpaces(_ window: [DictationWord], in text: String) -> Bool {
        for index in window.indices.dropFirst() {
            let gap = text[window[index - 1].range.upperBound..<window[index].range.lowerBound]
            guard !gap.isEmpty, gap.allSatisfy({ $0 == " " || $0 == "\t" }) else { return false }
        }
        return true
    }

    /// Not part of a longer token: no joiner right before, and none right after except a
    /// sentence-ending period.
    private static func isBounded(_ range: Range<String.Index>, in text: String) -> Bool {
        if range.lowerBound > text.startIndex, joiners.contains(text[text.index(before: range.lowerBound)]) {
            return false
        }
        guard range.upperBound < text.endIndex else { return true }
        let next = text[range.upperBound]
        guard joiners.contains(next) else { return true }
        guard next == "." else { return false }
        let afterDot = text.index(after: range.upperBound)
        guard afterDot < text.endIndex else { return true }
        let following = text[afterDot]
        return following.isWhitespace || following == "." || "\"”’')]".contains(following)
    }
}

/// A learned dictation fix as Typing insights shows it.
nonisolated struct DictationLearnedFix: Equatable, Sendable, Identifiable {
    var id: String
    var heard: String
    var meant: String
    var count: Int
    var contradictions: Int

    var correction: DictationCorrection { DictationCorrection(heard: heard, meant: meant) }
}

/// A name Hex learned from a dictation you corrected, as Typing insights lists it.
nonisolated struct DictationLearnedName: Equatable, Sendable, Identifiable {
    var id: String
    /// As you wrote it, capitals and all.
    var name: String
    /// Its words that are names themselves ("Zorvex" of "Zorvex bot"), which the keys take
    /// as words of yours.
    var words: [String]
}

/// When a (heard → meant) substitution becomes a fix Hex applies.
nonisolated enum DictationLearningRule {
    static let minimumCount = 2

    /// Every substitution you made (by editing or dictating again), grouped by heard
    /// words and meant words ignoring case. A capital you used is kept as the spelling.
    static func candidates(from records: [TypingJournalDictationFix]) -> [DictationLearnedFix] {
        var groups: [String: DictationLearnedFix] = [:]
        var order: [String] = []
        for record in records where record.kind == .substituted || record.kind == .redictated {
            let heardKey = DictationText.phraseKey(record.heard)
            let meantKey = DictationText.phraseKey(record.meant)
            guard !heardKey.isEmpty, !meantKey.isEmpty, record.meant != record.heard else { continue }
            let id = heardKey + " → " + meantKey
            var group = groups[id] ?? DictationLearnedFix(id: id, heard: heardKey, meant: record.meant, count: 0, contradictions: 0)
            if groups[id] == nil { order.append(id) }
            group.count += record.count
            group.contradictions += record.contradictions
            if record.meant.contains(where: \.isUppercase) { group.meant = record.meant }
            groups[id] = group
        }
        return order.compactMap { groups[$0] }
    }

    /// The most names kept, and the most words in one.
    static let maxNames = 40
    static let maxNameWords = 3
    /// From this share of a language's text up (percent), a word's capital is how it is
    /// written, not a choice of yours: the keys' measure of a proper noun.
    static let usualCapitalShare = 90

    /// The names you corrected a dictation to, newest first: learned from the first
    /// correction, whatever was heard in their place. A name a speech model doesn't know is
    /// heard a different way each time, so nine days of Record typing logs had 40 corrections
    /// and not one pair of heard and meant words twice, and `learned` never learned a name.
    ///
    /// A correction of at most `maxNameWords` words is a name when one of its words is
    /// (`isName`); `words` holds those, without a possessive's ending. Never one you took
    /// back (a contradiction). Everyday words put right ("tiene" to "tienes") are slips of the
    /// ear, and are left to `learned`. A name corrected once in lower case and once with a
    /// capital keeps the capital.
    static func names(
        from records: [TypingJournalDictationFix], languages: [String], words: LanguageWords = .bundled
    ) -> [DictationLearnedName] {
        var places: [String: Int] = [:]
        var names: [DictationLearnedName] = []
        for record in records.sorted(by: { $0.lastAt > $1.lastAt }) where record.isSubstitution && record.contradictions == 0 {
            let meant = withoutPossessive(record.meant.trimmingCharacters(in: .whitespacesAndNewlines))
            let parts = DictationText.words(in: meant).map(\.text)
            guard !parts.isEmpty, parts.count <= maxNameWords, meant.count <= CustomVocabularySettings.maxTermLength else { continue }
            let own = parts.filter { isName($0, languages: languages, words: words) }
            let key = VocabularySpelling.normalizedKey(meant)
            guard !own.isEmpty, key.count >= 2 else { continue }
            if let place = places[key] {
                if !names[place].name.contains(where: \.isUppercase), meant.contains(where: \.isUppercase) {
                    names[place].name = meant
                    names[place].words = own
                }
            } else if names.count < maxNames {
                places[key] = names.count
                names.append(DictationLearnedName(id: nameID(key), name: meant, words: own))
            }
        }
        return names
    }

    /// What switches a name off (`TypingJournalSettings.disabledDictationFixes`). A fix's
    /// id has an arrow in it, so the two never meet.
    static func nameID(_ key: String) -> String { "name: " + key }

    /// `text` without the "'s" its last word ends with: the name is what owns.
    private static func withoutPossessive(_ text: String) -> String {
        guard text.count > 3, let last = text.last, last == "s" || last == "S",
              DictationText.isApostrophe(text[text.index(text.endIndex, offsetBy: -2)]) else { return text }
        return String(text.dropLast(2))
    }

    /// Whether `word`, as you wrote it in a correction, is a name, by the word lists of the
    /// `languages` (ISO 639) you type and dictate in:
    /// - none of them has it: a name, a handle or a brand ("zorvex"). In lower case only
    ///   when every one of the languages has a list to say so, and it is something people
    ///   say: a word (`KeyboardWordsInDictation.looksSpoken`) or letters with a number ("b7");
    /// - or one writes it with a capital anyway (`usualCapitalShare`: "claude", "Monday",
    ///   German's "Haus") and none has it as an ordinary word;
    /// - or you gave it a capital of its own (the classifier took a sentence's away) that
    ///   is no choice of style: it sits inside the word ("GitHub"), or the word is a rare
    ///   one (`AssemblyAISync.commonWordCost`).
    /// An everyday word is none, with a capital or without ("Plan" in a title, "NO" in
    /// anger, German's "Sie"): learned, every "plan" after it would be written "Plan".
    static func isName(_ word: String, languages: [String], words: LanguageWords = .bundled) -> Bool {
        guard let first = word.first, first.isLetter else { return false }
        let lower = DictationText.key(word)
        let hasCapital = word.contains(where: \.isUppercase)
        var cost: Double?
        var isProper = false, isOrdinary = false
        for language in languages {
            guard let own = words.cost(lower, language) else { continue }
            cost = min(cost ?? own, own)
            if (words.capitalShare(lower, language) ?? 0) >= usualCapitalShare { isProper = true } else { isOrdinary = true }
        }
        guard let cost else {
            if hasCapital { return true }
            return languages.allSatisfy(words.has)
                && (word.contains(where: \.isNumber) || KeyboardWordsInDictation.looksSpoken(word))
        }
        if isProper, !isOrdinary { return true }
        guard hasCapital else { return false }
        if word.dropFirst().contains(where: \.isUppercase), word.contains(where: \.isLowercase) { return true }
        return cost >= AssemblyAISync.commonWordCost
    }

    /// Fixes seen at least twice, never contradicted, and whose heard words you only ever
    /// fixed one way. Anything else stays a record and is never applied.
    static func learned(from records: [TypingJournalDictationFix]) -> [DictationLearnedFix] {
        let all = candidates(from: records)
        var meanings: [String: Int] = [:]
        for fix in all { meanings[fix.heard, default: 0] += 1 }
        return all.filter { fix in
            fix.count >= minimumCount && fix.contradictions == 0 && meanings[fix.heard] == 1
        }
    }
}
