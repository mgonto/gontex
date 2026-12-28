import SwiftUI

/// What an exported file has, with a switch for each part and what it replaces on this iPhone.
/// Nothing changes until Import. It opens from Settings › Labs › Export and import, and for a
/// file AirDrop or Files hands Hex (`HexInbox`).
struct HexBackupReviewSheet: View {
    /// nil: the file couldn't be opened at all.
    let result: Result<HexBackup, HexBackup.Refusal>?

    @Environment(\.dismiss) private var dismiss
    @State private var chosen = Set(HexBackup.Part.allCases)
    @State private var current = HexBackup()
    /// The parts that couldn't be written, once Import ran.
    @State private var failed: [HexBackup.Part]?
    @State private var undone = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(title)
                    .font(.title.weight(.semibold))
                    .foregroundStyle(HexTheme.textBase)
                    .accessibilityAddTraits(.isHeader)
                    .frame(minHeight: 52, alignment: .leading)
                content
            }
            .frame(maxWidth: 520, alignment: .leading)
            .padding(.horizontal, HexTheme.pageMargin)
            .padding(.top, 12)
            .padding(.bottom, 24)
            .frame(maxWidth: .infinity)
        }
        .background(HexTheme.bgDeep.ignoresSafeArea())
        .onAppear { current = HexBackupStore().current() }
    }

    private var title: String {
        if undone { return String(localized: "Import undone") }
        return failed == nil ? String(localized: "Import to Hex") : String(localized: "Imported")
    }

    @ViewBuilder
    private var content: some View {
        switch result {
        case nil:
            paragraph(String(localized: "Hex couldn’t open that file."))
            doneButton
        case .failure(let refusal):
            paragraph(Self.sentence(for: refusal))
            doneButton
        case .success(let backup):
            if undone {
                paragraph(String(localized: "Everything the import replaced is back."))
                doneButton
            } else if let failed {
                paragraph(Self.outcome(failed: failed))
                HStack(spacing: 8) {
                    Spacer(minLength: 0)
                    if HexBackupImport().undoDate != nil {
                        secondary(String(localized: "Undo"), action: undo)
                    }
                    primary(String(localized: "Done")) { dismiss() }
                }
            } else {
                review(backup)
            }
        }
    }

    @ViewBuilder
    private func review(_ backup: HexBackup) -> some View {
        let imported = chosen.filter(backup.has)
        note(Self.origin(backup))
        paragraph(String(localized: "What you leave on replaces the same thing on this iPhone. You can undo it for a week."))

        HexBackupPartsList(backup: backup, replacing: current, chosen: $chosen)

        if imported.contains(.dictationSettings), let vendor = backup.remoteVendor {
            note(String(localized: "These dictation settings pick \(vendor.displayName): with an API key saved, what you dictate goes to \(vendor.company)."))
        }
        if !backup.unreadable.isEmpty {
            note(String(localized: "Hex can’t read this in the file, so it stays as it is: \(Self.names(backup.unreadable))."))
        }
        HStack(spacing: 8) {
            Spacer(minLength: 0)
            secondary(String(localized: "Cancel")) { dismiss() }
            primary(String(localized: "Import")) { run(backup.keeping(imported)) }
                .disabled(imported.isEmpty)
                .opacity(imported.isEmpty ? 0.4 : 1)
                .accessibilityIdentifier("backup-run-import")
        }
        .padding(.top, 8)
    }

    private func run(_ backup: HexBackup) {
        let before = HexBackupSwitches()
        failed = HexBackupImport().run(backup)
        before.follow()
        NotificationCenter.default.post(name: .hexBackupDidImport, object: nil)
    }

    private func undo() {
        let before = HexBackupSwitches()
        guard HexBackupImport().undo() != nil else { return }
        undone = true
        before.follow()
        NotificationCenter.default.post(name: .hexBackupDidImport, object: nil)
    }

    // MARK: Pieces

    private func paragraph(_ text: String) -> some View {
        Text(verbatim: text)
            .font(.body)
            .foregroundStyle(HexTheme.textBase)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func note(_ text: String) -> some View {
        Text(verbatim: text)
            .font(.callout)
            .foregroundStyle(HexTheme.textMuted)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var doneButton: some View {
        HStack {
            Spacer(minLength: 0)
            primary(String(localized: "Done")) { dismiss() }
        }
    }

    private func primary(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.body.weight(.semibold))
                .foregroundStyle(HexTheme.textContrast)
                .padding(.horizontal, 24)
                .frame(minHeight: 48)
                .background(HexTheme.bgContrast, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func secondary(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(.body.weight(.medium))
            .foregroundStyle(HexTheme.textBase)
            .padding(.horizontal, 16)
            .frame(minHeight: 48)
            .contentShape(Rectangle())
            .buttonStyle(.plain)
    }

    // MARK: Words

    /// "Exported 28 Dec 2026 at 10:04 from version 1.2", as the file says.
    static func origin(_ backup: HexBackup) -> String {
        let date = backup.exportedAt.formatted(date: .abbreviated, time: .shortened)
        let version = HexWordsText.display(backup.appVersion)
        guard !version.isEmpty else { return String(localized: "Exported \(date)") }
        return String(localized: "Exported \(date) from version \(version)")
    }

    static func names(_ parts: [HexBackup.Part]) -> String {
        parts.map(\.title).formatted(.list(type: .and))
    }

    static func outcome(failed: [HexBackup.Part]) -> String {
        failed.isEmpty
            ? String(localized: "Hex uses it from now on, and the keyboard from the next time it opens.")
            : String(localized: "Hex couldn’t save this part of it: \(names(failed)). Undo puts back what was there.")
    }

    static func sentence(for refusal: HexBackup.Refusal) -> String {
        switch refusal {
        case .tooLarge: String(localized: "Hex didn’t open this file: it’s larger than 32 MB.")
        case .notABackup: String(localized: "Hex didn’t open this file: it isn’t one that Export and import made, or it’s damaged.")
        case .newerVersion: String(localized: "A newer version of Hex made this file. Update Hex to import it.")
        case .nothingToImport: String(localized: "There is nothing in this file that Hex can import.")
        }
    }
}
