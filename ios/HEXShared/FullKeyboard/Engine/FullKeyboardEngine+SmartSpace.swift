import Foundation

/// The space after a word mid-sentence, where the text after the cursor already starts with a
/// space (TestFlight: "Tapping on a word to select it, and then quickly typing in a correction
/// doesn't account for the trailing space and you end up with 2 spaces inserted"). A picked
/// suggestion types no second space there: its space is held, and goes in only if the next key
/// starts another word, as a swiped word's does (`spaceAfterSwipedWord`). "brown" in "brown
/// fox" selected, "blac" typed and "black" picked, reads "black fox"; "cat" next reads "black
/// cat fox". A mark goes against the word ("black, fox"), delete takes the held space back (so
/// a revert follows as after a typed space, `offeringRevert`), and moving the cursor drops it.
///
/// The space bar always types its space, and types a pick's held one. It held it too, until
/// Record typing logs of 2026-12-28 to 12-30: 17 presses in three days showed nothing, each
/// while words were being typed in before others ("y| de punta": "para", "entrevistas", "y",
/// "live"), and every one was followed by the next word. A key that shows nothing reads as a
/// dead key; before a closing mark ("fox|.") the same was pressed again and again, and delete
/// then spent a press on it (6 spaces and 3 deletes in one message). So a space pressed
/// before a space leaves two until the next word is typed, as on Apple's keyboard (black box,
/// iOS 27.2, a UITextField: "black  fox"), where a picked suggestion steps over the space
/// after the cursor and a word typed next joins the one after it ("black catfox").
@MainActor
extension FullKeyboardEngine {
    /// Marks a space never goes before: closing punctuation, quotes and apostrophes.
    static let closingMarks: Set<Character> = SmartPunctuation.closingMarks
    /// French puts a space before these (`FrenchSpacing`), so there they take it as usual.
    static let frenchSpacedMarks: Set<Character> = ["?", "!", ";", ":", "»"]

    /// Whether the text after the cursor starts with what a space after the word before it
    /// would double: a space (not a line break) or a closing mark.
    var textAfterSeparates: Bool {
        guard let first = target.documentContextAfterInput.map(SmartPunctuation.plain)?.first else { return false }
        if first.isWhitespace { return !first.isNewline }
        guard Self.closingMarks.contains(first) else { return false }
        let french = [KeyboardLanguage.french, .frenchCanadian, .frenchSwiss].contains(layout.language)
        return !(french && Self.frenchSpacedMarks.contains(first))
    }

    /// Whether the text after the cursor starts with a closing mark.
    var markFollows: Bool {
        target.documentContextAfterInput.map(SmartPunctuation.plain)?.first.map(Self.closingMarks.contains) ?? false
    }

    /// Whether a held space waits for the next key: nothing has changed since it was held.
    var spacePending: Bool {
        guard let held = suggestionSpaceBefore, held.last?.isWhitespace == false else { return false }
        return held == typingContext && textAfterSeparates
    }

    /// The text before the cursor as the strip reads it: with a held space, as after a typed
    /// one, so the strip offers the next word rather than the word just finished.
    var stripBefore: String? {
        spacePending ? typingContext.map { $0 + " " } : typingContext
    }

    /// Holds the space after the word just picked, until the next key.
    func holdSpaceAfterWord() {
        suggestionSpaceBefore = typingContext
        refreshSuggestions()
    }

    /// Types the held space before a pick from the strip, which then offers the next word:
    /// the pick goes in after it, as after a typed space, never in the finished word's place.
    func typeHeldSpace(before suggestion: KeyboardSuggestion) {
        guard spacePending,
              suggestion.kind != .revert,
              !isRetroactiveReapplySuggestion(suggestion),
              suggestions.contains(suggestion) else { return }
        insertHeldSpace()
    }

    private func insertHeldSpace() {
        suggestionSpaceBefore = nil
        typingLog?.edit("insert", [
            TypingLogField("inserted", .string(" ")),
            TypingLogField("src", .string("held_space")),
        ])
        rememberTypingContext(before: typingContext, inserted: " ")
        withOwnEdit { target.insertText(" ") }
    }

    /// The space bar after a pick types the space the pick held, where it can be seen. True
    /// when it did.
    func typesHeldSpace(at now: TimeInterval) -> Bool {
        guard spacePending else { return false }
        retroactiveRepair.clearTransient()
        insertHeldSpace()
        lastSpaceAt = now
        tokenTaps.removeAll()
        layerState.didInsert(" ", field: field)
        rebuildLayoutIfNeeded()
        didEdit()
        typingLog?.context("space")
        return true
    }

    /// Types a picked suggestion's word and the space after it, held where the text after the
    /// cursor separates it already (`textAfterSeparates`).
    func insertPicked(_ word: String) {
        retroactiveRepair.clearTransient()
        let holds = textAfterSeparates
        wordWentIn(after: typingContext)
        insert(holds ? word : word + " ", source: nil)
        if holds {
            holdSpaceAfterWord()
        } else {
            suggestionSpaceBefore = typingContext
        }
        typingLog?.context("suggestion")
    }

    /// Types the held space before `text`, the next key, when it starts another word (anything
    /// that does not attach to the previous word); else a swiped word's (`spaceAfterSwipedWord`).
    func spaceBeforeNextWord(_ text: String) {
        guard spacePending, let first = text.first, !Self.attachesAfterWord(first, before: typingContext) else {
            return spaceAfterSwipedWord(before: text)
        }
        retroactiveRepair.clearTransient()
        insertHeldSpace()
        if shift.state == .off { refreshAutoCapitalization() }
    }

    /// Delete right after a held space takes it back and deletes nothing, where the space after
    /// the cursor shows it. Before a closing mark nothing does: the press deletes a letter as
    /// anywhere else. True when it took a space back.
    func dropsHeldSpace() -> Bool {
        guard spacePending else { return false }
        if markFollows {
            suggestionSpaceBefore = nil
            return false
        }
        retroactiveRepair.clearTransient()
        suggestionSpaceBefore = nil
        typingLog?.edit("delete", [
            TypingLogField("deletedCount", .int(0)),
            TypingLogField("src", .string("held_space")),
        ])
        refreshSuggestions()
        onChange?()
        return true
    }
}
