import Foundation

/// The file Settings › Labs › Export and import writes and reads (`.hexbackup`): a property
/// list, since most of what it carries comes from the App Group's defaults and keeps its types
/// there. Each `Part` is on its own, so any of them can be left out when the file is written
/// and again when it is read.
///
/// It is not encrypted, and it can hold words you typed, what you copied and API keys: the
/// screens that make one say so.
nonisolated struct HexBackup {
    static let format = "anomaly.hex.mobile.backup"
    /// A reader takes this version and older ones. A setting or a part this Hex doesn't know is
    /// passed over, so only a change an older Hex would misread needs a new one.
    static let version = 1
    static let fileExtension = "hexbackup"
    /// Everything at its own limit comes to well under this.
    static let maxBytes = 32 * 1024 * 1024

    /// One part's saved values, as the stores keep them.
    struct Contents {
        /// Settings by their key in the App Group's defaults.
        var settings: [String: Any] = [:]
        /// Settings of this part that were at their default: importing puts them back there. A
        /// key in neither place is one the Hex that wrote the file didn't have, left alone.
        var unset: [String] = []
        /// Files by name (`Part.files`).
        var files: [String: Data] = [:]
    }

    enum Refusal: Error, Equatable {
        case tooLarge, notABackup, newerVersion, nothingToImport
    }

    var appVersion = ""
    var exportedAt = Date()
    var parts: [Part: Contents] = [:]
    /// Parts the file has that couldn't be read: damaged, or in a shape this Hex doesn't know.
    private(set) var unreadable: [Part] = []

    /// Only `chosen`'s parts.
    func keeping(_ chosen: Set<Part>) -> HexBackup {
        var copy = self
        copy.parts = parts.filter { chosen.contains($0.key) }
        return copy
    }

    // MARK: Writing

    private enum Field {
        static let format = "format"
        static let version = "version"
        static let appVersion = "appVersion"
        static let exportedAt = "exportedAt"
        static let parts = "parts"
        static let settings = "settings"
        static let unset = "unset"
        static let files = "files"
    }

    func data() throws -> Data {
        let written = parts.map { part, contents in
            (part.rawValue, [
                Field.settings: contents.settings,
                Field.unset: contents.unset,
                Field.files: contents.files,
            ] as [String: Any])
        }
        return try PropertyListSerialization.data(fromPropertyList: [
            Field.format: Self.format,
            Field.version: Self.version,
            Field.appVersion: appVersion,
            Field.exportedAt: exportedAt,
            Field.parts: Dictionary(uniqueKeysWithValues: written),
        ] as [String: Any], format: .binary, options: 0)
    }

    // MARK: Reading

    /// Whether `start`, a file's first bytes, could be a backup: a words file is JSON.
    static func looksLikeOne(_ start: Data) -> Bool {
        start.starts(with: Data("bplist".utf8))
    }

    /// Reads `data`, keeping only the settings and files each part names (`Part.keys`,
    /// `Part.files`), each checked and within the limits its own store keeps
    /// (`Part.checked`): a file can't put anything else on the iPhone.
    static func read(_ data: Data) -> Result<HexBackup, Refusal> {
        guard data.count <= maxBytes else { return .failure(.tooLarge) }
        guard looksLikeOne(data),
              let root = (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: Any],
              root[Field.format] as? String == format,
              let written = root[Field.version] as? Int, written >= 1,
              let parts = root[Field.parts] as? [String: Any]
        else { return .failure(.notABackup) }
        guard written <= version else { return .failure(.newerVersion) }

        var backup = HexBackup()
        backup.appVersion = root[Field.appVersion] as? String ?? ""
        backup.exportedAt = root[Field.exportedAt] as? Date ?? .distantPast
        for part in Part.allCases {
            guard let raw = parts[part.rawValue] else { continue }
            guard let raw = raw as? [String: Any] else {
                backup.unreadable.append(part)
                continue
            }
            let contents = Contents(
                settings: (raw[Field.settings] as? [String: Any] ?? [:]).filter { part.owns($0.key) },
                unset: (raw[Field.unset] as? [String] ?? []).filter(part.owns),
                files: (raw[Field.files] as? [String: Data] ?? [:]).filter { part.files.contains($0.key) }
            )
            if let checked = part.checked(contents) {
                backup.parts[part] = checked
            } else {
                backup.unreadable.append(part)
            }
        }
        guard !backup.parts.isEmpty || !backup.unreadable.isEmpty else { return .failure(.nothingToImport) }
        return .success(backup)
    }
}
