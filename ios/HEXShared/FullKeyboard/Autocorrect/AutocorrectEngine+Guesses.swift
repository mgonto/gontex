import Foundation

/// Fixing a word without its taps: `UITextChecker`'s one-edit guesses, and the languages that
/// no longer take them.
@MainActor
extension AutocorrectEngine {
    /// English and Spanish with their typing model: the model decides from the taps, and a word
    /// it cannot read (an accent picked from its key's menu, an apostrophe) stays as typed.
    /// `UITextChecker` still says what is a word there, but its guesses, which know neither the
    /// taps nor how common a word is, no longer go in: of the ten that did in six days of Record
    /// typing logs, eight were wrong ("aprox" -> "aproe" five times running, "tenes" -> "teens",
    /// "grazie" -> "grazier") and one right ("aca" -> "acá").
    var leavesGuessesToModel: Bool { readsTaps && (language == .english || language == .spanish) }

    /// The checker's best guess one edit from `token`, a word it doesn't know.
    func dictionaryFix(for token: String) -> String? {
        var bestGuess: String?
        var bestScore = Double.greatestFiniteMagnitude
        let strippedLower = token.lowercased().replacingOccurrences(of: "'", with: "")
        let guesses = checker.guesses(for: token)
        for (rank, checkerGuess) in guesses.prefix(8).enumerated() {
            guard let rawGuess = usableGuess(checkerGuess, typed: token, among: guesses),
                  !token.contains("'") || rawGuess.contains("'"),
                  mayOffer(rawGuess, replacing: token) else { continue }
            let normalizedGuess = rawGuess.replacingOccurrences(of: "'", with: "").lowercased()
            guard let editCost = Self.singleEditKeyboardCost(from: strippedLower, to: normalizedGuess, language: layoutLanguage, letters: layoutLetters) else { continue }
            let totalScore = editCost + Double(rank) * 0.08
            if totalScore < bestScore {
                bestScore = totalScore
                bestGuess = rawGuess
            }
        }
        guard let bestGuess, bestScore <= 1.35 else { return nil }
        return withoutAddedCapitals(cased(bestGuess, typed: token), typed: token)
    }

    /// An English contraction typed with its apostrophe and one letter on a neighbouring key or
    /// two swapped ("dom't" -> "don't", "thst's" -> "that's"), which the typing model does not
    /// read. Four letters or more, five before an "'s": shorter ones are as likely a name's
    /// ("ig's", "sue's").
    func contractionFix(for token: String) -> String? {
        contractionReadings(of: token).first.flatMap { withoutAddedCapitals(cased($0, typed: token), typed: token) }
    }

    /// `contractionFix` for a word ending in "'t", whatever the dictionaries say of it: iOS's
    /// take "dom't", "cam't" and "ism't" for words, in English and in Spanish, as they do "dom",
    /// "cam" and "ism", and no English word but a contraction ends that way. Only where a single
    /// contraction is that near ("son't" may be "don't" or "won't"), and never in capitals.
    func negativeContractionFix(for token: String) -> String? {
        guard token.hasSuffix("'t"), !token.dropFirst().contains(where: \.isUppercase),
              !lexiconTerms.contains(where: { $0.caseInsensitiveCompare(token) == .orderedSame }) else { return nil }
        let readings = contractionReadings(of: token)
        return readings.count == 1 ? cased(readings[0], typed: token) : nil
    }

    /// The contractions one slip from `token`, nearest first; none when it is one itself.
    private func contractionReadings(of token: String) -> [String] {
        guard language.usesEnglishFixes, token.contains("'") else { return [] }
        let lower = token.lowercased(), typed = lower.replacingOccurrences(of: "'", with: "")
        guard typed.count >= (token.hasSuffix("'s") ? 5 : 4),
              !Self.englishContractions.contains(where: { $0.lowercased() == lower }) else { return [] }
        return Self.englishContractions.compactMap { contraction -> (text: String, cost: Double)? in
            let letters = contraction.lowercased().replacingOccurrences(of: "'", with: "")
            guard letters.count == typed.count,
                  let cost = Self.singleEditKeyboardCost(from: typed, to: letters, language: layoutLanguage, letters: layoutLetters),
                  cost <= 0.65 else { return nil }
            return (contraction, cost)
        }.sorted { $0.cost < $1.cost }.map(\.text)
    }

    /// A name typed in lowercase that the typing model does not read, with the capital the
    /// dictionary only knows it by, as one it reads gets ("mary" -> "Mary"): an English
    /// possessive of three letters or more ("mary's" -> "Mary's"), or a name with an accent
    /// picked from its key's menu ("méxico" -> "México").
    func nameCapital(for token: String) -> String? {
        guard addsCapitals, token == token.lowercased() else { return nil }
        let ending = language.usesEnglishFixes && token.hasSuffix("'s") ? "'s" : ""
        let name = String(token.dropLast(ending.count))
        guard name.count >= 3, !name.contains("'"), let capitalised = nounCapitalised(for: name, typed: token),
              mayOffer(capitalised, replacing: token) else { return nil }
        return capitalised + ending
    }
}
