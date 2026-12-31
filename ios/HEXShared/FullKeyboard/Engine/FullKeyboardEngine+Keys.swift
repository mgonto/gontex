import QuartzCore
import UIKit

/// What the engine hands Spatial autocorrect and Record typing logs when the keys or the
/// field change: the letter keys to read taps against, and the keys' and shift's state.
@MainActor
extension FullKeyboardEngine {
    /// The letter keys Spatial autocorrect scores taps against: this layout's, moved by
    /// `tapOffsets`; once Adaptive touch has a profile in use, by its personal centres
    /// instead, with the others beside them as the baseline no correction may go past
    /// (`AutocorrectEngine.decoderBaselineKeys`). Until it has one (too little evidence, a
    /// typist who lands on the centres, a grip it doesn't know) the keys read exactly as with
    /// it off: it is on for everyone, and must cost no one what Learn how I type already
    /// learned. Off the letters page the last letters page's stay: a closing mark from the
    /// 123 page still reads the word's taps ("ofthe." -> "of the.").
    func syncDecoderKeys() {
        hitOffsets = [:]
        hitUsage = [:]
        guard let keys = TypingDecoder.Keys(layout: layout, offsets: tapOffsets) else { return }
        autocorrect.decoderGeometricKeys = tapOffsets.isEmpty ? keys : TypingDecoder.Keys(layout: layout)
        guard let adaptive = adaptiveTouch?.offsets(for: layout), !adaptive.isEmpty,
              let personal = TypingDecoder.Keys(layout: layout, offsets: adaptive) else {
            autocorrect.decoderKeys = keys
            autocorrect.decoderBaselineKeys = nil
            return
        }
        autocorrect.decoderKeys = personal
        autocorrect.decoderBaselineKeys = personal == keys ? nil : keys
        if adaptiveHitTest {
            hitOffsets = adaptive
            hitUsage = adaptiveTouch?.usage(for: layout) ?? [:]
        }
    }

    /// How far past a key's hit frame (in key pitches) a touch may be read as that key, and by
    /// how many nats that key must fit the touch better than the key under it.
    static let hitReach: CGFloat = 0.25
    static let hitMargin = 0.25
    /// How much nearer a neighbour's centre must have come than the key's own went to meet
    /// it, in the decoder's standard deviations (about 0.06 of a key, what makes a key one
    /// your taps plainly miss, `AdaptiveTouchModel.establishedShift`), before their border
    /// moves at all; and the most how much oftener you type one of the two may count, in nats.
    static let hitApproach: CGFloat = 0.2
    static let hitUsageCap = 1.5
    static let hitUsageFloor = 10.0

    private static func letter(of key: KeyboardKey) -> Character? {
        guard !key.isNumberRow, let c = key.character, c.count == 1, let letter = c.first, letter.isLetter else { return nil }
        return letter
    }

    /// The border between `stock` and the letter key `other` beside it, as your own taps
    /// (Adaptive touch) put it, along the line between the two keycaps' centres and in the
    /// decoder's standard deviations. Nil when it is where the keys draw it.
    private struct PersonalBorder {
        /// From `stock`'s keycap centre to `other`'s.
        var apart: CGFloat
        /// How far each centre moved toward the other key, never negative.
        var stock: CGFloat
        var other: CGFloat
        /// How much oftener you type `other` than `stock`, in nats, inside `hitUsageCap`.
        var usage: Double
        /// A point's offset from `stock`'s keycap centre times this is how far along the line it is.
        var along: CGVector
        /// One deviation along the line, in points.
        var deviation: CGFloat

        /// By how many nats a touch `t` along the line is likelier meant for `other`: the two
        /// centres' fit, and how often you type each.
        func gain(at t: CGFloat) -> Double {
            let mine = t - stock, theirs = t - (apart - other)
            return Double(0.5 * (mine * mine - theirs * theirs)) + usage
        }

        /// The same with both centres where the keycaps are and nothing known of your use:
        /// what the hit frames already decide.
        func drawnGain(at t: CGFloat) -> Double {
            Double(0.5 * (t * t - (t - apart) * (t - apart)))
        }

        /// How many deviations `other`'s side reaches past the midpoint of the keycaps.
        var shift: CGFloat {
            let between = apart - other - stock
            guard between > 0 else { return 0 }
            return max(0, (other - stock) / 2 + CGFloat(usage) / between)
        }
    }

    /// Only a centre that came toward the other key moves their border (`hitApproach`). A
    /// key your taps land left of gains ground from its left neighbour and gives none to its
    /// right one: where the taps for the right neighbour land is that key's own centre to
    /// say. Counting both moves, as the midpoint between two centres does, gave the right
    /// edge of "n" to "m" because taps meant for "n" often came down on "b". And once a
    /// border moves, how often you type each of the two counts as it does for any two
    /// things told apart by where they land: of taps on the edge of "x" beside "c", nearly
    /// all are for "c" when "c" is typed twenty times as often (three days of Record typing
    /// logs: 24 taps meant for "c" came down on "x", and 4 were meant for "x" at all).
    private func personalBorder(of other: KeyboardKey, with stock: KeyboardKey) -> PersonalBorder? {
        guard let mine = Self.letter(of: stock), let theirs = Self.letter(of: other),
              let pitch = autocorrect.decoderKeys?.pitch, pitch.width > 0, pitch.height > 0 else { return nil }
        let spread = TypingDecoder.Parameters()
        let sx = pitch.width * CGFloat(spread.sigmaX), sy = pitch.height * CGFloat(spread.sigmaY)
        let dx = (other.frame.midX - stock.frame.midX) / sx, dy = (other.frame.midY - stock.frame.midY) / sy
        let apart = (dx * dx + dy * dy).squareRoot()
        guard apart > 0 else { return nil }
        let ux = dx / apart, uy = dy / apart
        func toward(_ letter: Character, _ sign: CGFloat) -> CGFloat {
            guard let offset = hitOffsets[letter] else { return 0 }
            return max(0, sign * (offset.dx / sx * ux + offset.dy / sy * uy))
        }
        let stockMoved = toward(mine, 1), otherMoved = toward(theirs, -1)
        guard otherMoved - stockMoved > Self.hitApproach else { return nil }
        let often = log(((hitUsage[theirs] ?? 0) + Self.hitUsageFloor) / ((hitUsage[mine] ?? 0) + Self.hitUsageFloor))
        return PersonalBorder(
            apart: apart, stock: stockMoved, other: otherMoved,
            usage: min(Self.hitUsageCap, max(-Self.hitUsageCap, often)),
            along: CGVector(dx: ux / sx, dy: uy / sy),
            deviation: ((ux * sx) * (ux * sx) + (uy * sy) * (uy * sy)).squareRoot()
        )
    }

    /// How many points `other`'s side of its border with `stock` moved into `stock`, by your
    /// own taps (`personalBorder`), never past `hitReach`. Zero with no profile in use.
    func borderShift(of other: KeyboardKey, into stock: KeyboardKey) -> CGFloat {
        guard adaptiveHitTest, !hitOffsets.isEmpty, let border = personalBorder(of: other, with: stock) else { return 0 }
        return min(border.shift * border.deviation, Self.hitReach * layout.swipePitch)
    }

    /// The letter key a touch at `point` is read as (`adaptiveHitTest`) when your own taps
    /// (Adaptive touch) put it on a neighbouring letter's side of their border, not on the
    /// side of the key under it, `stock` (`personalBorder`). Anchored: only a touch within
    /// `hitReach` of the neighbour's hit frame can move, so the middle of every key always
    /// types that key, whatever was learned; a border moves only where a centre came toward
    /// it (where the hit frames already favour the neighbour's centre, a staggered row's
    /// corner, that alone moves nothing), and with no profile in use nothing moves at all.
    /// The letter odds still have the last word (`key(at:)`).
    func personalKey(at point: CGPoint, stock: KeyboardKey) -> KeyboardKey? {
        guard adaptiveHitTest, !hitOffsets.isEmpty, layerState.layer == .letters, Self.letter(of: stock) != nil,
              let pitch = autocorrect.decoderKeys?.pitch, pitch.width > 0, pitch.height > 0 else { return nil }
        var best: KeyboardKey?
        var bestGain = Self.hitMargin
        for other in layout.keys where other.kind != stock.kind {
            let dx = max(other.hitFrame.minX - point.x, 0, point.x - other.hitFrame.maxX)
            let dy = max(other.hitFrame.minY - point.y, 0, point.y - other.hitFrame.maxY)
            guard dx <= Self.hitReach * pitch.width, dy <= Self.hitReach * pitch.height,
                  let border = personalBorder(of: other, with: stock) else { continue }
            let t = (point.x - stock.frame.midX) * border.along.dx + (point.y - stock.frame.midY) * border.along.dy
            let gain = border.gain(at: t) - max(0, border.drawnGain(at: t))
            if gain > bestGain {
                best = other
                bestGain = gain
            }
        }
        return best
    }

    /// How far a touch at `point`, down on `stock` and read as `read`, is from `other`'s side
    /// of the keys, in points: from its hit frame, less what your own centres moved its
    /// border toward the touch (`borderShift`). For `stock` itself, read as its neighbour, it
    /// is how far past that moved border the touch came down. With no profile in use it is
    /// the distance to the hit frame, as it always was.
    func letterDistance(from point: CGPoint, to other: KeyboardKey, under stock: KeyboardKey, read: KeyboardKey) -> CGFloat {
        if other.kind == stock.kind {
            return max(0, borderShift(of: read, into: stock) - Self.distance(from: point, to: read.hitFrame))
        }
        return max(0, Self.distance(from: point, to: other.hitFrame) - borderShift(of: other, into: stock))
    }

    /// Hands the layout and shift to typing logs, which writes a line when either changed.
    func logState(_ cause: String) {
        typingLog?.keyboardState(layout: layout, shift: shift, cause: cause)
    }

    /// Whether a finger going down at `point`, in the strip's bottom rim just above row 1
    /// (`stripTouchRim` under suggestions, 6 pt under the Hex cell), belongs to the keys while
    /// you type (a key is down, or one went down or came up within `stripTouchGuard`). Keeps
    /// the line the suggestions are written on free.
    func takesStripTouch(at point: CGPoint) -> Bool {
        let strip = layout.stripFrame
        let bar = layout.stripBarFrame
        let inSuggestions = point.x >= strip.minX && point.x < strip.maxX
        let rimTop = inSuggestions ? strip.maxY - min(Self.stripTouchRim, strip.height * 0.4) : bar.maxY - 6
        guard point.y < layout.touchAreaFrame.minY, point.y >= rimTop,
              point.x >= bar.minX, point.x < bar.maxX else { return false }
        if !touches.isEmpty { return true }
        guard let last = lastKeyTouchAt else { return false }
        let elapsed = clock() - last
        return elapsed >= 0 && elapsed < Self.stripTouchGuard
    }

    /// `point`, or for one above the keys (a strip touch `takesStripTouch(at:)` gave them)
    /// the same spot on row 1's top edge.
    func pointOnKeys(_ point: CGPoint) -> CGPoint {
        let top = layout.touchAreaFrame.minY
        return point.y < top ? CGPoint(x: point.x, y: top) : point
    }

    /// The kind of key a finger going down at `point` lands on, or nil off the keys: what
    /// `touchBegan(id:at:)` will press, up to the next-letter odds choosing a neighbouring
    /// letter. Cheap and free of side effects, so the key haptic can fire before any typing.
    func keyKind(at point: CGPoint) -> KeyKind? {
        let point = pointOnKeys(point)
        return layout.hitTest(point).map { deleteAboveReturn($0, at: point) ?? $0 }?.kind
    }

    /// The kinds of every key a finger holds down now, its slide's key too.
    var pressedKinds: Set<KeyKind> {
        Set(touches.values.flatMap { touch in [touch.key.kind] + (touch.slideKey.map { [$0.kind] } ?? []) })
    }

    /// A key's label as the keys read it: upper case on the letters page with shift on, and the
    /// Dvorak punctuation keys' `<`, `>` and `:` with a shift you pressed (the docked iPad draws
    /// Apple's own pairs).
    func displayLabel(for key: KeyboardKey) -> String {
        guard let character = key.character else { return key.label }
        if typesFrenchApostrophe(character) { return SmartPunctuation.apostrophe }
        guard isUppercase, layerState.layer == .letters else { return character }
        if let shifted = key.shifted, layout.metrics.pad?.isDocked != true, shift.isUserShift { return shifted }
        return layout.language == .korean ? HangulComposer.shifted(character) : character.uppercased()
    }

    /// Whether the letter keys read as capitals.
    var keycapsUppercase: Bool { isUppercase }

    /// A key's label as its keycap shows it (`keycapsUppercase`); pop-ups use `displayLabel`.
    func keycapLabel(for key: KeyboardKey) -> String {
        guard let character = key.character else { return key.label }
        if typesFrenchApostrophe(character) { return SmartPunctuation.apostrophe }
        guard keycapsUppercase else { return character }
        if let shifted = key.shifted, layout.metrics.pad?.isDocked != true, shift.isUserShift { return shifted }
        return layout.language == .korean ? HangulComposer.shifted(character) : character.uppercased()
    }

    /// The key a touch going down at `point` presses: the one under it, or a neighbouring
    /// letter within `letterReach` points that is enough likelier to come next in the word.
    /// With a profile of your own centres in use those points count from where it put each
    /// border (`letterDistance`): a letter you often land beside reaches as far past the
    /// border you tap by as any letter does past its drawn one.
    /// The number row's digits are never letters: a digit's tap stays a digit, and no digit
    /// claims a row-1 letter's.
    func key(at point: CGPoint) -> KeyboardKey? {
        let point = pointOnKeys(point)
        guard let stock = layout.hitTest(point) else { return nil }
        if let delete = deleteAboveReturn(stock, at: point) { return delete }
        let key = personalKey(at: point, stock: stock) ?? stock
        guard key.character != nil, !key.isNumberRow, let model = letterOdds, layerState.layer == .letters,
              field.takesWords, autocorrect.isEnabled, target.autocorrectionType != .no,
              shift.state != .locked, model.language == language.rawValue else { return key }
        let reach = letterReach
        let near = layout.keys.filter {
            $0.character != nil && !$0.isNumberRow && $0.kind != key.kind
                && letterDistance(from: point, to: $0, under: stock, read: key) < reach
        }
        guard !near.isEmpty else { return key }
        // Inside a word, count both languages equally where both know the prefix.
        // Otherwise use just the language that knows it.
        let partnerOdds = self.partnerOdds
        let theirs = partnerOdds.flatMap { partner in partnerContinuationMass(partner).map { nextLetterShares($0, of: partner) } }
        let mine = continuationMass(model, computeIfMissing: true).map { nextLetterShares($0, of: model) }
        guard mine != nil || theirs != nil else { return key }
        // Only at a word boundary, let the preceding words break a tie between
        // the languages. Even in a long run keep some odds for a language switch.
        let partnerShare: Double
        if mine == nil {
            partnerShare = 1
        } else if theirs == nil {
            partnerShare = 0
        } else if let partnerOdds, let before = typingContext, before.last == " ",
                  !AutocorrectEngine.startsSentence(before: before, token: ""),
                  let lean = SwipeLanguageMix.leans(before: before, own: model, others: [partnerOdds])?.first {
            partnerShare = 1 / (1 + exp(-min(3, max(-3, lean))))
        } else {
            partnerShare = 0.5
        }
        func odds(_ k: KeyboardKey) -> Double? {
            guard let c = k.character, c.count == 1, model.codes[Character(c)] != nil else { return nil }
            let own = mine?[Character(c)] ?? 0, other = theirs?[Character(c)] ?? 0
            let share = own * (1 - partnerShare) + other * partnerShare
            return log(share + 1e-4)
        }
        guard let own = odds(key) else { return key }
        var best = key
        var bestScore = own
        for other in near {
            guard let theirs = odds(other) else { continue }
            let score = theirs - letterOddsPerPoint * Double(letterDistance(from: point, to: other, under: stock, read: key))
            if score > bestScore {
                best = other
                bestScore = score
            }
        }
        return best
    }

    /// The word list's next-letter frequencies after the word being typed, or nil when they
    /// can't help: inside something that isn't a word, or a word the list doesn't have.
    func continuationMass(_ model: TypingDecoderModel, computeIfMissing: Bool = false) -> [Double]? {
        guard model === letterOdds else { return nil }
        let before = typingContext ?? ""
        let token = AutocorrectEngine.currentToken(in: before)
        if token == nil, let last = before.last, last.isLetter || last.isNumber || last == "'" { return nil }
        guard let prefix = model.encode((token ?? "").lowercased()) else { return nil }
        if prefix.isEmpty {
            if let cached = wordStartMass { return cached }
            guard computeIfMissing else { return nil }
            let mass = model.continuations(after: [])
            wordStartMass = .some(mass)
            return mass
        }
        if let cache = continuationCache, cache.prefix == prefix { return cache.mass }
        guard computeIfMissing else { return nil }
        let mass = model.continuations(after: prefix)
        continuationCache = (prefix, mass)
        return mass
    }

    /// How much of `mass`, `model`'s next-letter frequencies, each letter key takes: an
    /// accented letter without a key of its own is typed from its base letter's (é from e).
    private func nextLetterShares(_ mass: [Double], of model: TypingDecoderModel) -> [Character: Double] {
        var keyed: [UInt8: Character] = [:]
        for key in layout.keys {
            if let c = key.character, c.count == 1, let code = model.codes[Character(c)] { keyed[code] = Character(c) }
        }
        let total = mass.reduce(0, +)
        guard total > 0 else { return [:] }
        var shares: [Character: Double] = [:]
        for (code, m) in mass.enumerated() where m > 0 {
            guard let letter = keyed[UInt8(code)] ?? keyed[model.baseCodes[code]] else { continue }
            shares[letter, default: 0] += m / total
        }
        return shares
    }

    /// The bilingual partner's typing model, whose words the next-letter odds count too.
    var partnerOdds: TypingDecoderModel? { autocorrect.workingPartner?.decoder?.model }

    /// `continuationMass` in the partner's word list. A swiped or typed word's letters are
    /// looked up as they are; the word's start comes ready from `primeWordStarts`.
    private func partnerContinuationMass(_ partner: TypingDecoderModel) -> [Double]? {
        let before = typingContext ?? ""
        let token = AutocorrectEngine.currentToken(in: before)
        if token == nil, let last = before.last, last.isLetter || last.isNumber || last == "'" { return nil }
        guard let prefix = partner.encode((token ?? "").lowercased()) else { return nil }
        if let kept = partnerContinuations.mass(after: prefix, of: partner) { return kept }
        let mass = partner.continuations(after: prefix)
        partnerContinuations.keep(mass, after: prefix, of: partner)
        return mass
    }

    /// Hands autocorrect the word's taps (`currentTokenTaps`), and whether the keys typed any
    /// letter of it: an accent from its key's menu has no tap but counts.
    func syncWordTaps(_ taps: [CGPoint]?) {
        autocorrect.decoderTaps = taps
        autocorrect.untouchedWord = tokenTaps.isEmpty ? AutocorrectEngine.currentToken(in: typingContext) : nil
    }

    /// The taps of the word being typed when every letter came from a key, else nil. Letters
    /// typed onto a word already there (a swiped word you took the end off and finished by
    /// hand) leave its first letters without a tap: each counts as one in the middle of its
    /// key, or the word was read without any and the dictionary alone corrected it
    /// (Record typing logs: "tenes" became "teens").
    var currentTokenTaps: [CGPoint]? {
        let taps = tokenTaps.compactMap { $0 }
        guard taps.count == tokenTaps.count, !taps.isEmpty else { return nil }
        guard let token = AutocorrectEngine.currentToken(in: typingContext), token.count > taps.count, !token.contains("'"),
              let keys = autocorrect.decoderBaselineKeys ?? autocorrect.decoderKeys else { return taps }
        let first = token.lowercased().dropLast(taps.count).compactMap { letter in
            keys.centres[letter] ?? keys.centres[Character(String(letter).folding(options: .diacriticInsensitive, locale: nil))]
        }
        return first.count + taps.count == token.count ? first + taps : taps
    }

    /// Whether a shift press goes down while another finger holds an uncommitted space or
    /// delete: Caps Lock stays on through that quick rollover, as Apple's does.
    func capsLockHoldsThroughRollover(for key: KeyboardKey) -> Bool {
        key.kind == .shift && shift.state == .locked && touches.values.contains {
            !$0.committed && ($0.key.kind == .space || $0.key.kind == .delete)
        }
    }

    /// A thumb that landed low on row 2 and slides predominantly down onto the space bar: the
    /// touch retargeted to space, or nil for any other move. Reading `.space` here covers the
    /// band over the bar too, so a slide that stays just above the keycap still types a space.
    func rowTwoSlideToSpace(_ touch: ActiveTouch, at point: CGPoint) -> ActiveTouch? {
        guard touch.key.character != nil, !touch.committed, touch.key.row == 2,
              touch.downPoint.y >= touch.key.frame.midY,
              let space = layout.hitTest(point), space.kind == .space else { return nil }
        let dx = point.x - touch.downPoint.x
        let dy = point.y - touch.downPoint.y
        let minDY: CGFloat = isMidTappedWord ? 14 : 8
        guard dy >= minDY, dy > abs(dx) else { return nil }
        var retargeted = touch
        retargeted.claimed = false
        retargeted.key = space
        retargeted.startPoint = point
        return retargeted
    }

    /// How near the delete key (in key pitches) a letter touch came down for a slide onto
    /// delete's keycap to be a press on delete (`slideOntoDelete`).
    static let deleteSlideReach: CGFloat = 0.85

    /// A thumb aimed at delete that came down on the letter beside or above it and slides onto
    /// delete's keycap: the touch retargeted to delete, or nil for any other move. Like
    /// `rowTwoSlideToSpace` for the space bar. Only a touch that came down within
    /// `deleteSlideReach` of the delete key, and only once the finger is on the keycap itself
    /// (past the gap, which a word's path from m up to l or p never reaches), so a letter touch
    /// that drifts a few points over the border keeps its letter as before. Without this the
    /// touch stayed the letter's, and with Swipe typing on a slide of more than a key's pitch
    /// became a swipe that typed nothing where a delete was meant.
    func slideOntoDelete(_ touch: ActiveTouch, at point: CGPoint) -> ActiveTouch? {
        guard layerState.layer == .letters, touch.key.character?.first?.isLetter == true, !touch.committed,
              touch.flick == nil, activeAccentMenu == nil,
              let delete = layout.hitTest(point), delete.kind == .delete, delete.frame.contains(point),
              Self.distance(from: touch.downPoint, to: delete.hitFrame) <= Self.deleteSlideReach * layout.swipePitch
        else { return nil }
        var retargeted = touch
        retargeted.claimed = false
        retargeted.key = delete
        retargeted.startPoint = point
        return retargeted
    }

    /// How far above delete a tap still means it on a Duo's cover screen, in points.
    static let deleteReachUp: CGFloat = 10

    /// A tap on the bottom edge of the letter above delete, on a Duo's cover screen, is a
    /// press on delete: in six days of Record typing logs 12 of the 14 taps there were, their
    /// "l" erased at once or left in the text, and no "l" that was meant came down so low.
    /// Only when the finger lifts as a tap, so a swipe may still start there ("la", "los"),
    /// and only with something to delete. The inner screen's taps land where they should.
    /// True when delete acted.
    func commitDeleteAboveItsKey(_ touch: ActiveTouch) -> Bool {
        guard posture == .cover, layerState.layer == .letters, touch.key.character?.first?.isLetter == true,
              touch.flick == nil, typingContext?.isEmpty == false, let delete = layout.key(.delete)?.hitFrame,
              (delete.minX...delete.maxX).contains(touch.startPoint.x),
              (0..<Self.deleteReachUp).contains(delete.minY - touch.startPoint.y) else { return false }
        if let counted = touch.countedTap { learning?.forgetTap(on: counted, at: touch.startPoint, in: learningPlace) }
        typingLog?.ui("delete_above", [])
        noteTypedDuringHeldLayerSwitch()
        deleteBackward()
        return true
    }

    /// How soon after a finger on return another in the gap above it is a second return.
    static let returnRepeat: TimeInterval = 0.5

    /// Delete, for a tap in the gap between it and the return key below it on an iPhone. The
    /// gap is split between the two rows, but a thumb there is aimed at delete: in six days of
    /// Record typing logs from two iPhones 12 of the 14 taps in return's half of it, under
    /// delete, typed a new line that was erased at once. The other two were the second of a
    /// quick double return, so for `returnRepeat` after return the gap is still return's.
    func deleteAboveReturn(_ key: KeyboardKey, at point: CGPoint) -> KeyboardKey? {
        guard key.kind == .returnKey, layout.metrics.pad == nil, point.y < key.frame.minY,
              let delete = layout.key(.delete), (delete.hitFrame.minX...delete.hitFrame.maxX).contains(point.x),
              abs(delete.hitFrame.maxY - key.hitFrame.minY) < 1 else { return nil }
        if let lastReturnDownAt, (0..<Self.returnRepeat).contains(clock() - lastReturnDownAt) { return nil }
        return delete
    }

    /// A letter touch became a press on delete (`slideOntoDelete`): delete acts once now, as
    /// when a finger goes down on it; the key plane starts its repeat.
    func retargetToDelete(id: Int, _ touch: ActiveTouch) {
        touches[id] = touch
        noteTypedDuringHeldLayerSwitch()
        deleteBackward()
        onChange?()
    }

    /// A swipe that was a press on delete after all (`SwipeTyping.deleteRescue`): delete acts
    /// once, as its tap would.
    func commitRescuedDelete() {
        noteTypedDuringHeldLayerSwitch()
        deleteBackward()
        onChange?()
    }

    /// The character key under `point` that a 123 or shift press types on letting go, or nil
    /// over any other key or off the keys.
    func slideTarget(for touch: ActiveTouch, at point: CGPoint) -> KeyboardKey? {
        guard Self.slidesToType(touch), let under = layout.hitTest(point),
              under.character != nil, under.kind != touch.key.kind else { return nil }
        return under
    }

    /// Whether the user is actively mid-word via taps (not after a just-swiped word or held space).
    var isMidTappedWord: Bool {
        guard swipedWord == nil, !spacePending else { return false }
        if !tokenTaps.isEmpty { return true }
        guard let last = typingContext?.last else { return false }
        return last.isLetter || last == "'"
    }

    /// Replays a swipe touch that was rescued back to a tap without double-logging its tap offset.
    func commitRescuedSwipeTap(id: Int, at point: CGPoint) {
        touchBegan(id: id, at: point, recordsTap: false)
        touchEnded(id: id, at: point)
    }

    /// Marks any held `123`/`#+=` touch as a two-thumb chord so lifting it returns to `returnLayer`.
    func noteTypedDuringHeldLayerSwitch() {
        for (otherID, var held) in touches where held.returnLayer != nil && !held.typedWhileHeld {
            held.typedWhileHeld = true
            touches[otherID] = held
        }
    }

    /// A 123 or shift touch lifted: slid onto a character, it types that character and goes
    /// back; used in a two-thumb chord or slid back to the page key, it goes back; off the keys
    /// it types nothing.
    func layerSwitchEnded(_ touch: ActiveTouch, at point: CGPoint) {
        guard let returnLayer = touch.returnLayer else { return }
        if !touch.typedWhileHeld, let under = slideTarget(for: touch, at: point), let character = under.character {
            if dropsSuggestionSpace(before: character) || !correctWord(endingWith: character) {
                insert(character, source: "slide")
            }
            layerState.switchTo(returnLayer)
            rebuildLayout(cause: "layer_slide")
            refreshAutoCapitalization()
        } else if touch.typedWhileHeld || (touch.hasSlid && layout.hitTest(point)?.kind == .layerSwitch(returnLayer)) {
            if touch.typedWhileHeld {
                commitHeldRolloverTouches()
            }
            layerState.switchTo(returnLayer)
            if returnLayer == .letters, shift.state != .locked { shift.reset() }
            rebuildLayout(cause: touch.typedWhileHeld ? "layer_chord" : "layer_slide_back")
            if returnLayer == .letters { refreshAutoCapitalization() }
        }
    }
}

/// The bilingual partner's next-letter frequencies, as the engine keeps the keys' own
/// language's (`continuationCache`, `wordStartMass`): the last word's start, and the first
/// letters', the costliest to add up.
struct PartnerContinuations {
    private var model: TypingDecoderModel?
    private var start: [Double]?
    private var last: (prefix: [UInt8], mass: [Double]?)?

    func mass(after prefix: [UInt8], of partner: TypingDecoderModel) -> [Double]?? {
        guard model === partner else { return nil }
        if prefix.isEmpty { return start.map { .some($0) } }
        return last?.prefix == prefix ? .some(last?.mass) : nil
    }

    mutating func keep(_ mass: [Double]?, after prefix: [UInt8], of partner: TypingDecoderModel) {
        if model !== partner { self = PartnerContinuations(model: partner) }
        if prefix.isEmpty { start = mass } else { last = (prefix, mass) }
    }

    init(model: TypingDecoderModel? = nil) { self.model = model }
}
