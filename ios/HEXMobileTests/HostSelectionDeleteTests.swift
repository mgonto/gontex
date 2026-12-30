import UIKit
import XCTest
@testable import HEX

/// Delete and space over a word selected in the host (`FullKeyboardEngine+HostSelection`).
@MainActor
final class HostSelectionDeleteTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!
    private var now: TimeInterval = 100

    override func setUp() async throws {
        suiteName = "HostSelectionDeleteTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suiteName)
    }

    /// A field reading `before`, then `selected` (selected), then `after`.
    private func keyboard(_ before: String, selected: String, _ after: String) -> (SmartDeleteField, FullKeyboardEngine) {
        let field = SmartDeleteField(text: before + after)
        field.autocapitalizationType = UITextAutocapitalizationType.none
        field.adjustTextPosition(byCharacterOffset: -after.count)
        let keys = FullKeyboardEngine(
            suggestionExecution: .immediate,
            target: field,
            autocorrect: AutocorrectEngine(learnedWords: LearnedWordsStore(defaults: defaults))
        )
        keys.width = 393
        keys.clock = { [unowned self] in self.now }
        keys.configureForField()
        field.selectedText = selected
        keys.textDidChange()
        return (field, keys)
    }

    private func tap(_ kind: KeyKind, on keys: FullKeyboardEngine) {
        let key = keys.layout.key(kind)!
        let at = CGPoint(x: key.frame.midX, y: key.frame.midY)
        keys.touchBegan(id: 1, at: at)
        keys.touchEnded(id: 1, at: at)
        now += 0.2
    }

    /// Record typing logs, 2026-12-30: a dictated word selected and deleted, the two words
    /// before it deleted key by key, and "por" typed. The host took the space before the
    /// selection too and went on reporting it, so the keys read one character more than the
    /// field held: the strip offered “dpor”, and the correction took the space before it.
    func testDeleteOverASelectedWordGoesOnCountingInTheTextTheFieldHolds() {
        let (field, keys) = keyboard("yo fui al banco de la ", selected: "esquina", ", así que")
        tap(.delete, on: keys)
        XCTAssertNil(field.selectedText)
        XCTAssertEqual(field.text, "yo fui al banco de la, así que")
        XCTAssertEqual(keys.typingContext, "yo fui al banco de la")
        for _ in 0..<5 { tap(.delete, on: keys) }
        XCTAssertEqual(field.text, "yo fui al banco , así que")
        now += 1
        for letter in "por" { tap(.character(String(letter)), on: keys) }
        XCTAssertEqual(field.text, "yo fui al banco por, así que")
        XCTAssertEqual(keys.typingContext, "yo fui al banco por")
        XCTAssertEqual(keys.suggestions.first?.replacement, "por", "the strip's own word is the one typed")
    }

    /// A correction after it takes back the word typed and no more: the space before it stays.
    func testACorrectionAfterADeletedSelectionKeepsTheSpaceBeforeIt() {
        let (field, keys) = keyboard("we went to the big ", selected: "store", ", then left")
        tap(.delete, on: keys)
        for _ in 0..<3 { tap(.delete, on: keys) }
        XCTAssertEqual(field.text, "we went to the , then left")
        now += 1
        for letter in "teh" { tap(.character(String(letter)), on: keys) }
        tap(.space, on: keys)
        XCTAssertEqual(field.text, "we went to the the , then left")
    }

    /// The same a while after the delete, once nothing but the host's report says what the
    /// field holds (2026-12-28: "a" typed after "el café" went read “ea”).
    func testAKeyLongAfterADeletedSelectionReadsTheFieldAsItIs() {
        let (field, keys) = keyboard("ya compramos comida en el ", selected: "café", ", vamos")
        tap(.delete, on: keys)
        tap(.delete, on: keys)
        tap(.delete, on: keys)
        XCTAssertEqual(field.text, "ya compramos comida en , vamos")
        now += 2
        tap(.character("a"), on: keys)
        XCTAssertEqual(field.text, "ya compramos comida en a, vamos")
        XCTAssertEqual(keys.suggestions.first?.replacement, "a")
    }

    /// The space goes with a whole word only: one with a space before it, and the end of the
    /// text, a space or a mark after it.
    func testASelectionTakesTheSpaceBeforeItOnlyAsAWholeWord() {
        let takes = FullKeyboardEngine.smartDeleteTakesSpace
        XCTAssertTrue(takes("en el ", "café", ", vamos"))
        XCTAssertTrue(takes("a 8 ", "horas", " de la"))
        XCTAssertTrue(takes("uno dos ", "tres", ""))
        XCTAssertTrue(takes("uno dos ", "tres", nil))
        XCTAssertTrue(takes("uno ", "dos", "\ntres"))
        XCTAssertFalse(takes("uno ", "do", "s tres"), "cut out of a word")
        XCTAssertFalse(takes("uno", "dos", " tres"), "no space before it")
        XCTAssertFalse(takes("uno\n", "dos", " tres"), "a line's first word")
        XCTAssertFalse(takes("uno ", "dos ", "tres"), "the selection has its own space")
        XCTAssertFalse(takes("uno ", " dos", " tres"))
        XCTAssertFalse(takes(nil, "dos", " tres"))
    }

    func testAFieldWithoutSmartDeleteKeepsTheSpace() {
        let (field, keys) = keyboard("uno dos ", selected: "tres", ", cuatro")
        field.smartInsertDeleteType = .no
        tap(.delete, on: keys)
        XCTAssertEqual(field.text, "uno dos , cuatro")
        XCTAssertEqual(keys.typingContext, "uno dos ")
    }

    /// A selection that starts with a space or a line break goes by the host's own delete:
    /// typing its first character over it could send a message or start a list.
    func testASelectionThatStartsWithASpaceGoesByTheHostsDelete() {
        let (field, keys) = keyboard("uno", selected: " dos", " tres")
        tap(.delete, on: keys)
        XCTAssertNil(field.selectedText)
        XCTAssertEqual(field.text, "uno tres")
        XCTAssertEqual(field.typedOverSelection, 0)
        tap(.character("s"), on: keys)
        XCTAssertEqual(field.text, "unos tres")
    }

    /// Space over a selection types a space in its place: nothing is held back for the next
    /// key, although a space follows.
    func testSpaceOverASelectionTypesASpace() {
        let (field, keys) = keyboard("uno", selected: "dos", " tres")
        tap(.space, on: keys)
        XCTAssertNil(field.selectedText)
        XCTAssertEqual(field.text, "uno  tres")
    }
}

/// A host as a `UITextView` is on iOS 27.3: `deleteBackward()` over a selection takes the
/// space before it too, and the proxy goes on reporting that space before the cursor, one
/// character more than the field holds, until the cursor moves.
@MainActor
private final class SmartDeleteField: FixtureTextTarget {
    /// What the proxy reports before the cursor while that is not what the field holds.
    private var stale: String?
    private(set) var typedOverSelection = 0

    override var documentContextBeforeInput: String? { stale ?? super.documentContextBeforeInput }

    override func insertText(_ inserted: String) {
        if !(selectedText ?? "").isEmpty { typedOverSelection += 1 }
        stale = stale.map { $0 + inserted }
        super.insertText(inserted)
    }

    override func deleteBackward() {
        if !(selectedText ?? "").isEmpty {
            let before = super.documentContextBeforeInput ?? ""
            let whole = selectedText?.first?.isWhitespace == false
            super.deleteBackward()
            if whole, before.last == " " {
                super.deleteBackward()
                stale = before
            }
            return
        }
        stale = stale.map { String($0.dropLast()) }
        super.deleteBackward()
    }

    override func adjustTextPosition(byCharacterOffset offset: Int) {
        stale = nil
        super.adjustTextPosition(byCharacterOffset: offset)
    }
}
