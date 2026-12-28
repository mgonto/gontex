import Foundation

/// When Settings › Labs › Export and import last replaced something a keyboard holds a copy of
/// in memory. A keyboard process outlives the import, so each of these stores remembers the
/// stamp it loaded under and loads again once the stamp is another one: otherwise its next save
/// would write its old copy over what was imported. An import writes what it brings first and
/// the stamp last.
nonisolated struct ImportStamp {
    enum Store: String, CaseIterable {
        case learnedWords, tapMap, swipeMap, emoji, clipboard
    }

    static let prefix = "import.stamp."

    private let defaults: UserDefaults?

    init(defaults: UserDefaults? = KeyboardBridge.sharedDefaults) {
        self.defaults = defaults
    }

    /// 0 until something was imported into `store`.
    func value(of store: Store) -> TimeInterval {
        defaults?.double(forKey: Self.prefix + store.rawValue) ?? 0
    }

    /// `store`'s saved copy is another one now. Always a new value, whatever the clock says.
    func bump(_ store: Store, now: Date = Date()) {
        defaults?.set(max(now.timeIntervalSince1970, value(of: store).nextUp), forKey: Self.prefix + store.rawValue)
    }
}
