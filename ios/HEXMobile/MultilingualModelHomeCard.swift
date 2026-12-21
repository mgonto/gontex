import SwiftUI

/// Home's word that the multilingual model (Settings › Dictation › Model: Multilingual, picked
/// unless English was) is on the iPhone: once its download finishes, "Multilingual speech model"
/// with what the keyboard does with it ("Downloaded. The keyboard gets it ready the next time it
/// opens.", then "Ready in the keyboard"), until its ✕. While it downloads or loads,
/// `MultilingualModelStatus` says so above it instead. Only after a download that finished in
/// this build or a later one: a model that was here already says nothing new.
struct MultilingualModelHomeCard: View {
    let download: ParakeetUltraDownload
    /// Opens Settings › Dictation, where Model is.
    let open: () -> Void
    /// Read again after the ✕; the flag itself is in the App Group.
    @State private var dismissals = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let pendingKey = "home.multilingualModelCard.pending"

    /// A download finished and the card wasn't put away since.
    static func isPending(_ defaults: UserDefaults? = KeyboardBridge.sharedDefaults) -> Bool {
        defaults?.bool(forKey: pendingKey) ?? false
    }

    /// The download finished: Home says so until the ✕, again after a later download.
    static func noteDownloaded(_ defaults: UserDefaults? = KeyboardBridge.sharedDefaults) {
        defaults?.set(true, forKey: pendingKey)
    }

    static func dismiss(_ defaults: UserDefaults? = KeyboardBridge.sharedDefaults) {
        defaults?.set(false, forKey: pendingKey)
    }

    /// Only for the model that is picked and on the iPhone, and never beside the download's own
    /// line (downloading, getting ready, a failure, waiting for Wi-Fi), which says more.
    static func shows(pending: Bool, picked: Bool, fits: Bool, downloaded: Bool, busy: Bool) -> Bool {
        pending && picked && fits && downloaded && !busy
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 2)) { _ in
            let _ = dismissals
            if Self.shows(
                pending: Self.isPending(),
                picked: MultilingualParakeetSettings().isEnabled,
                fits: MultilingualParakeetSettings.fits(),
                downloaded: ParakeetUltraModel.isDownloaded(),
                busy: download.status != nil
            ) {
                card
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
            }
        }
        .animation(HexMotion.settleAnimation(reduceMotion: reduceMotion), value: dismissals)
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "checkmark.circle")
                    .font(.body)
                    .foregroundStyle(HexTheme.textMuted)
                    .padding(.top, 1)
                Text("Multilingual speech model")
                    .font(.callout.weight(.medium))
                    .foregroundStyle(HexTheme.textBase)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 1)
                Spacer(minLength: 4)
                Button {
                    Self.dismiss()
                    dismissals += 1
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(HexTheme.textMuted)
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Dismiss")
                .accessibilityIdentifier("multilingual-model-card-dismiss")
            }
            KeyboardParakeetStatus(download: KeyboardParakeetDownload.shared, framed: false, multilingual: true)
                .padding(.leading, 30)
        }
        .padding(14)
        .background(
            Color.white.opacity(0.055),
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .onTapGesture(perform: open)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: Text("Dictation"), open)
        .accessibilityIdentifier("multilingual-model-card")
    }
}
