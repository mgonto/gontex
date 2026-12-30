import Foundation

/// What a file may put on the iPhone: each part is read into the types its store saves, cut to
/// that store's limits, and written out again, so nothing in a damaged or edited file can
/// reach a keyboard as a number it can't add up or a list it can't hold.
nonisolated extension HexBackup.Part {
    typealias Contents = HexBackup.Contents

    private static var dayLimit: Int { 1_000_000 }
    private static var countLimit: Int { 10_000_000 }
    private static var wordLimit: Int { 200 }

    /// `contents` as this Hex can take them; nil when they are damaged or in a shape it
    /// doesn't know.
    func checked(_ contents: Contents) -> Contents? {
        var out = contents
        switch self {
        case .keyboardSettings, .dictationSettings:
            out.settings = contents.settings.filter { Self.isPlain($0.value) }
        case .dictionary:
            let terms = contents.settings["customVocabulary.terms"] as? [String]
            let entries = contents.settings["wordReplacements.entries"] as? [[String: String]]
            out.settings["customVocabulary.terms"] = terms.map(CustomVocabularySettings.sanitize)
            out.settings["wordReplacements.entries"] = entries.map(Self.replacements)
            out.settings["experiments.customVocabulary"] = contents.settings["experiments.customVocabulary"] as? Bool
        case .learnedWords:
            out.settings = [:]
            for (key, value) in contents.settings {
                guard let data = value as? Data, let checked = Self.learnedWords(data, key: key) else { return nil }
                out.settings[key] = checked
            }
        case .wordUses:
            guard let data = contents.files[WordUseStore.fileName] else { break }
            guard let uses = Self.wordUses(data) else { return nil }
            out.files[WordUseStore.fileName] = try? JSONEncoder().encode(uses)
        case .typingCorrections, .dictationCorrections, .tapMap:
            if let data = contents.files[HexBackup.journalFile] {
                guard let journal = try? JSONDecoder().decode(TypingJournalSnapshot.self, from: data) else { return nil }
                out.files[HexBackup.journalFile] = try? JSONEncoder().encode(Self.journal(journal.only(self)))
            }
            if self == .dictationCorrections {
                let disabled = contents.settings["typingJournal.disabledDictationFixes"] as? [String]
                out.settings["typingJournal.disabledDictationFixes"] = disabled
            }
            if self == .tapMap {
                let taps = contents.settings["adaptiveTouch.summary.taps"] as? Int
                out.settings["adaptiveTouch.summary.taps"] = taps.map { min(max(0, $0), Self.countLimit) }
                out.settings["adaptiveTouch.summary.active"] = contents.settings["adaptiveTouch.summary.active"] as? Bool
                for (name, data) in contents.files where name != HexBackup.journalFile {
                    guard let model = AdaptiveTouchModel(data: data) else { return nil }
                    out.files[name] = model.serialized()
                }
            }
        case .swipeMap:
            for (name, data) in contents.files {
                guard let model = Self.swipeMap(data) else { return nil }
                out.files[name] = try? JSONEncoder().encode(model)
            }
        case .emoji:
            let usage = contents.settings["emoji.usage"] as? [String: [Double]]
            out.settings["emoji.usage"] = usage?.filter { $0.value.count == 2 && $0.value.allSatisfy(\.isFinite) }
            let tones = contents.settings["emoji.tones"] as? [String: Int]
            out.settings["emoji.tones"] = tones?.filter { (1...5).contains($0.value) }
            out.settings["emoji.pins"] = contents.settings["emoji.pins"] as? [String]
        case .clipboard:
            guard let data = contents.files[HexBackup.clipsFile] else { break }
            guard Self.clips(data) != nil else { return nil }
        case .apiKeys:
            out.settings = contents.settings.compactMapValues { value in
                (value as? String).flatMap(Self.apiKey)
            }
        }
        return out
    }

    /// Booleans, finite numbers, text and lists of those.
    private static func isPlain(_ value: Any) -> Bool {
        switch value {
        case let list as [Any]: list.allSatisfy(isPlain)
        case let table as [String: Any]: table.values.allSatisfy(isPlain)
        case let text as String: text.utf8.count <= 10_000
        case let number as NSNumber: number.doubleValue.isFinite
        default: false
        }
    }

    private static func replacements(_ entries: [[String: String]]) -> [[String: String]] {
        WordReplacementsSettings.sanitize(entries.compactMap { entry in
            guard let heard = entry["heard"], let write = entry["write"] else { return nil }
            return WordReplacement(heard: heard, write: write)
        }).map { ["heard": $0.heard, "write": $0.write] }
    }

    /// A list of learned words, the words on their way to one, or how much each is used,
    /// told apart by the key they are kept under.
    private static func learnedWords(_ data: Data, key: String) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        let checked: Data?
        if key.hasSuffix(".pending") {
            guard let pending = try? JSONDecoder().decode([String: LearnedWordsStore.Pending].self, from: data) else { return nil }
            checked = try? encoder.encode(pending.filter { isWord($0.key) }.mapValues {
                LearnedWordsStore.Pending(
                    sessions: min(max(0, $0.sessions), 100), keeps: min(max(0, $0.keeps), 100),
                    day: min(max(0, $0.day), dayLimit)
                )
            })
        } else if key.hasSuffix(".uses") {
            guard let uses = try? JSONDecoder().decode([String: LearnedWordsStore.Use].self, from: data) else { return nil }
            checked = try? encoder.encode(uses.filter { isWord($0.key) && $0.value.score.isFinite }.mapValues {
                LearnedWordsStore.Use(score: min(max(0, $0.score), Double(countLimit)), day: min(max(0, $0.day), dayLimit))
            })
        } else {
            guard let words = try? JSONDecoder().decode([String].self, from: data) else { return nil }
            var seen: Set<String> = []
            checked = try? encoder.encode(words.filter { isWord($0) && seen.insert($0).inserted })
        }
        guard let checked, checked.count <= LearnedWordsStore.maxBytes else { return nil }
        return checked
    }

    private static func isWord(_ word: String) -> Bool {
        !word.isEmpty && word.count <= wordLimit
    }

    private static func count(_ value: Double?) -> Double? {
        guard let value, value.isFinite, value > 0 else { return nil }
        return min(value, Double(countLimit))
    }

    static func wordUses(_ data: Data) -> [String: WordUseStore.Use]? {
        guard let uses = try? JSONDecoder().decode([String: WordUseStore.Use].self, from: data) else { return nil }
        let kept = uses.filter { isWord($0.key) && $0.value.score.isFinite }.mapValues {
            WordUseStore.Use(
                score: min(max(0, $0.score), Double(countLimit)), day: min(max(0, $0.day), dayLimit),
                times: min(max(0, $0.times), countLimit), fixed: count($0.fixed), rejected: count($0.rejected)
            )
        }
        return Dictionary(uniqueKeysWithValues: 
            kept.sorted { ($0.value.score, $1.key) > ($1.value.score, $0.key) }.prefix(WordUseStore.maxWords)
                .map { ($0.key, $0.value) }
        )
    }

    private static func journal(_ journal: TypingJournalSnapshot) -> TypingJournalSnapshot {
        func taps(_ letters: [String: TypingJournalKeyStats]) -> [String: TypingJournalKeyStats] {
            letters.filter { letter, stats in
                // An average no farther from its key than a few keys.
                letter.count == 1 && (1...countLimit).contains(stats.count) && stats.dx.isFinite && stats.dy.isFinite
                    && abs(stats.meanOffset.dx) <= 5 && abs(stats.meanOffset.dy) <= 5
            }
        }
        func count(_ value: Int) -> Int { min(max(0, value), countLimit) }
        var out = TypingJournalSnapshot()
        out.keys = taps(journal.keys)
        out.placeKeys = journal.placeKeys.filter { TouchLearningPlace(rawValue: $0.key) != nil }.mapValues(taps)
        out.corrections = journal.corrections
            .filter { isWord($0.typed) && isWord($0.final) && $0.at.isFinite }
            .suffix(TypingJournalSnapshot.correctionLimit)
        out.dictationFixes = journal.dictationFixes.filter { $0.lastAt.isFinite }.map {
            var fix = $0
            fix.count = count(fix.count)
            fix.contradictions = count(fix.contradictions)
            return fix
        }.suffix(TypingJournalSnapshot.dictationFixLimit)
        out.dictationOutcomes = journal.dictationOutcomes.filter { $0.at.isFinite }.map {
            var outcome = $0
            outcome.words = count(outcome.words)
            outcome.changedWords = count(outcome.changedWords)
            return outcome
        }.suffix(TypingJournalSnapshot.dictationOutcomeLimit)
        return out
    }

    static func swipeMap(_ data: Data) -> SwipeMapModel? {
        guard var model = try? JSONDecoder().decode(SwipeMapModel.self, from: data),
              model.version == SwipeMapModel.currentVersion else { return nil }
        model.planes = model.planes.filter { plane in
            plane.lastUsed.isFinite && plane.gains.allSatisfy(\.isFinite)
        }.suffix(SwipeMapModel.planeLimit).map { plane in
            var plane = plane
            plane.swipes = min(max(0, plane.swipes), countLimit)
            plane.gains = plane.gains.suffix(SwipeMapModel.monitorWindow)
            plane.keys = plane.keys.filter { letter, stats in
                letter.count == 1 && stats.n > 0 && stats.n <= SwipeMapModel.keyWeightLimit + 1
                    && [stats.x, stats.y, stats.xx, stats.yy, stats.xy].allSatisfy { $0.isFinite && abs($0) <= 1e6 }
            }
            return plane
        }
        return model
    }

    static func clips(_ data: Data) -> [ClipboardEntry]? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        return try? decoder.decode([ClipboardEntry].self, from: data)
    }

    private static func apiKey(_ raw: String) -> String? {
        let key = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...1_000).contains(key.count),
              key.unicodeScalars.allSatisfy({ $0.isASCII && $0.value > 32 && $0.value < 127 }) else { return nil }
        return key
    }
}

nonisolated extension TypingJournalSnapshot {
    /// Only what `part` carries of the journal.
    func only(_ part: HexBackup.Part) -> TypingJournalSnapshot {
        var out = TypingJournalSnapshot()
        out.take(part, from: self)
        return out
    }

    /// Replaces what `part` carries of the journal with `other`'s, and nothing else.
    mutating func take(_ part: HexBackup.Part, from other: TypingJournalSnapshot) {
        switch part {
        case .tapMap:
            keys = other.keys
            placeKeys = other.placeKeys
        case .typingCorrections:
            corrections = other.corrections
        case .dictationCorrections:
            dictationFixes = other.dictationFixes
            dictationOutcomes = other.dictationOutcomes
        default:
            break
        }
    }
}

// MARK: - What a part holds

nonisolated extension HexBackup {
    /// How much of `part` there is: words, taps, swipes. nil for settings, which have no count.
    func count(of part: Part) -> Int? {
        guard let contents = parts[part] else { return 0 }
        func journal() -> TypingJournalSnapshot {
            contents.files[Self.journalFile]
                .flatMap { try? JSONDecoder().decode(TypingJournalSnapshot.self, from: $0) } ?? TypingJournalSnapshot()
        }
        switch part {
        case .keyboardSettings, .dictationSettings:
            return nil
        case .dictionary:
            return ((contents.settings["customVocabulary.terms"] as? [Any])?.count ?? 0)
                + ((contents.settings["wordReplacements.entries"] as? [Any])?.count ?? 0)
        case .learnedWords:
            // One list, or one for each language, which share most of their words.
            var words: Set<String> = []
            for (key, value) in contents.settings where !key.hasSuffix(".pending") && !key.hasSuffix(".uses") {
                guard let data = value as? Data, let list = try? JSONDecoder().decode([String].self, from: data) else { continue }
                words.formUnion(list)
            }
            return words.count
        case .wordUses:
            return contents.files[WordUseStore.fileName].flatMap(Part.wordUses)?.count ?? 0
        case .typingCorrections:
            return journal().corrections.count
        case .dictationCorrections:
            return journal().dictationFixes.count
        case .tapMap:
            return journal().tapCount
        case .swipeMap:
            return contents.files.values.compactMap(Part.swipeMap)
                .reduce(0) { $0 + $1.planes.reduce(0) { $0 + $1.swipes } }
        case .emoji:
            var emoji = Set((contents.settings["emoji.usage"] as? [String: Any])?.keys.map { $0 } ?? [])
            emoji.formUnion((contents.settings["emoji.tones"] as? [String: Any])?.keys.map { $0 } ?? [])
            emoji.formUnion(contents.settings["emoji.pins"] as? [String] ?? [])
            return emoji.count
        case .clipboard:
            return contents.files[Self.clipsFile].flatMap(Part.clips)?.count ?? 0
        case .apiKeys:
            return contents.settings.count
        }
    }

    /// Whether there is anything of `part` here to export or to import.
    func has(_ part: Part) -> Bool {
        guard let contents = parts[part] else { return false }
        if part == .tapMap, !contents.files.isEmpty, contents.files.keys.contains(where: { $0 != Self.journalFile }) { return true }
        return count(of: part) != 0
    }

    /// The service a dictation goes to with this file's dictation settings and a key for it;
    /// nil when they keep dictation on the iPhone.
    var remoteVendor: RemoteTranscriptionVendor? {
        guard let settings = parts[.dictationSettings]?.settings,
              settings[RemoteTranscriptionSettings.formerSwitchKey] as? Bool == true,
              settings[RemoteTranscriptionSettings.pickedKey] as? Bool ?? true else { return nil }
        return (settings[RemoteTranscriptionSettings.vendorKey] as? String).flatMap(RemoteTranscriptionVendor.init(rawValue:))
            ?? RemoteTranscriptionVendor.allCases[0]
    }
}
