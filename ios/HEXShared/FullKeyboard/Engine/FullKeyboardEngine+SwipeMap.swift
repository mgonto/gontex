import CoreGraphics
import Foundation

/// The keys' side of the swipe map (`SwipeMap`): what a swipe reads from it, the swipes
/// kept until the text shows which word each meant (`SwipeLessons`), and teaching the map
/// once it does. Only where Learn how I type may learn (`learning`: its switch on, a text
/// field that takes autocorrect, never a password, code, address or secure field).
@MainActor
extension FullKeyboardEngine {
    /// The map a swipe on the keys reads now: nil with Learn how I type off, off the
    /// letters page, until enough swipes were learned on these keys, and while they read
    /// better without it.
    var swipeMapProfile: SwipeMapProfile? {
        swipeMap?.reading(layout, layoutRevision: layoutRevision).profile
    }

    /// A swipe just read, to learn from once its word is known: `path` and `times` as the
    /// decoder had them, `keys` as drawn, and `readings`, every word it was read as. Nil
    /// where nothing may be learned.
    func swipeMapTrace(
        path: [CGPoint], times: [TimeInterval], keys: TypingDecoder.Keys, readings: [String]
    ) -> SwipeMapTrace? {
        guard let swipeMap, learning != nil, target.isSecureTextEntry != true, path.count >= 2,
              let plane = swipeMap.reading(layout, layoutRevision: layoutRevision).plane else { return nil }
        return SwipeMapTrace(
            path: path, times: times.count == path.count ? times : nil, keys: keys, plane: plane,
            candidates: Set(readings.map { $0.lowercased() })
        )
    }

    /// `keys` as swipes read them without the map: the bundled table's on a QWERTY it
    /// describes, and elsewhere none, which the map takes as neutral keys.
    func swipeMapPriors(for keys: TypingDecoder.Keys) -> [Character: SwipeDecoder.KeyGaussian] {
        guard SwipeDecoder.isStandardQwerty(keys),
              let table = SwipeDecoder.KeyGaussians.bundled(language.rawValue) else { return [:] }
        var out: [Character: SwipeDecoder.KeyGaussian] = [:]
        for key in keys.centres.keys { out[key] = table.entry(for: key) }
        return out
    }

    /// A word ended at the cursor (`ownWordEnded`): the swiped word before it, still in
    /// place, is one its swipe meant.
    func swipeWordEnded(_ token: String?, before: String, ending: SwipeLessons.Ending) {
        for lesson in swipeRetries.lessons.wordEnded(before: before, token: token, ending: ending) {
            teach(lesson)
        }
    }

    /// The keyboard rewrote the swiped word `word` once the next word was in (Smart context
    /// autocorrect): if the map just learned its swipe as that word, it takes that back.
    func swipeLessonRewritten(_ word: String) {
        let lessons = swipeRetries.lessons
        guard let taught = lessons.lastTaught, taught.lesson.word.lowercased() == word.lowercased() else { return }
        lessons.lastTaught = nil
        unteach(taught, reason: "rewritten")
    }

    /// The keys are about to delete the last `count` characters of `before`: a swiped word
    /// the map just learned that this reaches into was not the one meant
    /// (`SwipeLessons.erasing`).
    func swipeLessonWillErase(_ count: Int, from before: String?) {
        guard let before, let taught = swipeRetries.lessons.erasing(count, from: before) else { return }
        unteach(taught, reason: "deleted")
    }

    private func unteach(_ taught: SwipeLessons.Taught, reason: String) {
        guard let swipeMap else { return }
        // The last first: the map drops the newest swipe's gain each time.
        for swipe in taught.swipes.reversed() { swipeMap.unlearn(swipe.observations, plane: swipe.plane) }
        typingLog?.ui("swipe_unlearn", [
            TypingLogField("reason", .string(reason)),
            TypingLogField("swipes", .int(taught.swipes.count)),
            TypingLogField("active", .bool(swipeMapProfile != nil)),
        ])
    }

    /// Teaches the map each of `lesson`'s swipes that was read as its word among others:
    /// the swipe that typed it always was, and one taken back before it only if so.
    private func teach(_ lesson: SwipeLessons.Lesson) {
        countSwipeCorrection(lesson)
        guard let swipeMap else { return }
        let word = lesson.word.lowercased()
        var taught = SwipeLessons.Taught(lesson: lesson, swipes: [])
        for (index, trace) in lesson.traces.enumerated() where trace.candidates.contains(word) {
            let quality = index == 0 ? lesson.quality : .retried
            let observations = trace.observations(for: word, weight: quality.weight)
            guard let gain = swipeMap.learn(observations, plane: trace.plane, priors: swipeMapPriors(for: trace.keys)) else { continue }
            taught.swipes.append((trace.plane, observations))
            typingLog?.ui("swipe_learn", [
                TypingLogField("quality", .string(quality.rawValue)),
                TypingLogField("touches", .int(observations.count)),
                TypingLogField("gain", .number(Double(gain), places: 3)),
                TypingLogField("active", .bool(swipeMapProfile != nil)),
            ])
        }
        if !taught.swipes.isEmpty { swipeRetries.lessons.lastTaught = taught }
    }
}
