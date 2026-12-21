import SwiftUI

/// Settings › Labs › Dictation › Remote transcription card (off by default): one switch and
/// nothing else. On, Settings › Dictation › Model lists the speech services beside the
/// models on the iPhone and is moved to one (`TranscriptionChoice`); the service is picked
/// there, and its API key is saved in the row under that menu (`TranscriptionModelRow`).
/// Until a key is saved nothing leaves the iPhone, whatever the switch says
/// (`RemoteTranscriptionSettings.active`).
struct RemoteTranscriptionSettingsSection: View {
    @Binding var revision: Int

    private var isEnabled: Bool {
        _ = revision
        return RemoteTranscriptionSettings().isEnabled
    }

    var body: some View {
        SettingsCard {
            SettingsToggleRow(
                title: String(localized: "Remote transcription"),
                detail: String(localized: "Adds speech services to Settings › Dictation › Model, where you pick one and save your own key. Off, your voice stays on this iPhone."),
                isOn: Binding(
                    get: { isEnabled },
                    set: { enabled in
                        RemoteTranscriptionSettings().isEnabled = enabled
                        revision += 1
                    }
                )
            )
            .accessibilityIdentifier("remote-transcription-switch")
        }
    }
}
