import SwiftUI
import UniformTypeIdentifiers

/// Settings › Labs › Export and import: writes what the person chooses of everything Hex saves
/// on this iPhone to one file, and opens such a file to import from. It does nothing until
/// something is tapped, so it has no switch.
struct HexBackupPage: View {
    @State private var backup = HexBackup()
    @State private var chosen = Set(HexBackup.Part.allCases.filter { !$0.isPrivate })
    @State private var opens = false
    @State private var problem: String?
    @State private var undoDate: Date?
    @State private var confirmingUndo = false

    /// What an export would write now: chosen, and something saved.
    private var exported: Set<HexBackup.Part> {
        chosen.filter(backup.has)
    }

    private var available: Set<HexBackup.Part> {
        Set(HexBackup.Part.allCases.filter(backup.has))
    }

    var body: some View {
        Text("Save your settings and what Hex learned about how you type to one file, to keep or to bring to another iPhone.")
            .font(.callout)
            .foregroundStyle(HexTheme.textMuted)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 16)

        SettingsCard {
            Button {
                opens = true
            } label: {
                HStack(spacing: 12) {
                    SettingsRowLabel(
                        title: String(localized: "Import a file…"),
                        detail: String(localized: "See what is in it and choose before anything changes")
                    )
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(HexTheme.textMuted)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .frame(minHeight: 54)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("backup-import")

            if let undoDate {
                SettingsDivider()
                undoRow(undoDate)
            }
        }

        HStack {
            SettingsSectionHeader(title: "Choose what to export")
            Spacer(minLength: 8)
            Button(exported == available ? String(localized: "Select none") : String(localized: "Select all")) {
                chosen = exported == available ? [] : available
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(HexTheme.textBase)
            .buttonStyle(.plain)
            .padding(.trailing, 16)
            .padding(.top, 12)
            .accessibilityIdentifier("backup-select-all")
        }

        HexBackupPartsList(backup: backup, chosen: $chosen)

        SettingsCard {
            Button(action: export) {
                SettingsLinkLabel(title: String(localized: "Export…"), trailingIcon: "square.and.arrow.up")
            }
            .buttonStyle(.plain)
            .disabled(exported.isEmpty)
            .opacity(exported.isEmpty ? 0.4 : 1)
            .accessibilityIdentifier("backup-export")
        }
        .padding(.top, 12)

        Text(problem ?? String(localized: "The file isn’t encrypted. It can hold words you typed, so keep it somewhere private. The swipe map only works on an iPhone with the same screen."))
            .font(.footnote)
            .foregroundStyle(HexTheme.textMuted)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 16)

        Color.clear.frame(height: 0)
            .onAppear(perform: reload)
            .onReceive(NotificationCenter.default.publisher(for: .hexBackupDidImport)) { _ in reload() }
            .fileImporter(isPresented: $opens, allowedContentTypes: [.data]) { result in
                if case .success(let url) = result { HexInbox.open(url, picked: .backup) }
            }
    }

    private func undoRow(_ date: Date) -> some View {
        Button {
            confirmingUndo = true
        } label: {
            SettingsRowLabel(
                title: String(localized: "Undo last import"),
                detail: String(localized: "Imported \(date.formatted(date: .abbreviated, time: .shortened))")
            )
            .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
            .padding(.horizontal, 16)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("backup-undo")
        .confirmationDialog("Undo last import?", isPresented: $confirmingUndo, titleVisibility: .visible) {
            Button("Undo import", role: .destructive) {
                let before = HexBackupSwitches()
                if HexBackupImport().undo() != nil { before.follow() }
                reload()
            }
        } message: {
            Text("What the import replaced comes back, and what Hex learned there since then is lost.")
        }
    }

    private func reload() {
        backup = HexBackupStore().current()
        undoDate = HexBackupImport().undoDate
    }

    private func export() {
        problem = nil
        let written = HexBackupStore().current(exported)
        guard let url = try? Self.temporaryFile(written) else {
            problem = String(localized: "Hex couldn’t write the file.")
            return
        }
        ShareSheet.present([url]) { _ in
            try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
        }
    }

    /// `backup` in a private temporary folder, named for the day.
    static func temporaryFile(_ backup: HexBackup) throws -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("HexBackup-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let day = backup.exportedAt.formatted(.iso8601.year().month().day())
        let url = folder.appendingPathComponent("Hex backup \(day)." + HexBackup.fileExtension)
        try backup.data().write(to: url, options: [.atomic, .completeFileProtection])
        return url
    }
}

extension Notification.Name {
    /// An import, or its undo, replaced what Hex has saved.
    static let hexBackupDidImport = Notification.Name("anomaly.hex.backup.didImport")
}
