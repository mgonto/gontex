import Foundation

/// The lean on your most used words, for what is tapped.
extension WordLeans {
    /// Of the fixes of a word that is no word, the one your most used words make likelier than
    /// `fix`, the one autocorrect would put in; nil to leave that. Both must be one word whose
    /// letters sit about as near the taps, and what takes its place must be a fix
    /// autocorrect would make by itself (`clears`, the margin without the lean): the lean
    /// says which word a slip meant, never that there was one.
    nonisolated func fix(
        among readings: [TypingDecoder.Reading], over fix: String, spatial: [(text: String, cost: Double)],
        weight: Double, clears: (TypingDecoder.Reading) -> Bool
    ) -> TypingDecoder.Reading? {
        guard !uses.isEmpty, !fix.contains(" "), let chosen = readings.first(where: { $0.text == fix }),
              let fit = spatial.first(where: { $0.text == fix })?.cost else { return nil }
        var best: (reading: TypingDecoder.Reading, cost: Double)?
        let toBeat = chosen.cost - weight * nats(for: fix)
        for reading in readings where reading.text != fix {
            guard let theirs = spatial.first(where: { $0.text == reading.text })?.cost, theirs - fit <= Self.window else { continue }
            let gain = nats(for: reading.text)
            let cost = reading.cost - weight * gain
            guard gain > 0, cost < toBeat, cost < best?.cost ?? .infinity, clears(reading) else { continue }
            best = (reading, cost)
        }
        return best?.reading
    }
}

extension TypingDecoderModel {
    typealias Completion = (rank: Int, cost: Int, index: Int, text: String)

    /// Adds the words you use most that complete `prefix` to the contenders for the strip.
    func addMostUsed(
        to best: inout [Completion], startingWith prefix: String, letters: Int, after previous: String?,
        leans: WordLeans, allowing: (String) -> Bool
    ) {
        let have = Set(best.map(\.index))
        for text in leans.words(startingWith: prefix.lowercased()) {
            guard let i = index(of: text), !have.contains(i), length(i) > letters, length(i) <= letters + 8,
                  let cost = cost(of: text, after: previous), allowing(text) else { continue }
            let eighths = Int((cost * 8).rounded())
            best.append((eighths * 256 + Int((unigramCost(i) * 8).rounded()), eighths, i, text))
        }
    }

    /// The two likeliest of the strip's contenders, each worth its lean more.
    static func leaned(_ best: [Completion], by leans: WordLeans?) -> [String] {
        guard let leans else { return best.map(\.text) }
        return best.map { (cost: Double($0.rank) / 2_048 - leans.nats(for: $0.text), text: $0.text) }
            .enumerated()
            .sorted { ($0.element.cost, $0.offset) < ($1.element.cost, $1.offset) }
            .prefix(2)
            .map(\.element.text)
    }
}
