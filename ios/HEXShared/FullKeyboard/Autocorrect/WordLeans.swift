import Foundation

/// What your most used words are worth to an unclear swipe or tap, in nats
/// (`WordUseStore`): a word's own share of what you type, against its share in the word
/// list, capped. A snapshot, so the strip's and the preview's queues can read it.
///
/// The lean only ever chooses between readings that fit the finger about as well: a swipe's
/// within `window` nats of the leading one's path, and a slip's fixes within it of the fix
/// autocorrect would make. It never makes a correction autocorrect wouldn't, and never
/// touches a word typed right. Without those limits a word used all day beats a rarer one
/// swiped clearly ("vs" read as "va", "extra" as "esta").
nonisolated struct WordLeans: Sendable {
    /// A word counts once it was used this often, lately: three times within three weeks.
    /// Twice is no habit.
    static let least = 2.5
    /// The uses the word list's own share of a word is worth: the fewer, the sooner yours win.
    static let prior = 2_000.0
    /// The most a word gains, in nats before the language model's weight.
    static let cap = 1.5
    /// How much worse than the leading reading's a word's fit to the finger may be, in nats.
    static let window = 2.5

    let uses: [String: WordUseStore.Use]
    let day: Int
    /// The word lists the keys read: a word is as common as the one that has it commonest,
    /// so a word several languages have leans the same whichever read it.
    let models: [TypingDecoderModel]

    /// What `word` gains; 0 for one you seldom use, or one with an apostrophe, whose price
    /// the decoders set apart.
    func nats(for word: String) -> Double {
        let key = word.lowercased()
        guard let use = uses[key], !key.contains("'") else { return 0 }
        let count = use.score(on: day)
        guard count >= Self.least, let cost = Self.cost(of: key, in: models) else { return 0 }
        return min(Self.cap, log(1 + count / (Self.prior * exp(-cost))))
    }

    /// -ln P of `word`, in whichever of `models` has it commonest; nil when none has it.
    static func cost(of word: String, in models: [TypingDecoderModel]) -> Double? {
        models.lazy.compactMap { model in model.index(of: word).map(model.unigramCost) }.min()
    }

    /// A swipe's readings, best first, once the words you use most gained theirs. Only
    /// readings whose path fits about as well as the leading one's gain anything.
    func leaned(_ readings: [SwipeDecoder.Candidate]) -> [SwipeDecoder.Candidate] {
        guard !uses.isEmpty, readings.count > 1,
              let lead = readings.min(by: { $0.cost < $1.cost }) else { return readings }
        var changed = false
        let priced = readings.map { reading -> SwipeDecoder.Candidate in
            guard reading.geo - lead.geo <= Self.window else { return reading }
            let gain = nats(for: reading.text)
            guard gain > 0 else { return reading }
            changed = true
            var reading = reading
            reading.cost -= reading.lmWeight * gain
            return reading
        }
        guard changed else { return readings }
        return priced.enumerated()
            .sorted { ($0.element.cost, $0.offset) < ($1.element.cost, $1.offset) }
            .map(\.element)
    }

    /// Your words that start with `prefix`, for the strip's completions.
    func words(startingWith prefix: String) -> [String] {
        uses.compactMap { word, use in
            word.hasPrefix(prefix) && word.count > prefix.count && use.score(on: day) >= Self.least ? word : nil
        }
    }
}
