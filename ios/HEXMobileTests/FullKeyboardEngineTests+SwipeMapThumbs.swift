import CoreGraphics
import XCTest
@testable import HEX

/// The swipe map against swipes as thumbs make them, where the other swipe-map tests draw
/// straight lines through the keys' centres. Where each touch-down, turn and lift lands is
/// drawn from the bundled table's keys, which were fitted to real people's swipes
/// (`ios/scripts/fit-swipe-gaussians.py`: FUTO's and How We Swipe's training sets); the
/// turns are rounded, and the thumb slows where it lands, as one does. Seeded, so every run
/// swipes the same.
extension FullKeyboardEngineTests {
    private struct Dice {
        var state: UInt64

        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }

        mutating func unit() -> Double { Double(next() >> 11) / Double(1 << 53) }

        mutating func normal() -> Double {
            let u = max(unit(), 1e-12), v = unit()
            return (-2 * log(u)).squareRoot() * cos(2 * .pi * v)
        }
    }

    /// Where a thumb landed for one key of a swipe, from the key's drawn centre in pitches.
    private struct Landing {
        var key: Character
        var dx: Double
        var dy: Double
    }

    private struct ThumbSwipe {
        var word: String
        var path: [CGPoint]
        var times: [TimeInterval]
        var landings: [Landing]
    }

    /// One person's thumb: it lands for a key where the table says people do, moved by
    /// `lean` (pitches) and scattered `spread` times as widely.
    private struct Thumb {
        var table: SwipeDecoder.KeyGaussians
        var keys: TypingDecoder.Keys
        var lean = CGVector.zero
        var spread = 1.0
        var dice: Dice

        mutating func landing(on key: Character) -> Landing {
            let g = table.entry(for: key) ?? SwipeMapModel.neutral
            let a = dice.normal(), b = dice.normal()
            return Landing(
                key: key,
                dx: g.muX + Double(lean.dx) + spread * g.sigmaX * a,
                dy: g.muY + Double(lean.dy) + spread * g.sigmaY * (g.rho * a + (1 - g.rho * g.rho).squareRoot() * b)
            )
        }

        /// A swipe for `word`: down by its first key, through a landing by each key after
        /// it with the turn there rounded so that its tip is the landing, and up by its
        /// last, sampled 60 times a second at a thumb's pace, a third of it near a landing.
        mutating func swipe(_ word: String) -> ThumbSwipe? {
            var sequence: [Character] = []
            for character in word.lowercased() where keys.centres[character] != nil && sequence.last != character {
                sequence.append(character)
            }
            guard sequence.count >= 2 else { return nil }
            let pitch = keys.pitch
            var landings: [Landing] = []
            var stops: [CGPoint] = []
            for key in sequence {
                let landing = landing(on: key)
                let centre = keys.centres[key]!
                landings.append(landing)
                stops.append(CGPoint(x: centre.x + landing.dx * pitch.width, y: centre.y + landing.dy * pitch.height))
            }

            func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }
            func toward(_ from: CGPoint, _ to: CGPoint, by reach: CGFloat) -> CGPoint {
                let length = max(distance(from, to), 0.001)
                return CGPoint(x: from.x + (to.x - from.x) * reach / length, y: from.y + (to.y - from.y) * reach / length)
            }
            var line: [CGPoint] = [stops[0]]
            let rounding = 0.45 * min(pitch.width, pitch.height)
            for index in 1..<(stops.count - 1) {
                let stop = stops[index]
                let entry = toward(stop, stops[index - 1], by: min(rounding, distance(stop, stops[index - 1]) / 2))
                let exit = toward(stop, stops[index + 1], by: min(rounding, distance(stop, stops[index + 1]) / 2))
                // A curve from `entry` to `exit` whose middle is the landing.
                let control = CGPoint(x: 2 * stop.x - (entry.x + exit.x) / 2, y: 2 * stop.y - (entry.y + exit.y) / 2)
                line.append(entry)
                for step in 1...12 {
                    let t = CGFloat(step) / 12, u = 1 - t
                    line.append(CGPoint(
                        x: u * u * entry.x + 2 * u * t * control.x + t * t * exit.x,
                        y: u * u * entry.y + 2 * u * t * control.y + t * t * exit.y
                    ))
                }
            }
            line.append(stops[stops.count - 1])

            // Walk the line a sixtieth of a second at a time.
            let cruise = 22 * pitch.width, frame = 1.0 / 60
            var path = [line[0]]
            var times: [TimeInterval] = [0]
            var segment = 0
            var at = line[0]
            while segment < line.count - 1 {
                let nearest = stops.map { distance(at, $0) }.min() ?? 0
                var left = cruise * CGFloat(frame) * (0.3 + 0.7 * min(1, nearest / (0.7 * pitch.width)))
                while segment < line.count - 1 {
                    let ahead = distance(at, line[segment + 1])
                    if ahead > left {
                        at = toward(at, line[segment + 1], by: left)
                        break
                    }
                    left -= ahead
                    at = line[segment + 1]
                    segment += 1
                }
                path.append(at)
                times.append(times[times.count - 1] + frame)
            }
            return ThumbSwipe(word: word, path: path, times: times, landings: landings)
        }
    }

    private static let thumbWords = [
        "hello", "world", "about", "people", "there", "would", "their", "which", "could", "think",
        "other", "after", "first", "never", "these", "going", "where", "being", "every", "great",
        "might", "still", "found", "house", "again", "place", "right", "small", "thing", "water",
        "young", "money", "night", "point", "today", "quite", "black", "major", "exactly", "zebra",
        "before", "something", "through", "family", "morning", "question", "together", "problem", "always", "because",
        "another", "between", "country", "example", "general", "however", "important", "little", "number", "public",
    ]
    private static let thumbAsked = [
        "nothing", "second", "school", "system", "program", "during", "without", "group", "company", "change",
        "minute", "party", "result", "reason", "early", "person", "service", "friend", "father", "power",
        "office", "simple", "window", "garden", "letter", "summer", "winter", "market", "player", "silver",
        "bridge", "island", "planet", "police", "record", "travel", "yellow", "orange", "purple", "strong",
    ]

    /// Short words a key away from other words, where a thumb that lands off its key is
    /// read as the neighbour.
    private static let thumbShort = [
        "put", "pot", "pit", "but", "bit", "tip", "top", "our", "out", "for", "fit", "hit", "hot", "sit", "set", "sat",
        "pin", "pen", "pan", "ban", "bin", "ten", "tin", "tan", "ton", "win", "won", "wit", "wet", "net", "not", "nut",
        "get", "got", "gut", "let", "lot", "lit", "big", "bug", "bag", "dig", "dog", "dug", "rim", "ram", "sum", "sun",
    ]

    private func thumbDecoder() throws -> (SwipeDecoder, TypingDecoder.Keys, SwipeDecoder.KeyGaussians, [Character: SwipeDecoder.KeyGaussian]) {
        let model = try XCTUnwrap(TypingDecoderModel.bundled("en"))
        let keys = try XCTUnwrap(TypingDecoder.Keys(layout: KeyboardLayout(width: 402, language: .english)))
        let table = try XCTUnwrap(SwipeDecoder.KeyGaussians.bundled("en"))
        var priors: [Character: SwipeDecoder.KeyGaussian] = [:]
        for key in keys.centres.keys { priors[key] = table.entry(for: key) }
        return (SwipeDecoder(model: model), keys, table, priors)
    }

    /// Teaches `map` each of `thumb`'s swipes of `words` as the keyboard does: read against
    /// the map as it stands, and learned only if the word meant is one it was read as.
    private func teach(
        _ map: inout SwipeMapModel, _ words: [String], thumb: inout Thumb, decoder: SwipeDecoder,
        priors: [Character: SwipeDecoder.KeyGaussian]
    ) {
        var decoder = decoder
        for (index, word) in words.enumerated() {
            guard let swipe = thumb.swipe(word) else { continue }
            decoder.personal = map.profile(for: 1)
            let readings = decoder.decode(swipe.path, times: swipe.times, keys: thumb.keys, limit: 8).map { $0.text.lowercased() }
            guard readings.contains(word) else { continue }
            let trace = SwipeMapTrace(path: swipe.path, times: swipe.times, keys: thumb.keys, plane: 1, candidates: Set(readings))
            map.learn(trace.observations(for: word), plane: 1, priors: priors, now: TimeInterval(index))
        }
    }

    /// How many of `swipes` `decoder` reads as their word first.
    private func right(_ swipes: [ThumbSwipe], keys: TypingDecoder.Keys, decoder: SwipeDecoder) -> Int {
        swipes.filter { decoder.decode($0.path, times: $0.times, keys: keys, limit: 8).first?.text.lowercased() == $0.word }.count
    }

    /// A swipe's lessons are where the thumb landed: its touch-down and its lift exactly,
    /// unless that was more than a key off its key, and each turn within a tenth of a key
    /// of the landing it was rounded about.
    func testAThumbsSwipeTeachesWhereItLanded() throws {
        let (_, keys, table, _) = try thumbDecoder()
        var thumb = Thumb(table: table, keys: keys, lean: CGVector(dx: 0.15, dy: 0.1), dice: Dice(state: 0x7AB5_0001))
        var ends = 0, landedEnds = 0, turns = 0, turnMiss = 0.0
        for word in Self.thumbWords {
            let swipe = try XCTUnwrap(thumb.swipe(word))
            let trace = SwipeMapTrace(path: swipe.path, times: swipe.times, keys: keys, plane: 1, candidates: [word])
            let sequence = try XCTUnwrap(trace.sequence(of: word))
            XCTAssertEqual(sequence, swipe.landings.map(\.key))
            let touches = trace.observations(for: word)
            for landing in [swipe.landings[0], swipe.landings[swipe.landings.count - 1]]
            where hypot(landing.dx, landing.dy) <= SwipeMapTrace.endsGate {
                landedEnds += 1
            }
            var from = 0
            for touch in touches {
                switch touch.kind {
                case .start:
                    XCTAssertEqual(touch.dx, swipe.landings[0].dx, accuracy: 1e-6, word)
                    XCTAssertEqual(touch.dy, swipe.landings[0].dy, accuracy: 1e-6, word)
                    ends += 1
                case .end:
                    let last = swipe.landings[swipe.landings.count - 1]
                    XCTAssertEqual(touch.dx, last.dx, accuracy: 1e-6, word)
                    XCTAssertEqual(touch.dy, last.dy, accuracy: 1e-6, word)
                    ends += 1
                case .corner:
                    // The turns come in the word's order.
                    let index = try XCTUnwrap(swipe.landings[(from + 1)...].firstIndex { $0.key == touch.key }, word)
                    from = index
                    turnMiss += hypot(touch.dx - swipe.landings[index].dx, touch.dy - swipe.landings[index].dy)
                    turns += 1
                }
            }
        }
        XCTAssertEqual(ends, landedEnds, "a thumb that slows to land teaches each end that landed within a key of its key")
        XCTAssertGreaterThanOrEqual(ends, 2 * Self.thumbWords.count - 4, "which is nearly every one")
        XCTAssertGreaterThan(turns, Self.thumbWords.count, "and more than a turn a word")
        XCTAssertLessThan(turnMiss / Double(turns), 0.1, "a turn is learned where the thumb rounded it")
    }

    /// Someone who swipes as the bundled table says people do teaches the map the table's
    /// own keys: each stays where it was and the size it was, the map claims to explain
    /// their swipes no better than the table did, and their swipes read as they did.
    func testSwipingAsTheBundledTableSaysLeavesTheKeysAsTheyAre() throws {
        let (decoder, keys, table, priors) = try thumbDecoder()
        var thumb = Thumb(table: table, keys: keys, dice: Dice(state: 0x7AB5_0002))
        var map = SwipeMapModel()
        for _ in 0..<5 { teach(&map, Self.thumbWords, thumb: &thumb, decoder: decoder, priors: priors) }
        let plane = try XCTUnwrap(map.planes.first)
        XCTAssertGreaterThan(plane.swipes, 250)

        var sizes: [Double] = [], moved: [Double] = []
        for (letter, stats) in plane.keys where stats.n >= 25 {
            let key = try XCTUnwrap(letter.first)
            let prior = try XCTUnwrap(priors[key])
            let learned = SwipeMapModel.gaussian(prior: prior, stats: stats)
            sizes.append(learned.sigmaX / prior.sigmaX)
            sizes.append(learned.sigmaY / prior.sigmaY)
            moved.append(hypot(learned.muX - prior.muX, learned.muY - prior.muY))
            XCTAssertEqual(learned.sigmaX / prior.sigmaX, 1, accuracy: 0.2, "\(letter) is as wide as it was")
            XCTAssertEqual(learned.sigmaY / prior.sigmaY, 1, accuracy: 0.2, "\(letter) is as tall as it was")
        }
        XCTAssertGreaterThan(moved.count, 15, "most letters were swiped enough to tell")
        XCTAssertEqual(sizes.reduce(0, +) / Double(sizes.count), 1, accuracy: 0.05, "the keys are the size the table has them")
        XCTAssertLessThan(moved.reduce(0, +) / Double(moved.count), 0.05, "and where it has them")
        let gain = plane.gains.reduce(0, +) / Float(plane.gains.count)
        XCTAssertEqual(gain, 0, accuracy: 0.05, "nothing to explain better")

        var asked: [ThumbSwipe] = []
        for word in Self.thumbAsked + Self.thumbAsked + Self.thumbShort + Self.thumbShort + Self.thumbShort {
            asked.append(try XCTUnwrap(thumb.swipe(word)))
        }
        let without = right(asked, keys: keys, decoder: decoder)
        var personal = decoder
        personal.personal = try XCTUnwrap(map.profile(for: 1), "the map is read")
        let with = right(asked, keys: keys, decoder: personal)
        XCTAssertGreaterThan(without, asked.count * 3 / 4, "the table reads such swipes")
        XCTAssertLessThanOrEqual(abs(with - without), 4, "and the map reads them the same: \(with) against \(without) of \(asked.count)")
    }

    /// A thumb that lands low and right of where people's do is read better once the map
    /// has learned it: more of its swipes are read as their word than against the table,
    /// long words and, most of all, short ones a key away from another word.
    func testAThumbThatLeansIsReadBetterOnceTheMapKnowsIt() throws {
        let (decoder, keys, table, priors) = try thumbDecoder()
        var thumb = Thumb(table: table, keys: keys, lean: CGVector(dx: 0.3, dy: 0.3), dice: Dice(state: 0x7AB5_0003))
        var map = SwipeMapModel()
        for _ in 0..<4 { teach(&map, Self.thumbWords, thumb: &thumb, decoder: decoder, priors: priors) }
        let plane = try XCTUnwrap(map.planes.first)
        XCTAssertTrue(plane.engaged)
        XCTAssertGreaterThan(plane.gains.reduce(0, +) / Float(plane.gains.count), 0.5, "the map explains this thumb's swipes better")
        let prior = try XCTUnwrap(priors["e"])
        let e = SwipeMapModel.gaussian(prior: prior, stats: plane.keys["e"])
        XCTAssertEqual(e.muX - prior.muX, 0.3, accuracy: 0.08, "E is where this thumb lands for it")
        XCTAssertEqual(e.muY - prior.muY, 0.3, accuracy: 0.08)

        var long: [ThumbSwipe] = [], short: [ThumbSwipe] = []
        for word in Self.thumbAsked + Self.thumbAsked { long.append(try XCTUnwrap(thumb.swipe(word))) }
        for word in Self.thumbShort + Self.thumbShort + Self.thumbShort { short.append(try XCTUnwrap(thumb.swipe(word))) }
        var personal = decoder
        personal.personal = try XCTUnwrap(map.profile(for: 1))
        let longWithout = right(long, keys: keys, decoder: decoder), longWith = right(long, keys: keys, decoder: personal)
        let shortWithout = right(short, keys: keys, decoder: decoder), shortWith = right(short, keys: keys, decoder: personal)
        XCTAssertGreaterThan(longWith, longWithout, "long words: \(longWith) against \(longWithout) of \(long.count)")
        XCTAssertGreaterThan(longWith, long.count * 9 / 10)
        XCTAssertGreaterThanOrEqual(shortWith, shortWithout + 15, "short words: \(shortWith) against \(shortWithout) of \(short.count)")
    }
}
