import Foundation

/// How often you tap and swipe each everyday word, kept on the iPhone (`word-uses.json` in
/// the App Group) for unclear swipes and slips to lean on (`WordLeans`).
///
/// Only a word that stood counts: the next word was finished right after it, so it was not
/// erased, changed or left (`FullKeyboardEngine.wordWentIn`). With it, how often a swipe was
/// put right to the word, and how often a swipe typed it and you took it back
/// (`FullKeyboardEngine.countSwipeCorrection`). Only a word a bundled word list
/// has counts, so a name, a code or a word of your own is never in here, and neither is a word
/// Hex never suggests. No order, no neighbours, no time of day: a word, how often, and the day
/// it was last used. It is part of what Learn how I type keeps: neither read nor added to
/// while that is off, and erased with Delete what Hex learned.
@MainActor
final class WordUseStore {
    /// How often a word was used: `score` halves every `halfLife` days, so what you used to
    /// say fades; `times` is the plain count, for Typing insights.
    nonisolated struct Use: Codable, Equatable, Sendable {
        var score: Double
        var day: Int
        var times: Int
        /// Swipes you put right to this word, and swipes that typed it and you took back or
        /// replaced (`FullKeyboardEngine.countSwipeCorrection`). Both fade as `score` does.
        /// Absent in a list written before they were counted.
        var fixed: Double?
        var rejected: Double?

        static let halfLife = 30.0

        private func faded(_ value: Double, on today: Int) -> Double {
            value * pow(0.5, Double(max(0, today - day)) / Self.halfLife)
        }

        func score(on today: Int) -> Double { faded(score, on: today) }
        func fixed(on today: Int) -> Double { faded(fixed ?? 0, on: today) }
        func rejected(on today: Int) -> Double { faded(rejected ?? 0, on: today) }

        func used(_ more: Int, on today: Int) -> Use {
            adding(Counts(uses: more), on: today)
        }

        func adding(_ more: Counts, on today: Int) -> Use {
            func kept(_ value: Double) -> Double? { value > 0 ? value : nil }
            return Use(
                score: score(on: today) + Double(more.uses), day: max(day, today), times: times + more.uses,
                fixed: kept(fixed(on: today) + Double(more.fixed)), rejected: kept(rejected(on: today) + Double(more.rejected))
            )
        }
    }

    /// What was counted for a word and is not saved yet.
    nonisolated struct Counts: Equatable, Sendable {
        var uses = 0
        var fixed = 0
        var rejected = 0
    }

    nonisolated static let fileName = "word-uses.json"
    /// The list keeps this many words, the most used ones.
    nonisolated static let maxWords = 2_000
    /// A list that grew past this is not one this keyboard wrote.
    nonisolated static let maxBytes = 512 * 1024

    private(set) static var shared: WordUseStore?

    /// The one list a process keeps; nil, and nothing held, while Learn how I type is off.
    static func shared(enabled: Bool) -> WordUseStore? {
        guard enabled else {
            shared?.save()
            shared = nil
            return nil
        }
        if let shared {
            shared.refresh()
            return shared
        }
        let store = WordUseStore()
        shared = store
        return store
    }

    /// Lowercased words and how often each was used.
    private(set) var uses: [String: Use]
    /// Counted here and not saved yet: added to whatever is on disk then, so another
    /// keyboard process never loses its own.
    private var pending: [String: Counts] = [:]
    private let url: URL?
    private let settings: TypingJournalSettings
    private let now: () -> TimeInterval
    private var loadedAt: TimeInterval
    private var fileDate: Date?

    init(
        directory: URL? = WordUseStore.directory,
        settings: TypingJournalSettings = TypingJournalSettings(),
        now: @escaping () -> TimeInterval = { Date().timeIntervalSince1970 }
    ) {
        url = directory?.appendingPathComponent(Self.fileName)
        self.settings = settings
        self.now = now
        uses = Self.load(from: url)
        loadedAt = max(now(), settings.erasedAt)
        fileDate = url.flatMap(Self.modificationDate)
    }

    /// A test run keeps what it types in memory: neither read from the simulator's list nor
    /// written to it, as `KeyboardBridge.sharedDefaults`.
    nonisolated static var directory: URL? {
        KeyboardBridge.isUnderTest ? nil : FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: KeyboardBridge.appGroup)
    }

    var today: Int { Int((now() / 86_400).rounded(.down)) }

    /// `word` was used once more.
    func note(_ word: String) {
        dropIfErased()
        let key = word.lowercased()
        count(Counts(uses: 1), for: key)
    }

    /// A swipe was put right to `word`: the words in `rejected` are what swipes had typed
    /// there, each taken back or replaced. All lowercased.
    func noteCorrection(to word: String?, from rejected: Set<String>) {
        dropIfErased()
        if let word { count(Counts(fixed: 1), for: word) }
        for word in rejected { count(Counts(rejected: 1), for: word) }
    }

    private func count(_ more: Counts, for key: String) {
        uses[key] = (uses[key] ?? Use(score: 0, day: today, times: 0)).adding(more, on: today)
        var kept = pending[key] ?? Counts()
        kept.uses += more.uses
        kept.fixed += more.fixed
        kept.rejected += more.rejected
        pending[key] = kept
    }

    /// Writes what was counted since the last time, on top of the list as it is on disk.
    func save() {
        dropIfErased()
        guard !pending.isEmpty, let url else { return }
        let day = today
        var merged = Self.load(from: url)
        for (word, more) in pending {
            merged[word] = (merged[word] ?? Use(score: 0, day: day, times: 0)).adding(more, on: day)
        }
        if merged.count > Self.maxWords {
            // A word swipes keep typing and you keep taking back is never used, and stays.
            func weight(_ use: Use) -> Double { use.score(on: day) + use.fixed(on: day) + use.rejected(on: day) }
            let ranked = merged.sorted { (weight($0.value), $1.key) > (weight($1.value), $0.key) }
            merged = Dictionary(uniqueKeysWithValues: ranked.prefix(Self.maxWords).map { ($0.key, $0.value) })
        }
        guard let data = try? JSONEncoder().encode(merged),
              (try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])) != nil else { return }
        // It stays on this iPhone, so out of its backups too.
        var kept = url, values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? kept.setResourceValues(values)
        uses = merged
        pending = [:]
        fileDate = Self.modificationDate(url)
    }

    /// Picks up what another process wrote or erased, when the keyboard shows.
    func refresh() {
        dropIfErased()
        guard let url, Self.modificationDate(url) != fileDate else { return }
        if pending.isEmpty {
            uses = Self.load(from: url)
            fileDate = Self.modificationDate(url)
        } else {
            save()
        }
    }

    private func dropIfErased() {
        let erasedAt = settings.erasedAt
        guard erasedAt > loadedAt else { return }
        uses = [:]
        pending = [:]
        loadedAt = erasedAt
        fileDate = nil
    }

    // MARK: - On disk

    nonisolated static func load(from url: URL?) -> [String: Use] {
        guard let url, let data = try? Data(contentsOf: url), data.count <= maxBytes,
              let uses = try? JSONDecoder().decode([String: Use].self, from: data) else { return [:] }
        return uses
    }

    /// The words used most lately, for Typing insights.
    nonisolated static func mostUsed(_ limit: Int, in directory: URL? = directory, on day: Int? = nil) -> [(word: String, times: Int)] {
        let day = day ?? Int((Date().timeIntervalSince1970 / 86_400).rounded(.down))
        return load(from: directory?.appendingPathComponent(fileName))
            .filter { $0.value.times > 0 }
            .sorted { ($0.value.score(on: day), $1.key) > ($1.value.score(on: day), $0.key) }
            .prefix(limit)
            .map { (word: $0.key, times: $0.value.times) }
    }

    /// Delete what Hex learned (`TypingJournal.delete`), which also tells every process that
    /// holds the list to drop it (`erasedAt`).
    nonisolated static func delete(in directory: URL?) {
        guard let url = directory?.appendingPathComponent(fileName) else { return }
        try? FileManager.default.removeItem(at: url)
    }

    nonisolated private static func modificationDate(_ url: URL) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    }
}
