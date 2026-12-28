import Foundation

/// Reads what Hex has saved on this iPhone into a `HexBackup`, and puts one's parts in its
/// place. Importing a part replaces it: what the file has is what this iPhone has afterwards.
@MainActor
struct HexBackupStore {
    var defaults: UserDefaults? = KeyboardBridge.sharedDefaults
    /// The App Group's folder.
    var directory: URL? = FileManager.default.containerURL(
        forSecurityApplicationGroupIdentifier: KeyboardBridge.appGroup
    )
    var keys: RemoteTranscriptionKeyStoring = RemoteTranscriptionKeychain()

    private var journal: TypingJournalSettings { TypingJournalSettings(defaults: defaults) }

    /// The keyboard deletes and rewrites these files itself, so they are found where it does.
    private func url(for file: String) -> URL? {
        let folder = file == HexBackup.clipsFile
            ? directory?.appendingPathComponent("Library/Application Support/ClipboardHistory", isDirectory: true)
            : directory
        return folder?.appendingPathComponent(file)
    }

    // MARK: Reading

    /// What this iPhone has saved of `parts`, a part with nothing in it included.
    func current(_ parts: Set<HexBackup.Part> = Set(HexBackup.Part.allCases)) -> HexBackup {
        flush()
        var backup = HexBackup()
        backup.appVersion = HexWordsWriter.appVersion()
        for part in parts {
            // Checked as an import is: what isn't in a shape Hex can read here isn't exported.
            backup.parts[part] = part.checked(contents(of: part)) ?? HexBackup.Contents(unset: part.keys)
        }
        return backup
    }

    /// What this process holds and hasn't saved yet, so the files have it.
    private func flush() {
        TypingJournal.flushShared()
        WordUseStore.shared?.save()
        AdaptiveTouch.current?.save()
        AdaptiveTouch.waitForWrites()
        SwipeMap.current?.save()
        SwipeMap.waitForWrites()
        ClipboardHistoryStore.waitForWrites()
    }

    private func contents(of part: HexBackup.Part) -> HexBackup.Contents {
        var out = HexBackup.Contents()
        if part == .apiKeys {
            for vendor in HexBackup.keyHolders {
                out.settings[vendor.rawValue] = keys.key(for: vendor)
            }
            return out
        }
        for key in part.keys {
            if let value = defaults?.object(forKey: key) {
                out.settings[key] = value
            } else {
                out.unset.append(key)
            }
        }
        if part == .learnedWords {
            for key in learnedWordKeys { out.settings[key] = defaults?.object(forKey: key) }
        }
        for file in part.files {
            guard let url = url(for: file) else { continue }
            if file == HexBackup.journalFile {
                out.files[file] = try? JSONEncoder().encode(TypingJournal.load(from: url).only(part))
            } else {
                out.files[file] = try? Data(contentsOf: url)
            }
        }
        return out
    }

    /// Each language's own list, and every list's counts (`LearnedWordsStore.isScopedKey`).
    private var learnedWordKeys: [String] {
        defaults?.dictionaryRepresentation().keys.filter(LearnedWordsStore.isScopedKey) ?? []
    }

    // MARK: Writing

    /// Replaces each of `backup`'s parts here with its own. Returns the parts that couldn't be
    /// written whole.
    func replace(with backup: HexBackup) -> [HexBackup.Part] {
        flush()
        return HexBackup.Part.allCases.filter { part in
            guard let contents = backup.parts[part] else { return false }
            return !replace(part, with: contents)
        }
    }

    private func replace(_ part: HexBackup.Part, with contents: HexBackup.Contents) -> Bool {
        if part == .apiKeys {
            // Only the services the file has a key for: another one's key stays.
            return contents.settings.allSatisfy { name, value in
                guard let vendor = RemoteTranscriptionVendor(rawValue: name), let key = value as? String else { return false }
                return (try? keys.setKey(key, for: vendor)) != nil
            }
        }
        if part == .learnedWords {
            for key in learnedWordKeys { defaults?.removeObject(forKey: key) }
        }
        for (key, value) in contents.settings where part.owns(key) {
            defaults?.set(value, forKey: key)
        }
        for key in contents.unset where contents.settings[key] == nil {
            defaults?.removeObject(forKey: key)
        }
        var written = true
        for file in part.files {
            let saved: Bool
            if file == HexBackup.journalFile {
                saved = replaceJournal(part, with: contents.files[file])
            } else {
                saved = write(stamped(contents.files[file], as: part), to: file)
            }
            written = saved && written
        }
        // Last, so a keyboard that loads again finds all of it.
        if let store = part.stampedStore { ImportStamp(defaults: defaults).bump(store) }
        return written
    }

    private func replaceJournal(_ part: HexBackup.Part, with data: Data?) -> Bool {
        let imported = data.flatMap { try? JSONDecoder().decode(TypingJournalSnapshot.self, from: $0) } ?? TypingJournalSnapshot()
        return TypingJournal.edit(in: directory, settings: journal) { $0.take(part, from: imported) }
    }

    /// A tap or swipe map from before Reset touch learning last ran here is one the keyboard
    /// drops (`generation`): an import is newer than that reset.
    private func stamped(_ data: Data?, as part: HexBackup.Part) -> Data? {
        guard let data else { return nil }
        let resetAt = AdaptiveTouchSettings(defaults: defaults).resetAt
        switch part {
        case .tapMap:
            guard var model = AdaptiveTouchModel(data: data) else { return nil }
            model.generation = resetAt
            return model.serialized()
        case .swipeMap:
            guard var model = HexBackup.Part.swipeMap(data) else { return nil }
            model.generation = resetAt
            return try? JSONEncoder().encode(model)
        default:
            return data
        }
    }

    /// Writes `file` as its store does (kept off iCloud's backup, readable once the iPhone was
    /// unlocked), or removes it when the import has none.
    private func write(_ data: Data?, to file: String) -> Bool {
        guard var url = url(for: file) else { return false }
        guard let data else {
            try? FileManager.default.removeItem(at: url)
            return !FileManager.default.fileExists(atPath: url.path)
        }
        try? FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication]
        )
        guard (try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])) != nil else { return false }
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
        return true
    }
}

private extension HexBackup.Part {
    /// The store a running keyboard holds in memory that this part replaces. The journal has a
    /// stamp of its own (`TypingJournalSettings.editedAt`), and `WordUseStore` loads its file
    /// again when that changes.
    var stampedStore: ImportStamp.Store? {
        switch self {
        case .learnedWords: .learnedWords
        case .tapMap: .tapMap
        case .swipeMap: .swipeMap
        case .emoji: .emoji
        case .clipboard: .clipboard
        default: nil
        }
    }
}
