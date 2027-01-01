import UIKit

/// Press and hold delete, then slide left: each key width the finger travels left of where it
/// went down deletes one more word, sliding back right types those words back, and lifting the
/// finger keeps what is deleted. Words are what Option-Delete removes on a Mac: the spaces and
/// punctuation before the cursor go with the word in front of them. Only the text proxy is
/// used: each word deleted is remembered so it can be typed back.
///
/// With Settings › Labs › Delete slider (`DeleteSliderView`) it takes over from hold-to-repeat a
/// third of a key width in, and first types back what the press itself deleted, so sliding all
/// the way back leaves the text as it was.
@MainActor
final class DeleteWordSwipe {
    let touchID: Int
    private let engine: FullKeyboardEngine
    private let startX: CGFloat
    private let step: CGFloat
    /// What each step deleted, oldest first; a slide back types the last one back.
    private var deleted: [String] = []
    /// Once the finger is a key width left: hold-to-repeat stops and the slide owns delete.
    private(set) var isActive = false
    /// Delete slider: the text before the cursor as the finger went down; nil without it.
    private let textBeforePress: String?
    private let showsSlider: Bool
    /// How far left of where it went down the finger is.
    private(set) var travel: CGFloat = 0

    init(engine: FullKeyboardEngine, touchID: Int, startX: CGFloat, showsSlider: Bool = false, textBeforePress: String? = nil) {
        self.engine = engine
        self.touchID = touchID
        self.startX = startX
        self.showsSlider = showsSlider
        self.textBeforePress = textBeforePress
        step = max(1, engine.layout.letterWidth)
    }

    var deletedWordCount: Int { deleted.count }
    /// The words the slide has deleted so far, oldest first: the last word in the field leads.
    var deletedWords: [String] { deleted }

    /// The finger moved: delete or restore words until their count matches how far left it
    /// is. True once the slide is active.
    @discardableResult
    func move(to x: CGFloat) -> Bool {
        let before = engine.textBefore
        travel = max(0, startX - x)
        let wanted = Int((travel / step).rounded(.down))
        var changed = false
        if !isActive {
            guard wanted > 0 || showsSlider && travel >= step / 3 else { return false }
            isActive = true
            engine.typingLog?.ui("delete_swipe_start", [TypingLogField("id", .int(touchID))])
            changed = restorePress()
        }
        while deleted.count < wanted, deleteWord() {
            changed = true
        }
        while deleted.count > wanted, let text = deleted.popLast() {
            restore(text)
            engine.onSelectionStep?()
            changed = true
        }
        if changed {
            engine.textDidChange()
            engine.autocorrect.noteDeleteAcrossCorrection(beforeDelete: before, afterDelete: engine.textBefore)
            engine.onEdit?()
        }
        return true
    }

    /// The finger lifted (or the touch was cancelled): what is deleted stays deleted.
    func finish() {
        guard isActive else { return }
        engine.typingLog?.ui("delete_swipe_end", [
            TypingLogField("id", .int(touchID)),
            TypingLogField("words", .int(deleted.count)),
        ])
        engine.typingLog?.context("delete_swipe")
        deleted.removeAll()
    }

    private func restore(_ text: String) {
        engine.commitHangulComposition()
        engine.typingLog?.edit("insert", [
            TypingLogField("inserted", .string(text)),
            TypingLogField("src", .string("delete_swipe_restore")),
        ])
        engine.forgetTextAroundKeys()
        engine.target.insertText(text)
    }

    /// Delete slider: types back what going down and holding deleted. Nothing when the press did
    /// something else (put back what an autocorrection replaced), or the host now shares less text.
    private func restorePress() -> Bool {
        guard let textBeforePress else { return false }
        engine.commitHangulComposition()
        let now = engine.target.documentContextBeforeInput ?? ""
        guard textBeforePress.count > now.count, textBeforePress.hasPrefix(now) else { return false }
        restore(String(textBeforePress.dropFirst(now.count)))
        return true
    }

    private func deleteWord() -> Bool {
        // A word delete writes the field directly: it ends any Hangul run first. A finger's
        // jitter before the first word must not, so this is here, not in `move`.
        engine.commitHangulComposition()
        guard let before = engine.target.documentContextBeforeInput,
              let count = Self.wordLength(before: before) else { return false }
        let text = String(before.suffix(count))
        engine.typingLog?.edit("delete_word", [
            TypingLogField("deleted", .string(text)),
            TypingLogField("src", .string("delete_swipe")),
        ])
        engine.swipeLessonWillErase(count, from: before)
        // The slide's next word may be the one the swipe map learned last.
        let taught = engine.swipeRetries.lessons.lastTaught
        engine.forgetTextAroundKeys()
        engine.swipeRetries.lessons.lastTaught = taught
        for _ in 0..<count {
            engine.target.deleteBackward()
        }
        deleted.append(text)
        engine.onSelectionStep?()
        return true
    }

    /// How many characters at the end of `before` make up its last word with the spaces and
    /// punctuation after it, as Option-Delete counts them ("Hello, world. " ends in
    /// "world. "); nil when nothing is before the cursor. Only spaces and punctuation go at once.
    static func wordLength(before: String) -> Int? {
        guard !before.isEmpty else { return nil }
        var count = 0
        var index = before.endIndex
        while index > before.startIndex, !isWordCharacter(before[before.index(before: index)]) {
            index = before.index(before: index)
            count += 1
        }
        while index > before.startIndex, isWordCharacter(before[before.index(before: index)]) {
            index = before.index(before: index)
            count += 1
        }
        return count
    }

    /// Letters, digits, emoji and the apostrophe inside "don't" belong to a word.
    private static func isWordCharacter(_ character: Character) -> Bool {
        if character.isLetter || character.isNumber || character == "_" { return true }
        if character == "'" || character == "’" { return true }
        return character.unicodeScalars.first?.properties.isEmojiPresentation == true
    }
}

@MainActor
extension FullKeyboardEngine {
    /// The delete key held down, per `repeatDelay`: one character a tick, two once it
    /// accelerates, whole words after `wordDeleteAfter`.
    func repeatDelete(heldFor: TimeInterval) {
        if heldFor >= Self.wordDeleteAfter {
            deleteWordBackward()
        } else if heldFor >= Self.fastRepeatAfter {
            deleteBackward(takesSwipeBack: false, source: "repeat_fast")
            deleteBackward(takesSwipeBack: false, source: "repeat_fast")
        } else {
            deleteBackward(takesSwipeBack: false, source: "repeat")
        }
    }

    /// Deletes the last word in one edit the keys know as their own, so one right after another
    /// counts from what the last left, even where the host still shows the text before it.
    /// `length` is how many characters go; nil (a held delete) is back to the last space.
    func deleteWordBackward(length: Int? = nil, source: String = "repeat_word") {
        commitHangulComposition()
        retroactiveRepair.clearTransient()
        swipedWord = nil
        adaptiveTouch?.forget()
        guard let before = typingContext, !before.isEmpty else {
            deleteBackward(takesSwipeBack: false, source: source)
            return
        }
        learning?.willErase(word: AutocorrectEngine.currentToken(in: before))
        var count = 0
        var index = before.endIndex
        while index > before.startIndex, before[before.index(before: index)].isWhitespace {
            index = before.index(before: index)
            count += 1
        }
        while index > before.startIndex, !before[before.index(before: index)].isWhitespace {
            index = before.index(before: index)
            count += 1
        }
        tokenTaps.removeAll()
        let deleteCount = max(1, length ?? count)
        typingLog?.edit("delete_word", [
            TypingLogField("deleted", .string(String(before.suffix(deleteCount)))),
            TypingLogField("src", .string(source)),
        ])
        swipeLessonWillErase(deleteCount, from: before)
        rememberShadowDelete(before: before, count: deleteCount)
        withOwnEdit {
            for _ in 0..<deleteCount {
                target.deleteBackward()
            }
        }
        autocorrect.noteDeleteAcrossCorrection(beforeDelete: before, afterDelete: typingContext)
        lastSpaceAt = nil
        didEdit()
        typingLog?.context("delete_word")
    }

    /// Settings › Labs › Swipe space to delete a word: true when a space bar touch at `point` has
    /// just gone far enough left to delete the last word, which it does there and then, not on the
    /// lift. Far enough is a language swipe's `languageSwipeDistance`, more along than up or down,
    /// so a tap that drifts is still a space. Once a touch: it is `committed`, so the rest of the
    /// slide and the lift do nothing, nor does a hold or a key going down after it. A press the
    /// trackpad, a dictation (`holdSpace`) or a rollover has taken already never deletes.
    func swipesWordAway(_ touch: inout ActiveTouch, to point: CGPoint) -> Bool {
        guard spaceSwipeDeletesWord, !touch.committed, !touch.isTrackpad, !touch.heldToDictate,
              Self.languageSwipeStep(from: touch.startPoint, to: point) == 1 else { return false }
        touch.committed = true
        touch.isLanguageSwipe = false
        deleteSwipedAwayWord()
        return true
    }

    /// One swipe's delete: a word as delete's own slide counts them (`DeleteWordSwipe.wordLength`),
    /// with that slide's tick. A selection goes alone, as with delete. Where the host shows nothing
    /// before the cursor but has text (some at a line's start), it is one press of delete; an empty
    /// field is left alone.
    private func deleteSwipedAwayWord() {
        let source = "space_swipe"
        if deleteHostSelection(source: source) {
            // The selection alone: `deleteHostSelection`.
        } else if let length = DeleteWordSwipe.wordLength(before: typingContext ?? "") {
            deleteWordBackward(length: length, source: source)
        } else {
            if target.hasText { deleteBackward(takesSwipeBack: false, source: source) }
            return
        }
        onSelectionStep?()
    }
}
