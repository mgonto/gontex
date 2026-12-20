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
    /// is picked as before (`SpeechModelChoice.select`); a service becomes the one in Labs
    /// too, and leaves the iPhone's model alone.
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

    /// Under the menu with a service picked: where dictations go. Without a key it says where
    /// to save one; with one, what Labs says (`RemoteTranscriptionSettingsSection.line`).
    static func remoteLine(hasKey: Bool, problem: RemoteTranscriptionProblem?, company: String) -> String {
        guard hasKey else {
            return String(localized: "Save a key from \(company) in Labs › Remote transcription. Until then, your voice stays on this iPhone.")
        }
        return RemoteTranscriptionSettingsSection.line(hasKey: true, saveFailed: false, problem: problem, company: company)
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
/// one means, and for a model on the iPhone that switching removes the other.
struct TranscriptionModelRow: View {
    let choice: TranscriptionChoice
    let options: [TranscriptionChoice]
    /// The iPhone's model, which a service falls back to.
    let local: TranscriptionChoice
    /// The picked service's key and its last dictation, for the line under the menu.
    let hasKey: Bool
    let problem: RemoteTranscriptionProblem?
    let onSelect: (TranscriptionChoice) -> Void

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
            Text(detail)
                .font(.subheadline)
                .foregroundStyle(HexTheme.textMuted)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("speech-model-choice-detail")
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
            TranscriptionChoice.remoteLine(hasKey: hasKey, problem: problem, company: vendor.company)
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
