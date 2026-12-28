import Foundation

/// Imports a file's parts, and keeps what they replaced so the last import can be undone for a
/// week: in a file of Hex's own, encrypted while the iPhone is locked and left out of its
/// backups, with the API keys it replaced in the Keychain. Deleting what Hex learned, or
/// anything else an import can bring back, forgets that copy too.
@MainActor
struct HexBackupImport {
    static let undoLifetime: TimeInterval = 7 * 86_400

    var store = HexBackupStore()
    var undoKeys: RemoteTranscriptionKeyStoring = RemoteTranscriptionKeychain(
        service: RemoteTranscriptionKeychain.service + ".before-import"
    )
    var undoURL: URL? = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
        .appendingPathComponent("BeforeImport", isDirectory: true)
        .appendingPathComponent("before." + HexBackup.fileExtension)

    /// Replaces each part of `backup` on this iPhone. Returns the parts that couldn't be written.
    func run(_ backup: HexBackup) -> [HexBackup.Part] {
        forgetUndo()
        saveUndo(for: backup)
        return store.replace(with: backup)
    }

    private func saveUndo(for backup: HexBackup) {
        guard let undoURL else { return }
        var before = store.current(Set(backup.parts.keys))
        before.exportedAt = Date()
        if let imported = backup.parts[.apiKeys] {
            // Which services' keys are replaced; the keys themselves stay in the Keychain.
            let names = Array(imported.settings.keys)
            for vendor in names.compactMap(RemoteTranscriptionVendor.init(rawValue:)) {
                try? undoKeys.setKey(store.keys.key(for: vendor), for: vendor)
            }
            before.parts[.apiKeys] = HexBackup.Contents(unset: names)
        }
        var folder = undoURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? folder.setResourceValues(values)
        try? before.data().write(to: undoURL, options: [.atomic, .completeFileProtection])
    }

    /// When the import that can be undone ran; nil when there is none.
    var undoDate: Date? { undoable?.exportedAt }

    private var undoable: HexBackup? {
        guard let undoURL, let data = try? Data(contentsOf: undoURL),
              case .success(let before) = HexBackup.read(data),
              abs(before.exportedAt.timeIntervalSinceNow) < Self.undoLifetime else { return nil }
        return before
    }

    /// Puts back what the last import replaced. nil when there is nothing to put back;
    /// otherwise its parts.
    func undo() -> Set<HexBackup.Part>? {
        guard let before = undoable else { return nil }
        for vendor in (before.parts[.apiKeys]?.unset ?? []).compactMap(RemoteTranscriptionVendor.init(rawValue:)) {
            try? store.keys.setKey(undoKeys.key(for: vendor), for: vendor)
        }
        let parts = Set(before.parts.keys)
        guard store.replace(with: before.keeping(parts.subtracting([.apiKeys]))).isEmpty else { return nil }
        forgetUndo()
        return parts
    }

    func forgetUndo() {
        guard let undoURL, FileManager.default.fileExists(atPath: undoURL.path) else { return }
        try? FileManager.default.removeItem(at: undoURL)
        for vendor in HexBackup.keyHolders { try? undoKeys.setKey(nil, for: vendor) }
    }

    /// Forgets a copy older than a week, when Hex opens.
    func prune() {
        guard let undoURL, FileManager.default.fileExists(atPath: undoURL.path),
              // Locked, the copy can't be read yet: not a reason to delete it.
              (try? Data(contentsOf: undoURL)) != nil, undoable == nil else { return }
        forgetUndo()
    }
}

/// The switches that start or stop something in Hex besides being saved, as they were before
/// an import, so what changed can be started or stopped as its own switch would.
@MainActor
struct HexBackupSwitches {
    private let cleanup = CleanupTaggerSettings().isEnabled
    private let fourteenLanguages = CohereNanoSettings().isEnabled
    private let multilingual = MultilingualParakeetSettings().isEnabled
    private let keyboardModel = KeyboardParakeetSettings().isEnabled

    /// After an import or its undo: Hex follows the settings it brought. Keyboards read theirs
    /// the next time they show.
    func follow(_ dictation: DictationController = .shared) {
        dictation.readImportedSettings()
        if CleanupTaggerSettings().isEnabled != cleanup {
            if cleanup { CleanupV3Engine.shared.unload() } else { CleanupV3Engine.shared.prepare() }
        }
        if MultilingualParakeetSettings().isEnabled != multilingual {
            SpeechModelDownloadNetwork.shared.forgetMobileData()
            dictation.multilingualParakeetChanged()
            dictation.startKeyboardParakeetDownloadIfWanted()
        }
        if KeyboardParakeetSettings().isEnabled != keyboardModel {
            dictation.keyboardParakeetChanged()
        }
        if CohereNanoSettings().isEnabled != fourteenLanguages {
            if fourteenLanguages {
                CohereNanoDownload.shared.switchTurnedOff()
            } else {
                CohereNanoDownload.shared.switchTurnedOn()
            }
            dictation.cohereNanoChanged()
        }
        dictation.followEngineSettings()
        ClipboardHistoryStore.shared.reload()
        NotificationCenter.default.post(name: .hexWordsListsDidChange, object: nil)
    }
}
