import Foundation

/// The names you corrected a dictation to (`DictationLearningRule.names`), written again
/// when a later dictation hears one as something that is no word. A speech service that
/// doesn't know a name writes it a different way each time ("Zorvex" as "Sorbex", then as
/// "Zor vex"), so neither a learned fix nor `VocabularySpelling`'s exact match catches the
/// next one, and `SoundAlikeSpelling` reads English names with a capital only. Runs after
/// both, in every language, on every engine, on the iPhone.
///
/// What is heard may be rewritten only where nothing is lost by it:
/// - one word that no word list of your languages has, when it sounds as the name does
///   (`sounds`) or is one sound off a name of `oneEditFrom` sounds, two off one of
///   `twoEditsFrom`;
/// - two words in a row, with a space, a full stop or a hyphen between, that together
///   spell the name: within the same edits when no list has either, and exactly when one
///   is an everyday word ("Zorvex bot" heard as "Sorbex Bot", "zorvexio" as "Zorvex io").
/// A word any list has is never touched by itself, however near ("cloud" stays "cloud"),
/// nor one that is a name, a vocabulary term or a word the keys learned, nor anything with
/// a digit in it. Two names equally near leave the words as heard. The name goes in as
/// you wrote it; one you keep in lower case takes the capital of what was heard.
///
/// Nine days of Record typing logs, 312 dictations and 4,466 words replayed with each name
/// known only from its first correction on: three later mishearings put right, nothing
/// else rewritten. With every name known from the start: 13 of the 23 mishearings, and one
/// word rewritten that had been left alone. The other ten were heard as an everyday word
/// or with a digit, which only the speech service can get right (the names are its hints
/// too). Without the sound fold the same edits put right 7; a looser rule that also takes
/// rare capitalised words rewrote four that were right.
nonisolated enum HeardNameSpelling {
    /// A name of this many sounds may be one off what was heard, and of this many two.
    static let oneEditFrom = 5
    static let twoEditsFrom = 7
    /// Shorter than this, heard or named, and nothing is rewritten.
    static let minLetters = 3

    /// `text` with the `names` it heard as no word written as you write them. `known`:
    /// other words of yours (vocabulary, the keys' learned words), right as they are.
    /// `languages`: the languages (ISO 639) you type and dictate in.
    static func apply(
        _ names: [String], known: [String] = [], to text: String, languages: [String], words: LanguageWords = .bundled
    ) -> String {
        let targets = names.compactMap(Name.init)
        guard !targets.isEmpty, !text.isEmpty else { return text }
        // What is yours already and right as heard: each name, and each of your other words.
        var own = Set(names.map(SoundAlikeSpelling.letters))
        for word in known {
            own.insert(SoundAlikeSpelling.letters(word))
            for part in DictationText.words(in: word) { own.insert(SoundAlikeSpelling.letters(part.text)) }
        }
        // Without a list for each language nothing says a heard word is no word.
        let listed = !languages.isEmpty && languages.allSatisfy(words.has)
        func isNoWord(_ word: String) -> Bool {
            let key = DictationText.key(word)
            return listed && languages.allSatisfy { words.cost(key, $0) == nil }
        }

        let heard = DictationText.words(in: text).map(Heard.init)
        var found: [(first: Int, last: Int, name: String)] = []
        for index in heard.indices {
            if let name = match([heard[index]], targets: targets, own: own, isNoWord: isNoWord) {
                found.append((index, index, name))
            }
            guard index + 1 < heard.count, heard[index].possessive.isEmpty,
                  joins(text[heard[index].range.upperBound..<heard[index + 1].range.lowerBound]),
                  let name = match([heard[index], heard[index + 1]], targets: targets, own: own, isNoWord: isNoWord)
            else { continue }
            found.append((index, index + 1, name))
        }
        guard !found.isEmpty else { return text }
        // One rewrite a word: two words that spell a name before either by itself.
        var taken = Set<Int>()
        var kept: [(first: Int, last: Int, name: String)] = []
        for span in found.sorted(by: { ($1.last - $1.first, $0.first) < ($0.last - $0.first, $1.first) })
        where !(span.first...span.last).contains(where: taken.contains) {
            taken.formUnion(span.first...span.last)
            kept.append(span)
        }
        var output = ""
        var copied = text.startIndex
        for span in kept.sorted(by: { $0.first < $1.first }) {
            output.append(contentsOf: text[copied..<heard[span.first].range.lowerBound])
            // A name kept in lower case is no spelling (`DictationCorrections.spellings`):
            // it takes the capital the speech service gave what it heard.
            if !span.name.contains(where: \.isUppercase), heard[span.first].stem.first?.isUppercase == true {
                output.append(span.name.prefix(1).uppercased() + span.name.dropFirst())
            } else {
                output.append(span.name)
            }
            output.append(heard[span.last].possessive)
            copied = heard[span.last].range.upperBound
        }
        output.append(contentsOf: text[copied...])
        return output
    }

    // MARK: - Matching

    private struct Name {
        let text: String
        /// Its words in lower case, one space between: how it reads when heard right.
        let key: String
        let letters: String
        let sounds: String

        init?(_ name: String) {
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.contains(where: \.isNumber) else { return nil }
            text = trimmed
            key = DictationText.phraseKey(trimmed)
            letters = SoundAlikeSpelling.letters(trimmed)
            sounds = HeardNameSpelling.sounds(letters)
            guard sounds.count >= HeardNameSpelling.minLetters else { return nil }
        }
    }

    /// A heard word: `stem` without the "'s" it ends with, which stays after the name.
    private struct Heard {
        let range: Range<String.Index>
        let stem: String
        let possessive: String

        init(_ word: DictationWord) {
            range = word.range
            let text = word.text
            if text.count > 2, let last = text.last, last == "s" || last == "S",
               DictationText.isApostrophe(text[text.index(text.endIndex, offsetBy: -2)]) {
                stem = String(text.dropLast(2))
                possessive = String(text.suffix(2))
            } else {
                stem = text
                possessive = ""
            }
        }
    }

    /// Whether only `between` stands between two words that may be one name: spaces, a
    /// full stop or a hyphen.
    private static func joins(_ between: Substring) -> Bool {
        between == "." || between == "-" || (!between.isEmpty && between.allSatisfy(\.isWhitespace))
    }

    /// The one name `heard` (one word, or two in a row) should be, or nil.
    private static func match(_ heard: [Heard], targets: [Name], own: Set<String>, isNoWord: (String) -> Bool) -> String? {
        let stems = heard.map(\.stem)
        guard !stems.contains(where: { $0.contains(where: \.isNumber) }) else { return nil }
        let letters = SoundAlikeSpelling.letters(stems.joined())
        guard letters.count >= minLetters, !stems.contains(where: { own.contains(SoundAlikeSpelling.letters($0)) })
        else { return nil }
        let sounds = sounds(letters)
        let key = stems.map(DictationText.key).joined(separator: " ")

        var best: (name: Name, edits: Int)?
        var tied = false
        for target in targets where target.key != key {
            let limit = target.sounds.count >= twoEditsFrom ? 2 : target.sounds.count >= oneEditFrom ? 1 : 0
            guard let edits = SoundAlikeSpelling.editDistance(sounds, target.sounds, limit: limit) else { continue }
            if let current = best, edits >= current.edits {
                if edits == current.edits, target.letters != current.name.letters { tied = true }
                continue
            }
            best = (target, edits)
            tied = false
        }
        guard let best, !tied else { return nil }
        // Two words that spell the name exactly may hold an everyday word; anything else
        // must be no word at all. The word lists are read only for what is near a name.
        if best.edits == 0, stems.count == 2 { return best.name.text }
        return stems.allSatisfy(isNoWord) ? best.name.text : nil
    }

    // MARK: - Sounds

    /// `letters` (lower case, a to z) as a speech service hears them, whatever language the
    /// speaker's ear is tuned to: one sound for the hushing spellings (j, sh, sch, ch, and y
    /// before a vowel), b for v, k for a hard c, q, qu and ck, s for a soft c and z, f for
    /// ph, i for any other y, no h, and doubled sounds single. "J" stands for the hushing
    /// sound, which no letter here is.
    static func sounds(_ letters: String) -> String {
        let s = Array(letters)
        var out: [Character] = []
        var i = 0
        while i < s.count {
            let c = s[i]
            let next: Character? = i + 1 < s.count ? s[i + 1] : nil
            var step = 1
            switch c {
            case "s" where next == "c" && i + 2 < s.count && s[i + 2] == "h":
                out.append("J")
                step = 3
            case "s" where next == "h", "c" where next == "h":
                out.append("J")
                step = 2
            case "p" where next == "h":
                out.append("f")
                step = 2
            case "c" where next == "k":
                out.append("k")
                step = 2
            case "q":
                out.append("k")
                step = next == "u" ? 2 : 1
            case "c":
                out.append(next == "e" || next == "i" ? "s" : "k")
            case "z":
                out.append("s")
            case "x":
                out.append(contentsOf: "ks")
            case "v":
                out.append("b")
            case "j":
                out.append("J")
            case "y":
                out.append(next.map { "aeiou".contains($0) } == true ? "J" : "i")
            case "h":
                break
            default:
                out.append(c)
            }
            i += step
        }
        var single: [Character] = []
        for c in out where single.last != c { single.append(c) }
        return String(single)
    }
}
