import CoreGraphics
import Foundation

/// Two typed words read as one, where the space between them was a tap meant for a letter.
extension AutocorrectEngine {
    /// One word in place of `first`, a space tapped near the letter row's edge (`space`) and
    /// the word being finished (`decoderTaps`), when Spatial autocorrect reads the space as a
    /// letter ("deli ate" -> "delicate"); nil to keep both. `before` is the text up to the
    /// end of `first`. `first` and `firstTaps` are as you typed them.
    ///
    /// With a second language (Bilingual autocorrect) the two words are its words too, as
    /// they are for `cautiousReplacement`. Record typing logs, 2026-12-28 and 12-29: on an
    /// English keyboard beside Spanish, "con que" became "connie" and "un pxo" (for "un
    /// poco") "unbox", as English knew neither "que" nor "pxo" and Spanish was never asked.
    /// So a word the other dictionary knows counts as a word wherever it is typed, and stays
    /// apart once the words before are in that language; and unless those words are in this
    /// one, the join has to beat what the two words cost the other language as well
    /// (`TypingDecoder.splitCost`).
    func merge(first: String, firstTaps: [CGPoint], space: CGPoint, second: String, before: String) -> String? {
        // Adaptive touch's personal centres never join words: the centres read without it decide.
        guard isEnabled, hasWords, let decoder, let keys = decoderBaselineKeys ?? decoderKeys, let taps = decoderTaps,
              decoder.model.language == language.rawValue, !first.contains("'"), !second.contains("'") else { return nil }
        for word in [first, second] {
            let lower = word.lowercased()
            if suppressedInSession.contains(lower) || learning.rejected.contains(lower) || learnedWords.contains(lower)
                || Self.shorthandAllowlist.contains(lower) || lexiconTerms.contains(where: { $0.lowercased() == lower })
                || vocabularyTerm(for: word) != nil {
                return nil
            }
        }
        let previous = Self.previousWord(before, token: first)
        let partner = workingPartner
        func theirs(_ word: String) -> Bool {
            guard let partner, word.count >= 2, Self.hasVowel(word) else { return false }
            return partner.knowsAsTyped(word)
        }
        let firstIsValid = knowsAsTyped(first) || theirs(first)
        let secondIsValid = knowsAsTyped(second) || theirs(second)
        var otherSplit: Double?
        if let partner {
            let lean = languageLean(partner, before: String(before.hasSuffix(first) ? before.dropLast(first.count) : Substring(before)))
            if lean > 0, theirs(first) || theirs(second) { return nil }
            if lean >= 0, let other = partner.decoder, other.model.language == partner.language.rawValue {
                otherSplit = other.splitCost(
                    first: first, firstTaps: firstTaps, space: space, second: second, secondTaps: taps, previous: previous,
                    firstIsValid: partner.knowsAsTyped(first), secondIsValid: partner.knowsAsTyped(second), keys: keys
                )
            }
        }
        guard let merged = decoder.merge(
            first: first, firstTaps: firstTaps, space: space, second: second, secondTaps: taps,
            previous: previous, firstIsValid: firstIsValid, secondIsValid: secondIsValid, keys: keys, otherSplit: otherSplit
        ), mayOffer(merged, after: previous) else { return nil }
        return withoutAddedCapitals(Self.matchCase(of: first, onto: merged), typed: first + second)
    }
}
