import SwiftUI

/// Settings › Dictation › Model: what turns a dictation into words. A model on this iPhone
/// (`SpeechModelChoice`) or, while Labs › Remote transcription is on, one of its services
/// (`RemoteTranscriptionVendor`). Picking a service keeps the iPhone's model as it was: it
/// transcribes whenever the service can't.
enum TranscriptionChoice: Hashable {
    /// A model on the iPhone. nil where the iPhone hasn't the memory to pick between them
    /// (`KeyboardParakeetSettings.fits`): Hex then dictates with the engine it picks itself.
    case local(SpeechModelChoice?)
    case remote(RemoteTranscriptionVendor)

    /// What the menu offers: the iPhone's models, then every service while the Labs switch is
    /// on. One entry is no choice, and the row doesn't show.
    static func options(modelsFit: Bool, remote: RemoteTranscriptionSettings) -> [TranscriptionChoice] {
        let local: [TranscriptionChoice] = modelsFit ? SpeechModelChoice.allCases.map { .local($0) } : [.local(nil)]
        guard remote.isEnabled else { return local }
        return local + RemoteTranscriptionVendor.allCases.map { .remote($0) }
    }

    /// The one picked: the service while the Labs switch is on and the row is on a service
    /// (`RemoteTranscriptionSettings.isPicked`), else the iPhone's model.
    static func current(
        modelsFit: Bool,
        localModel: SpeechModelChoice,
        remote: RemoteTranscriptionSettings
    ) -> TranscriptionChoice {
        if remote.isEnabled, remote.isPicked { return .remote(remote.vendor) }
        return .local(modelsFit ? localModel : nil)
    }

    var isRemote: Bool {
        if case .remote = self { true } else { false }
    }

    /// "Local · English", "Remote · Scribe v3": where it runs, then its name. A service's
    /// name is its model's alone, short enough for the row and the menu; the line under the
    /// menu says whose it is.
    var label: String {
        switch self {
        case .local(let model?): String(localized: "Local · \(model.label)")
        case .local(nil): String(localized: "Local")
        case .remote(let vendor): String(localized: "Remote · \(vendor.modelName)")
        }
    }

    /// Picked in Settings. A model on the iPhone takes dictation back from the service and
    /// is picked as before (`SpeechModelChoice.select`); a service becomes the one dictations
    /// go to, and leaves the iPhone's model alone.
    @MainActor
    func select(
        remote: RemoteTranscriptionSettings = RemoteTranscriptionSettings(),
        selectLocal: @MainActor (SpeechModelChoice) -> Void = { $0.select() }
    ) {
        switch self {
        case .local(let model):
            remote.isPicked = false
            if let model { selectLocal(model) }
        case .remote(let vendor):
            remote.vendor = vendor
            remote.isPicked = true
        }
    }

    /// Under the menu with a service picked, where dictations go right now, in one line:
    /// the service once its key is saved, this iPhone until then, and what went wrong when
    /// the last dictation fell back to this iPhone.
    static func remoteLine(
        hasKey: Bool,
        saveFailed: Bool = false,
        problem: RemoteTranscriptionProblem?,
        company: String
    ) -> String {
        if saveFailed {
            return String(localized: "Hex couldn't save the key. Your voice stays on this iPhone.")
        }
        guard hasKey else {
            return String(localized: "Until you save a key from \(company), your voice stays on this iPhone.")
        }
        switch problem {
        case nil:
            return String(localized: "Key saved. Your dictations go to \(company).")
        case .keyRefused:
            return String(localized: "\(company) refused this key, so Hex dictated on this iPhone.")
        case .unreachable, .timedOut, .refused, .unreadableRecording:
            return String(localized: "Hex couldn't get the last dictation from \(company), so it dictated on this iPhone.")
        }
    }

    /// Under that: what transcribes when the service can't, the iPhone's model as picked last.
    static func fallbackLine(company: String, local: TranscriptionChoice) -> String {
        guard case .local(_?) = local else {
            return String(localized: "If \(company) can't be reached, Hex dictates on this iPhone.")
        }
        return String(localized: "If \(company) can't be reached, Hex uses \(local.label).")
    }
}

/// The Model row in the speech model card: a menu of `TranscriptionChoice`, what the picked
/// one means, and for a model on the iPhone that switching removes the other. With a service
/// picked it is also where that service's API key is saved: a field and Save key until
/// there is one, then Remove key. The key goes to the Keychain and is never shown again
/// (`RemoteTranscriptionSettings.saveKey`); a company's models share it.
struct TranscriptionModelRow: View {
    let choice: TranscriptionChoice
    let options: [TranscriptionChoice]
    /// The iPhone's model, which a service falls back to.
    let local: TranscriptionChoice
    /// The picked service's key and its last dictation, for the line under the menu.
    let hasKey: Bool
    let problem: RemoteTranscriptionProblem?
    let onSelect: (TranscriptionChoice) -> Void
    /// A key was saved or removed: the page reads the Keychain again.
    var onKeyChange: () -> Void = {}

    @State private var keyDraft = ""
    @State private var saveFailed = false
    @FocusState private var keyFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SettingsAdaptiveRow(title: String(localized: "Model")) {
                Menu {
                    Section {
                        ForEach(options.filter { !$0.isRemote }, id: \.self, content: button)
                    }
                    Section {
                        ForEach(options.filter(\.isRemote), id: \.self, content: button)
                    }
                } label: {
                    SettingsMenuValue(value: choice.label)
                }
                .accessibilityLabel(String(localized: "Model"))
                .accessibilityValue(choice.label)
                .accessibilityIdentifier("speech-model-choice")
            }
            if choice.isRemote, !hasKey {
                keyField
            }
            Text(detail)
                .font(.subheadline)
                .foregroundStyle(HexTheme.textMuted)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("speech-model-choice-detail")
            if choice.isRemote {
                keyButton
            }
            if let note {
                Text(note)
                    .font(.footnote)
                    .foregroundStyle(HexTheme.textFaint)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("speech-model-choice-note")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        // A key typed for one service is not the next one's.
        .onChange(of: choice) {
            keyDraft = ""
            saveFailed = false
        }
    }

    private var keyField: some View {
        SecureField(String(localized: "API key"), text: $keyDraft)
            .font(.body)
            .foregroundStyle(HexTheme.textBase)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .submitLabel(.done)
            .focused($keyFocused)
            .onSubmit(saveKey)
            .accessibilityIdentifier("remote-transcription-key")
            .accessibilityLabel(String(localized: "API key"))
            .padding(.horizontal, 12)
            .frame(minHeight: 38)
            .background(
                HexTheme.layer01,
                in: RoundedRectangle(cornerRadius: HexTheme.controlRadius, style: .continuous)
            )
    }

    private var keyButton: some View {
        Group {
            if hasKey {
                Button("Remove key") {
                    try? RemoteTranscriptionSettings().removeKey()
                    RemoteTranscriptionSettings().note(nil)
                    onKeyChange()
                }
                .accessibilityIdentifier("remote-transcription-remove-key")
            } else {
                Button("Save key", action: saveKey)
                    .disabled(keyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("remote-transcription-save-key")
            }
        }
        .font(.subheadline.weight(.medium))
        .foregroundStyle(HexTheme.textBase)
        .buttonStyle(MultilingualStatusButtonStyle())
    }

    private func saveKey() {
        let key = keyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        do {
            try RemoteTranscriptionSettings().saveKey(key)
            RemoteTranscriptionSettings().note(nil)
            saveFailed = false
            keyDraft = ""
            keyFocused = false
        } catch {
            saveFailed = true
        }
        onKeyChange()
    }

    private func button(_ candidate: TranscriptionChoice) -> some View {
        Button {
            onSelect(candidate)
        } label: {
            if candidate == choice {
                Label(candidate.label, systemImage: "checkmark")
            } else {
                Text(candidate.label)
            }
        }
    }

    private var detail: String {
        switch choice {
        case .local(let model?):
            model.detail
        case .local(nil):
            String(localized: "Your voice stays on this iPhone.")
        case .remote(let vendor):
            TranscriptionChoice.remoteLine(hasKey: hasKey, saveFailed: saveFailed, problem: problem, company: vendor.company)
        }
    }

    private var note: String? {
        switch choice {
        case .local(_?):
            String(localized: "Other languages use Apple's speech recognition. Switching models downloads the new one and removes the old.")
        case .local(nil):
            nil
        case .remote(let vendor):
            TranscriptionChoice.fallbackLine(company: vendor.company, local: local)
        }
    }
}
