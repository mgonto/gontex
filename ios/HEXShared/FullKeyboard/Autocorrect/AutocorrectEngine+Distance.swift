import Foundation

/// Case matching (with the strip's and a fix's capitals, and the word before a token) and the
/// keyboard-distance cost of a one-edit typo: what cautious autocorrect, bilingual choices,
/// and the strip's spelling guesses measure a slip by. Kept beside the engine so its own file
/// stays under the cap.
@MainActor
extension AutocorrectEngine {
    // MARK: - Case matching & QWERTY distance

    static func matchCase(of typed: String, onto target: String) -> String {
        guard !typed.isEmpty, !target.isEmpty else { return target }
        if typed.count >= 2 && typed == typed.uppercased() && typed != typed.lowercased() {
            return target.uppercased()
        }
        // Preserve intentional casing in `I`, `I'm`, `iPhone`, etc. unless `typed` started capitalized.
        if target != target.lowercased() {
            if typed.first?.isUppercase == true, let first = target.first, first.isLowercase {
                return first.uppercased() + target.dropFirst()
            }
            return target
        }
        if typed.first?.isUppercase == true, let first = target.first {
            return first.uppercased() + target.dropFirst()
        }
        return target
    }

    /// Whether `word`, one of your own words with capitals after its first letter ("DONT",
    /// "McQuorv"), is read for `typed`, which has none: the strip offers it, but neither space
    /// nor a swipe puts it in. Record typing logs showed a word from someone's own list in
    /// capitals put in for "don't" and for swiped common words. Words typed in capitals, your
    /// own lowercase words and names, and your vocabulary's spellings ("GitHub") are as before.
    func isOwnCapitals(_ word: String, typed: String) -> Bool {
        word.dropFirst().contains(where: \.isUppercase) && !typed.dropFirst().contains(where: \.isUppercase)
            && !isVocabularySpelling(word)
    }

    /// A swipe's readings, best first, putting in no `isOwnCapitals` one unless caps lock is
    /// on: the model's word of the same letters in lowercase ("in" for "IN", which takes its
    /// place in the decoder), else the first ordinary reading, goes first; the strip offers yours.
    /// `others` are the models of the other languages the swipe was read in (Swipe in all
    /// languages): their word counts as `model`'s does ("todo" for a Contacts "TODO" on
    /// English keys with Español read beside them).
    func readingsOfferingOwnCapitals(
        _ readings: [String], capsLock: Bool, model: TypingDecoderModel, others: [TypingDecoderModel] = []
    ) -> [String] {
        guard !capsLock, let first = readings.first, isOwnCapitals(first, typed: "") else { return readings }
        let lower = first.lowercased()
        if ([model] + others).contains(where: { $0.index(of: lower) != nil }) { return [lower] + readings }
        guard let index = readings.firstIndex(where: { !isOwnCapitals($0, typed: "") }) else { return readings }
        var ordered = readings
        ordered.insert(ordered.remove(at: index), at: 0)
        return ordered
    }

    /// `word` without a capital first letter it only has from where it was learned: a fix
    /// you picked at the start of a sentence ("Helli" to "Hello"), a guess iOS knows
    /// capitalised, a Contacts name that is also a common word ("Bell", "Will"). When `typed`
    /// starts in lowercase and the dictionary knows the word in lowercase, it is written in
    /// lowercase, as Apple's keyboard writes "bell" mid-sentence beside a contact Kate Bell
    /// (black box, iOS 27.2). Names the dictionary knows only capitalised ("Taylor"), "I" and
    /// its contractions, words with more capitals ("iPhone"), a word in your vocabulary spelled
    /// as you added it ("Swift") and German, whose nouns take capitals, keep theirs.
    func withoutStrayCapital(_ word: String, typed: String) -> String {
        guard language != .german, hasDictionary, typed.first?.isUppercase != true, word.count >= 2,
              let first = word.first, first.isUppercase, !word.dropFirst().contains(where: \.isUppercase),
              !word.contains(" "), !isVocabularySpelling(word) else { return word }
        let lower = first.lowercased() + word.dropFirst()
        if language.usesEnglishFixes, lower.hasPrefix("i'") || lower.hasPrefix("i\u{2019}") { return word }
        return checker.isWordValid(lower) ? lower : word
    }

    /// The word before `token` in `before`, lowercased, when only spaces separate them
    /// (nil at the start of a sentence or after punctuation).
    static func previousWord(_ before: String, token: String) -> String? {
        var rest = before.hasSuffix(token) ? before.dropLast(token.count) : Substring(before)
        guard rest.last == " " else { return nil }
        while rest.last == " " { rest = rest.dropLast() }
        var word = ""
        while let c = rest.last, c.isLetter || c == "'" {
            word.insert(c, at: word.startIndex)
            rest = rest.dropLast()
        }
        return word.isEmpty ? nil : word.lowercased()
    }

    /// The strip's words for `token` with Auto-capitalization off: no capital you didn't type,
    /// as space puts none in ("Mandy" and "I'd" come "mandy" and "i'd"), except your own
    /// spellings; a word that is then what you typed, or twice there, goes.
    func withoutAddedCapitals(_ pool: [String], typed token: String) -> [String] {
        guard !addsCapitals, !token.contains(where: \.isUppercase) else { return pool }
        return pool.map { isOwnSpelling($0) ? $0 : $0.lowercased() }.reduce(into: []) { kept, item in
            if item != token, !kept.contains(item) { kept.append(item) }
        }
    }

    /// Returns a weighted cost if `source` and `target` are within 1 Damerau-Levenshtein edit; `nil` otherwise.
    static func singleEditKeyboardCost(
        from source: String,
        to target: String,
        language: KeyboardLanguage = .english,
        letters: KeyboardLetterLayout? = nil
    ) -> Double? {
        if source == target { return 0 }
        let s = Array(source)
        let t = Array(target)
        // Polish: diacritics you didn't add, however many ("zolw" -> "żółw", "maly" -> "mały"),
        // are as cheap as one missing Spanish accent, a little more for each further one. Greek
        // likewise: a tonos or diaeresis left out ("καλημερα" -> "καλημέρα", "αυπνια" ->
        // "αϋπνία"), or σ where the word ends in ς ("λογοσ" -> "λόγος"). Czech too: háčky and
        // čárky left out ("cesky" -> "český", "prilis" -> "příliš"), Slovak's on the same keys
        // ("dakujem" -> "ďakujem", "kon" -> "kôň"), and Hungarian: its accented
        // vowels left out ("koszonom" -> "köszönöm", "kesobb" -> "később", "szivesen" ->
        // "szívesen"), ő and ű included, as o and u with the combining double acute.
        if language == .polish || language == .greek || language.typesOnCzechKeys || language == .hungarian,
           s.count == t.count {
            func same(_ a: Character, _ b: Character) -> Bool {
                switch language {
                case .greek: Self.sameGreekLetterIgnoringAccents(a, b)
                case .hungarian: Self.sameLetterIgnoringAccents(a, b)
                default: Self.samePolishLetterIgnoringDiacritics(a, b)
                }
            }
            let missed = zip(s, t).filter { $0 != $1 }
            if !missed.isEmpty, missed.allSatisfy({ same($0, $1) }) {
                return 0.15 + 0.05 * Double(missed.count - 1)
            }
        }
        // German: ä, ö and ü typed as ae, oe and ue ("koennen" -> "können"), as cheap as a
        // missing accent, a little more for each further one, so a guess one letter off
        // ("kennen") never outranks it.
        if language == .german, let spelled = Self.umlautsAsDigraphs(target), spelled == source {
            return 0.15 + 0.05 * Double(target.filter { "äöü".contains($0) }.count - 1)
        }
        let ds = s.count - t.count
        guard abs(ds) <= 1 else { return nil }

        if ds == 0 {
            var diffs: [Int] = []
            for i in 0..<s.count where s[i] != t[i] {
                diffs.append(i)
                if diffs.count > 2 { return nil }
            }
            if diffs.count == 1 {
                let i = diffs[0]
                // An accent or tilde you didn't add ("aqui" -> "aquí", "manana" -> "mañana")
                // is the cheapest fix there is, not a far-away key.
                if sameLetterIgnoringAccents(s[i], t[i]) { return 0.15 }
                return areAdjacentKeys(s[i], t[i], language: language, letters: letters) ? 0.65 : 1.15
            }
            if diffs.count == 2, diffs[1] == diffs[0] + 1,
               s[diffs[0]] == t[diffs[1]], s[diffs[1]] == t[diffs[0]] {
                return 0.60
            }
            return nil
        }

        // Single insertion or deletion.
        let (shorter, longer) = s.count < t.count ? (s, t) : (t, s)
        var i = 0
        var j = 0
        var skippedIndex: Int?
        while i < shorter.count && j < longer.count {
            if shorter[i] == longer[j] {
                i += 1
                j += 1
            } else if skippedIndex == nil {
                skippedIndex = j
                j += 1
            } else {
                return nil
            }
        }
        let extraIdx = skippedIndex ?? (longer.count - 1)
        let extraChar = longer[extraIdx]
        let leftAdj = extraIdx > 0 && areAdjacentKeys(extraChar, longer[extraIdx - 1], language: language, letters: letters)
        let rightAdj = extraIdx + 1 < longer.count && areAdjacentKeys(extraChar, longer[extraIdx + 1], language: language, letters: letters)
        return (leftAdj || rightAdj) ? 0.70 : 0.90
    }

    /// How many nats likelier the partner's reading of your taps must be than this language's
    /// for its fix to go in where the words before say nothing (`prefersPartner`). Of 350
    /// words of each language slipped at random at the start of a text, 2 fixes 334 Spanish
    /// ones on English keys, where the cheaper slip alone fixed 292, and 339 English ones (341).
    static let partnerFixMargin = 2.0

    /// Both languages can fix the typo: the partner's fix when the words before are in its
    /// language, or, without a lean, when it is clearly the likelier: by how well each reads
    /// your taps and how common it is ("fui a" over "fyi" for "fuia"), or, where a decoder
    /// read none, by the cheaper slip on these keys.
    func prefersPartner(_ lean: Int, token: String, own: String, theirs: String) -> Bool {
        if lean != 0 { return lean > 0 }
        if let mine = readingCost(of: own, for: token), let other = partner?.readingCost(of: theirs, for: token) {
            return other + Self.partnerFixMargin < mine
        }
        let lower = token.lowercased()
        func cost(_ fix: String) -> Double {
            let normalized = fix.replacingOccurrences(of: "'", with: "").lowercased()
            return Self.singleEditKeyboardCost(from: lower, to: normalized, language: layoutLanguage, letters: layoutLetters) ?? 1.0
        }
        return cost(theirs) + 0.2 < cost(own)
    }

    /// What `fix` costs as a reading of `token`'s taps in this language, or nil when they
    /// were not read or it isn't among the readings.
    private func readingCost(of fix: String, for token: String) -> Double? {
        decoderDecision(for: token)?.readings.first { $0.text.caseInsensitiveCompare(fix) == .orderedSame }?.cost
    }

    /// Whether a letter comes three times running in `token` ("siii", "nooo", "holaaa"): how
    /// it felt. Hardly a word has it: German's compounds ("Schifffahrt") do and stay as typed
    /// too, and so does Dutch's "ideeen", which this keeps from its "ideeën".
    static func isDrawnOut(_ token: String) -> Bool {
        let letters = Array(token.lowercased())
        return letters.indices.dropFirst(2).contains { letters[$0] == letters[$0 - 1] && letters[$0] == letters[$0 - 2] }
    }

    /// Whether two letters differ only by an accent, diaeresis or tilde (e/é, u/ü, n/ñ).
    static func sameLetterIgnoringAccents(_ a: Character, _ b: Character) -> Bool {
        guard a != b else { return false }
        let base: (Character) -> Unicode.Scalar? = { String($0).decomposedStringWithCanonicalMapping.unicodeScalars.first }
        return base(a) == base(b)
    }

    /// Whether two lowercase letters are one Polish letter with or without its diacritic (a/ą,
    /// z/ż, l/ł: ł has no decomposition, so it is named).
    static func samePolishLetterIgnoringDiacritics(_ a: Character, _ b: Character) -> Bool {
        sameLetterIgnoringAccents(a, b) || Set([a, b]) == ["l", "ł"]
    }

    /// Whether two lowercase letters are one Greek letter with or without its tonos or
    /// diaeresis (α/ά, ι/ϊ/ΐ), or σ and its word-final form ς.
    static func sameGreekLetterIgnoringAccents(_ a: Character, _ b: Character) -> Bool {
        sameLetterIgnoringAccents(a, b) || Set([a, b]) == ["σ", "ς"]
    }

    private struct LayoutKey: Hashable {
        let language: KeyboardLanguage
        let letters: KeyboardLetterLayout
    }

    private static let keyCoordinates: [LayoutKey: [Character: (Double, Double)]] = Dictionary(
        uniqueKeysWithValues: KeyboardLanguage.allCases.flatMap { language in
            language.letterLayouts.map { (LayoutKey(language: language, letters: $0), language.keyCoordinates($0)) }
        }
    )

    static func areAdjacentKeys(
        _ a: Character,
        _ b: Character,
        language: KeyboardLanguage = .english,
        letters: KeyboardLetterLayout? = nil
    ) -> Bool {
        let key = LayoutKey(language: language, letters: language.offered(letters))
        guard let keys = keyCoordinates[key], let pa = keys[a], let pb = keys[b] else { return false }
        let dx = pa.1 - pb.1
        let dy = pa.0 - pb.0
        return (dx * dx + dy * dy).squareRoot() <= 1.6
    }
}
