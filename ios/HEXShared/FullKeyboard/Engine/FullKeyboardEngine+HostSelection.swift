import UIKit

/// The delete key and the space bar over text selected in the host (a double tap on a word).
///
/// A host takes a word selected by a double tap out "smartly": the space beside it goes too
/// ("en el [café], vamos" reads "en el, vamos"). `UITextDocumentProxy` never hears of that
/// space (black box, iOS 27.3: a `UITextView`, double tap, `deleteBackward()`): it goes on
/// reporting "en el " before the cursor, one character more than the field holds, until the
/// cursor moves. Every edit counted in that text is then one off. Record typing logs,
/// 2026-12-28 and 12-30: with "de la" deleted next, "por" read “dpor” in the strip, and its
/// correction took the space before it too, joining it to the word before.
///
/// So Hex takes the selection out in edits the proxy follows: it types the selection's first
/// character over it (typing over a selection replaces it, with nothing smart about that),
/// deletes that character, and then the space the host would have taken.
@MainActor
extension FullKeyboardEngine {
    /// The text selected in the host, if any.
    var hostSelection: String? {
        guard let selected = target.selectedText, !selected.isEmpty else { return nil }
        return selected
    }

    /// Whether taking `selected` out from between `before` and `after` takes the space before
    /// it too, as a host's smart delete does for a whole word: a space before it, and after it
    /// the end of the text, a space or a mark. A selection that starts or ends with a space
    /// keeps the one outside it, and one cut out of a word has none to give.
    static func smartDeleteTakesSpace(before: String?, selected: String, after: String?) -> Bool {
        guard let first = selected.first, let last = selected.last,
              !first.isWhitespace, !last.isWhitespace, before?.last == " " else { return false }
        guard let next = after?.first else { return true }
        return !(next.isLetter || next.isNumber)
    }

    /// Delete with text selected takes the selection out, and nothing before it. True when
    /// there was one.
    @discardableResult
    func deleteHostSelection(source: String) -> Bool {
        guard let selected = hostSelection, let first = selected.first else { return false }
        commitHangulComposition()
        let before = textBefore
        let after = target.documentContextAfterInput.map(SmartPunctuation.plain)
        let takesSpace = target.smartInsertDeleteType != .no
            && Self.smartDeleteTakesSpace(before: before, selected: selected, after: after)
        forgetTextAroundKeys()
        adaptiveTouch?.forget()
        tokenTaps.removeAll()
        lastSpaceAt = nil
        suggestionSpaceBefore = nil
        var fields = [
            selected.count <= 80
                ? TypingLogField("deleted", .string(selected))
                : TypingLogField("deletedCount", .int(selected.count)),
            TypingLogField("src", .string(source)),
            TypingLogField("selection", .bool(true)),
        ]
        if takesSpace { fields.append(TypingLogField("space", .bool(true))) }
        typingLog?.edit("delete", fields)
        if first.isWhitespace {
            // No host takes a space beside a selection that starts with one, and typing a
            // line break or a space over it could send the message or start a list.
            rememberShadowDelete(before: before, count: 0)
            withOwnEdit { target.deleteBackward() }
        } else {
            let filler = String(first)
            rememberShadowDelete(
                before: before, count: takesSpace ? 1 : 0,
                earlier: [(before ?? "") + SmartPunctuation.plain(filler)]
            )
            withOwnEdit {
                target.insertText(filler)
                target.deleteBackward()
                if takesSpace { target.deleteBackward() }
            }
        }
        didEdit()
        typingLog?.context("delete_selection")
        return true
    }

    /// Space with text selected types a space in its place: nothing is held, and the word
    /// before the selection is not the one being finished. True when there was a selection.
    func typeSpaceOverHostSelection() -> Bool {
        guard hostSelection != nil else { return false }
        forgetTextAroundKeys()
        tokenTaps.removeAll()
        suggestionSpaceBefore = nil
        insert(" ", source: "key")
        lastSpaceAt = nil
        typingLog?.context("space")
        return true
    }
}
