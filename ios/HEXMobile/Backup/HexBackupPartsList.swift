import SwiftUI

extension HexBackup.Part {
    var title: String {
        switch self {
        case .keyboardSettings: String(localized: "Keyboard settings")
        case .dictationSettings: String(localized: "Dictation settings")
        case .dictionary: String(localized: "Dictation dictionary")
        case .learnedWords: String(localized: "Words Hex learned")
        case .wordUses: String(localized: "Words you use most")
        case .typingCorrections: String(localized: "Typing corrections")
        case .dictationCorrections: String(localized: "Dictation corrections")
        case .tapMap: String(localized: "Tap map")
        case .swipeMap: String(localized: "Swipe map")
        case .emoji: String(localized: "Emoji you use")
        case .clipboard: String(localized: "Clipboard history")
        case .apiKeys: String(localized: "API keys")
        }
    }

    /// What it is, in a few words.
    var about: String {
        switch self {
        case .keyboardSettings: String(localized: "Languages, layout, and Labs switches")
        case .dictationSettings: String(localized: "Style, language, model, and Labs switches")
        case .dictionary: String(localized: "Custom vocabulary and word replacements")
        case .learnedWords: String(localized: "Words autocorrect leaves alone")
        case .wordUses: String(localized: "What an unclear swipe or typo leans towards")
        case .typingCorrections: String(localized: "Typos you fixed and corrections you undid")
        case .dictationCorrections: String(localized: "Words you fixed after dictating")
        case .tapMap: String(localized: "Where you tap each key")
        case .swipeMap: String(localized: "Where your swipes pass each key")
        case .emoji: String(localized: "Most used, skin tones, and favourites")
        case .clipboard: String(localized: "Its settings, and the text you copied and dictated")
        case .apiKeys: String(localized: "Anyone with the file can use them")
        }
    }

    /// How much of it there is, as `HexBackup.count` counts it.
    func amount(_ count: Int) -> String {
        switch self {
        case .keyboardSettings, .dictationSettings: ""
        case .dictionary: String(localized: "\(count) entries")
        case .learnedWords, .wordUses: String(localized: "\(count) words")
        case .typingCorrections, .dictationCorrections: String(localized: "\(count) corrections")
        case .tapMap: String(localized: "\(count) taps")
        case .swipeMap: String(localized: "\(count) swipes")
        case .emoji: String(localized: "\(count) emoji")
        case .clipboard: String(localized: "\(count) clips and dictations")
        case .apiKeys: String(localized: "\(count) keys")
        }
    }

    /// The screens' groups, in order.
    @MainActor
    static var groups: [(title: LocalizedStringKey, parts: [HexBackup.Part])] {
        [
            ("Settings", [.keyboardSettings, .dictationSettings, .dictionary]),
            ("What Hex learned", [
                .learnedWords, .wordUses, .typingCorrections, .dictationCorrections, .tapMap, .swipeMap, .emoji,
            ]),
            ("Private", [.clipboard, .apiKeys]),
        ]
    }
}

/// A switch for each part `backup` has, by group: what an export writes, or what an import
/// replaces.
struct HexBackupPartsList: View {
    let backup: HexBackup
    /// Importing: what this iPhone has now, so a row can say what it loses.
    var replacing: HexBackup?
    @Binding var chosen: Set<HexBackup.Part>

    var body: some View {
        ForEach(Array(HexBackup.Part.groups.enumerated()), id: \.offset) { _, group in
            // An export shows what isn't there too, off; an import only what the file has.
            let parts = replacing == nil ? group.parts : group.parts.filter(backup.has)
            if !parts.isEmpty {
                SettingsSectionHeader(title: group.title)
                SettingsCard {
                    ForEach(parts) { part in
                        if part != parts.first { SettingsDivider() }
                        SettingsToggleRow(title: part.title, detail: detail(part), isOn: binding(part))
                            .disabled(!backup.has(part))
                            .accessibilityIdentifier("backup-" + part.rawValue)
                    }
                }
            }
        }
    }

    private func binding(_ part: HexBackup.Part) -> Binding<Bool> {
        Binding(
            get: { chosen.contains(part) && backup.has(part) },
            set: { if $0 { chosen.insert(part) } else { chosen.remove(part) } }
        )
    }

    private func detail(_ part: HexBackup.Part) -> String {
        guard backup.has(part) else { return String(localized: "Nothing saved yet") }
        guard let count = backup.count(of: part) else { return part.about }
        let amount = part.amount(count)
        guard let here = replacing?.count(of: part), here > 0 else { return part.about + " · " + amount }
        return String(localized: "\(amount), replacing \(here) on this iPhone")
    }
}
