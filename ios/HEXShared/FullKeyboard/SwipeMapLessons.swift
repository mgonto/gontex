import CoreGraphics
import Foundation

/// One place a swipe's path was when a key was meant, from that key's drawn centre in key
/// pitches: what the swipe map learns from (`SwipeMapKeyStats.add`).
nonisolated struct SwipeMapObservation: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        /// Where the finger went down, for the word's first key.
        case start
        /// Where it lifted, for the last.
        case end
        /// Where the path turned, for a key in between that the word turns sharply at.
        case corner
    }

    var key: Character
    var dx: Double
    var dy: Double
    var weight: Double
    var kind: Kind
}

/// A finished swipe kept until the text shows which word it meant: its path as the decoder
/// read it, the keys as drawn, the key plane, and the words the decoder read it as. In
/// memory only, a few at a time; only `SwipeMapObservation`s' sums are ever saved.
nonisolated struct SwipeMapTrace: Sendable {
    var path: [CGPoint]
    var times: [TimeInterval]?
    var keys: TypingDecoder.Keys
    var plane: UInt64
    /// Lowercased.
    var candidates: Set<String>

    /// A touch-down or lift farther than this from its key (pitches) teaches nothing, and
    /// one past `endsTaper` counts for less the farther it is.
    static let endsGate = 1.0
    static let endsTaper = 0.6
    static let cornerGate = 0.85
    static let cornerTaper = 0.5
    static let cornerWeight = 0.5
    /// A key the word turns at by at least 60° is a corner.
    static let cornerCosine = 0.5
    /// The path turns where it falls short of a straight line: where the points
    /// `turnReach` of path (pitches) before and after are no farther apart than this much
    /// of the path between them. 0.92 is a change of direction of 45°; a finger's wobble
    /// is far straighter.
    static let turnStraightness = 0.92
    static let turnReach = 0.4

    /// The keys `word`'s path runs through in order, a key meant twice running once: an
    /// accented letter is its plain key's, ß is S's, an apostrophe or hyphen no key's. Nil
    /// when a letter has no key here or the word is one key.
    func sequence(of word: String) -> [Character]? {
        var out: [Character] = []
        for character in word.lowercased() {
            if character == "'" || character == "’" || character == "-" { continue }
            let key: Character
            if keys.centres[character] != nil {
                key = character
            } else if character == "ß", keys.centres["s"] != nil {
                key = "s"
            } else if let plain = String(character).folding(options: .diacriticInsensitive, locale: nil).first,
                      keys.centres[plain] != nil {
                key = plain
            } else {
                return nil
            }
            if out.last != key { out.append(key) }
        }
        return out.count >= 2 ? out : nil
    }

    /// What this swipe teaches if it meant `word`: its touch-down for the first key and its
    /// lift for the last, unless the thumb was already moving fast there (the decoder reads
    /// those ends where the thumb was heading, not where the touch was), and, for each key
    /// the word turns sharply at, the turn the path made nearest it. Where the path turned
    /// is where it was for that key; the point of it nearest the key is not, for a path
    /// that runs past a key off to one side comes nearest it before or after its turn.
    /// `weight` is how sure the word is (`SwipeLessons.Quality`).
    func observations(for word: String, weight: Double = 1) -> [SwipeMapObservation] {
        typealias Vec = SwipeDecoder.Vec
        let pitch = Vec(x: Double(keys.pitch.width), y: Double(keys.pitch.height))
        guard weight > 0, pitch.x > 0, pitch.y > 0, let sequence = sequence(of: word),
              let gesture = SwipeDecoder.Gesture(path, times: times, pitch: pitch, parameters: SwipeDecoder.Parameters()),
              gesture.raw.count >= 2 else { return [] }
        let centres: [Vec] = sequence.compactMap { key in
            keys.centres[key].map { Vec(x: Double($0.x) / pitch.x, y: Double($0.y) / pitch.y) }
        }
        guard centres.count == sequence.count else { return [] }
        let line = gesture.raw
        guard let last = line.last else { return [] }
        var out: [SwipeMapObservation] = []

        func add(_ point: Vec, key index: Int, kind: SwipeMapObservation.Kind, gate: Double, taper: Double, weight: Double) {
            let dx = point.x - centres[index].x, dy = point.y - centres[index].y
            let reach = (dx * dx + dy * dy).squareRoot()
            guard reach <= gate else { return }
            out.append(SwipeMapObservation(
                key: sequence[index], dx: dx, dy: dy, weight: weight * (reach <= taper ? 1 : taper / reach), kind: kind
            ))
        }

        if gesture.kinematics.startBlend <= 0 {
            add(line[0], key: 0, kind: .start, gate: Self.endsGate, taper: Self.endsTaper, weight: weight)
        }
        if centres.count > 2 {
            let turns = Self.turns(in: line)
            // The keys come in order, so each key's turn is after the one before's.
            var after = 0
            for index in 1..<(centres.count - 1) {
                let ax = centres[index].x - centres[index - 1].x, ay = centres[index].y - centres[index - 1].y
                let bx = centres[index + 1].x - centres[index].x, by = centres[index + 1].y - centres[index].y
                let lengths = (ax * ax + ay * ay).squareRoot() * (bx * bx + by * by).squareRoot()
                guard lengths > 0, (ax * bx + ay * by) / lengths <= Self.cornerCosine else { continue }
                var nearest: (at: Int, reach: Double)?
                for at in turns where at > after {
                    let reach = SwipeDecoder.distance(line[at], centres[index])
                    if reach <= Self.cornerGate, reach < nearest?.reach ?? .infinity { nearest = (at, reach) }
                }
                guard let nearest else { continue }
                after = nearest.at
                add(line[nearest.at], key: index, kind: .corner, gate: Self.cornerGate, taper: Self.cornerTaper,
                    weight: weight * Self.cornerWeight)
            }
        }
        if gesture.kinematics.endForwardBlend + gesture.kinematics.endBackwardBlend <= 0 {
            add(last, key: centres.count - 1, kind: .end, gate: Self.endsGate, taper: Self.endsTaper, weight: weight)
        }
        return out
    }

    /// Where `line` turns: the indexes of its points where its direction changes by 45° or
    /// more, the sharpest point of each turn, in order. Never its two ends. Measured by how
    /// far the path falls short of a straight line there, which is least exactly at a
    /// turn's point; the change of direction alone is the same all along a path that
    /// doubles straight back.
    static func turns(in line: [SwipeDecoder.Vec]) -> [Int] {
        typealias Vec = SwipeDecoder.Vec
        guard line.count >= 3 else { return [] }
        var along = [0.0]
        for index in 1..<line.count { along.append(along[index - 1] + SwipeDecoder.distance(line[index - 1], line[index])) }
        let total = along[line.count - 1]
        guard total > 0 else { return [] }

        /// The point `distance` along the line, looked for from segment `hint` on.
        func point(at distance: Double, from hint: inout Int) -> Vec {
            while hint + 1 < line.count - 1, along[hint + 1] < distance { hint += 1 }
            let span = along[hint + 1] - along[hint]
            let t = span > 0 ? max(0, min(1, (distance - along[hint]) / span)) : 0
            return Vec(x: line[hint].x + (line[hint + 1].x - line[hint].x) * t, y: line[hint].y + (line[hint + 1].y - line[hint].y) * t)
        }

        var sharp: [(at: Int, straightness: Double)] = []
        var behind = 0, ahead = 0
        for index in 1..<(line.count - 1) {
            let from = max(0, along[index] - turnReach), to = min(total, along[index] + turnReach)
            guard to - from > 1e-9 else { continue }
            let straightness = SwipeDecoder.distance(point(at: from, from: &behind), point(at: to, from: &ahead)) / (to - from)
            if straightness <= turnStraightness { sharp.append((index, straightness)) }
        }
        // One point a turn: the sharpest, and none of the points within reach of it.
        var out: [Int] = []
        for candidate in sharp.sorted(by: { $0.straightness != $1.straightness ? $0.straightness < $1.straightness : $0.at < $1.at })
        where !out.contains(where: { abs(along[$0] - along[candidate.at]) < turnReach }) {
            out.append(candidate.at)
        }
        return out.sorted()
    }
}

/// Which word each swipe meant, worked out from what happens to the word it typed, for the
/// swipe map to learn from:
/// - the word stood: the next word was finished right after it, with it still there;
/// - another reading was picked for it in the strip, and that one stood;
/// - delete took it back and the next swipe there typed a word that stood, or the word
///   was tapped in instead: the swipe taken back meant that word too, if the decoder had
///   read it as that word among others;
/// - some of its letters were deleted and others tapped in their place: the same, with the
///   word it was made into (`rewritten`);
/// - the message was sent with it in place (`Ending.sent`): nothing follows the last word
///   of a message, and a correction made right before sending is as much a correction.
///   Nine days of Record typing logs: of 1,105 swipes 287 were followed by nothing but the
///   send, 29 of them readings picked in the strip and 11 swipes made again.
/// A word taken back with nothing after it teaches nothing. One its path was never read
/// as teaches the map nothing, and still counts as a swipe put right (`Lesson.rejected`).
/// A word that stood and is deleted right after, with the word that followed it, did not:
/// what its swipe taught is taken back (`erasing`), and the swipe waits for the word that
/// goes in there instead.
@MainActor
final class SwipeLessons {
    enum Quality: String {
        case stood, retried, picked

        var weight: Double {
            switch self {
            case .stood: 1
            case .retried: 1.5
            case .picked: 2
            }
        }
    }

    struct Lesson {
        /// The swipe that typed the word, then the swipes before it at the same place whose
        /// words were taken back. For a word tapped in there, only the swipes read as it
        /// among others, which may be none: the lesson then only counts (`rejected`).
        var traces: [SwipeMapTrace]
        var word: String
        /// How the first trace's word came to be: the others are always `retried`.
        var quality: Quality
        /// The words swipes typed at this place before `word`, each taken back or replaced
        /// in the strip: what the corrections count (`WordUseStore.noteCorrection`).
        var rejected: [String] = []
        /// The end of the text right after the word, and whether that is all of the text.
        var tail = ""
        var whole = false

        /// Where the word ends in `text`, nil when it is not where it went in.
        func end(in text: String) -> String.Index? {
            guard !tail.isEmpty else { return nil }
            return text.range(of: tail, options: whole ? .anchored : .backwards)?.upperBound
        }
    }

    /// A lesson the map learned, and what each of its swipes taught, in order.
    struct Taught {
        var lesson: Lesson
        var swipes: [(plane: UInt64, observations: [SwipeMapObservation])]
    }

    static let tailLength = 48
    static let traceLimit = 4

    /// The swiped word at the cursor, until the next word shows whether it stood.
    private(set) var staged: Lesson?
    /// Swipes whose word delete took back, the words they had typed, and the text they went
    /// in after.
    private var takenBack: (traces: [SwipeMapTrace], words: [String], place: String)?
    /// The lesson learned last, to take back if its word is deleted right after (`erasing`)
    /// or the keyboard rewrites it after all (`FullKeyboardEngine.swipeLessonRewritten`).
    var lastTaught: Taught?

    /// A swipe typed `word` after `place` (the text before it, less trailing spaces);
    /// `before` is the text up to the word's end. `trace` is nil where nothing is learned.
    func typed(_ trace: SwipeMapTrace?, word: String, before: String, place: String) {
        let carried = takenBack?.place == place ? takenBack?.traces ?? [] : []
        let rejected = takenBack?.place == place ? takenBack?.words ?? [] : []
        takenBack = nil
        guard let trace else {
            staged = nil
            return
        }
        staged = Self.lesson(
            Array(([trace] + carried).prefix(Self.traceLimit)), word: word, quality: .stood, before: before, rejected: rejected
        )
    }

    /// `word`'s lesson, `before` being the text up to its end.
    private static func lesson(
        _ traces: [SwipeMapTrace], word: String, quality: Quality, before: String, rejected: [String] = []
    ) -> Lesson {
        Lesson(
            traces: traces, word: word, quality: quality, rejected: Array(rejected.prefix(traceLimit)),
            tail: String(before.suffix(tailLength)), whole: before.count <= tailLength
        )
    }

    /// Another reading was picked in the strip for the word just swiped: the swipe meant
    /// that one, if it stands. A reading of several words (a text replacement) says nothing.
    func picked(_ word: String, before: String) {
        guard let swiped = staged else { return }
        staged = word.contains(where: \.isWhitespace)
            ? nil : Self.lesson(swiped.traces, word: word, quality: .picked, before: before, rejected: [swiped.word] + swiped.rejected)
    }

    /// Delete took the swiped word back, leaving `place` before the cursor.
    func tookBack(place: String) {
        if let staged { takenBack = (staged.traces, [staged.word] + staged.rejected, place) }
        staged = nil
    }

    /// Delete is about to take the last `count` characters of `before`. Where that reaches
    /// into the word learned last, its swipe did not mean it after all: returns the lesson
    /// for the map to take back, and keeps its swipes for the word that goes in there
    /// instead, as `tookBack` does for a word nothing followed yet.
    func erasing(_ count: Int, from before: String) -> Taught? {
        guard let taught = lastTaught, let end = taught.lesson.end(in: before),
              before.distance(from: end, to: before.endIndex) < count else { return nil }
        staged = nil
        lastTaught = nil
        takenBack = (
            taught.lesson.traces, [taught.lesson.word] + taught.lesson.rejected,
            String(Self.trimmed(before[..<end].dropLast(taught.lesson.word.count)))
        )
        return taught
    }

    /// How a word came to end at the cursor.
    enum Ending {
        /// A space, a mark or a new line after a word that stays as typed.
        case typed
        /// Autocorrect or a text replacement took the word's place.
        case corrected
        /// A swipe is going in after it.
        case swipe
        /// The host emptied the field with the word in it, as most apps do when a message
        /// is sent: the last word ends there, and nothing will follow it.
        case sent
    }

    /// A word ended at the cursor (`FullKeyboardEngine.ownWordEnded`): `before` is the text
    /// up to its end, or with `corrected` up to its start, and `token` the word when it
    /// stays as typed. Returns what can be learned now: the staged word once a word after
    /// it is finished with it still in place, or the message is sent with it in place; the
    /// word it was rewritten into by hand; and the swipes taken back here, put right to
    /// `token` tapped where they went in.
    func wordEnded(before: String, token: String?, ending: Ending) -> [Lesson] {
        var out: [Lesson] = []
        let token = token.flatMap { $0.isEmpty ? nil : $0 }
        let byHand = ending == .typed || ending == .sent
        if let lesson = staged, let stood = Self.stands(lesson, in: before, token: token, ending: ending) {
            if stood {
                out.append(lesson)
            } else if byHand, let token, let fixed = Self.rewritten(lesson, as: token, in: before) {
                out.append(fixed)
            }
            staged = nil
        }
        // A swipe going in is `typed`'s to match with the swipes taken back.
        guard ending != .swipe, let taken = takenBack else { return out }
        guard byHand else {
            takenBack = nil
            return out
        }
        guard let token, before.hasSuffix(token) else { return out }
        // Back where the swipe went in, the word before it ends again: a space, say.
        if Self.trimmed(Substring(before)) == taken.place { return out }
        if Self.trimmed(before.dropLast(token.count)) == taken.place {
            out.append(Self.putRight(taken.traces, to: token, before: before, rejected: taken.words))
        }
        takenBack = nil
        return out
    }

    /// The lesson of swipes whose words (`rejected`) gave way to `token`, tapped where they
    /// went in: the swipes read as `token` among others meant it, and teach the map; the
    /// others only count as swipes put right to it.
    private static func putRight(_ traces: [SwipeMapTrace], to token: String, before: String, rejected: [String]) -> Lesson {
        lesson(
            traces.filter { $0.candidates.contains(token.lowercased()) }, word: token, quality: .retried, before: before,
            rejected: rejected
        )
    }

    /// `lesson`'s word made into `token` by hand where it went in, some of its letters
    /// deleted and others tapped: the swipe meant `token`, as when delete takes the whole
    /// word back and it is tapped in (Record typing logs: a two-letter word swiped one key
    /// off, its last letter deleted and tapped again). Nil when `token` is somewhere else,
    /// and when it is the swiped word with letters added, a plural or an ending tapped on,
    /// which the swipe did type.
    static func rewritten(_ lesson: Lesson, as token: String, in before: String) -> Lesson? {
        let word = lesson.word.lowercased()
        guard before.hasSuffix(token), !token.lowercased().hasPrefix(word), lesson.tail.lowercased().hasSuffix(word) else {
            return nil
        }
        let start = before.dropLast(token.count), was = lesson.tail.dropLast(word.count)
        guard lesson.whole ? start == was : !was.isEmpty && start.hasSuffix(was) else { return nil }
        return putRight(lesson.traces, to: token, before: before, rejected: [lesson.word] + lesson.rejected)
    }

    func forget() {
        staged = nil
        takenBack = nil
        lastTaught = nil
    }

    /// Whether `lesson`'s word is shown to have stood by the word ending now: true when a
    /// later word ends with it still where it went in, or the message is sent with it
    /// there, false when it is no longer there, nil when it is the swiped word itself that
    /// ends (a space or a mark after it), which shows nothing yet.
    static func stands(_ lesson: Lesson, in before: String, token: String?, ending: Ending) -> Bool? {
        /// Whether `text`, less the space and marks it ends in, ends as the text did right
        /// after the swiped word.
        func follows(_ text: Substring, separated: Bool) -> Bool {
            var rest = text
            var separators = 0
            while let last = rest.last, !last.isLetter, !last.isNumber, last != "'", last != "’" {
                rest = rest.dropLast()
                separators += 1
            }
            guard separators <= 3, separators > 0 || !separated else { return false }
            return lesson.whole ? rest == lesson.tail : rest.hasSuffix(lesson.tail)
        }
        let text = Substring(before)
        let later = token.map { before.hasSuffix($0) && follows(before.dropLast($0.count), separated: true) } ?? false
        switch ending {
        case .swipe, .sent: return follows(text, separated: false) || later
        case .corrected: return follows(text, separated: true)
        case .typed:
            if lesson.whole ? before == lesson.tail : before.hasSuffix(lesson.tail) { return nil }
            return token == nil ? nil : later
        }
    }

    private static func trimmed(_ text: Substring) -> Substring {
        var text = text
        while text.last == " " { text = text.dropLast() }
        return text
    }
}
