import Foundation

/// A speech service outside the iPhone that Remote transcription can send a dictation's audio
/// to, each company with a key of its own (`keyHolder`). A new one is a case here, its
/// client, and its line in `RemoteTranscription.transcribe` and
/// `RemoteTranscription.liveSource`. The first is the one picked until another is, so a new
/// one goes last.
nonisolated enum RemoteTranscriptionVendor: String, CaseIterable, Sendable {
    /// ElevenLabs' Scribe v3 for the recording (`ElevenLabsScribe`) and Scribe v3 Live for the
    /// words shown while it records (`ElevenLabsScribeLive`).
    case elevenLabsScribeV3 = "elevenlabs.scribe-v3"
    /// AssemblyAI's Universal-3.6 Pro through its Sync API, for the recording
    /// (`AssemblyAISync`). The words shown while it records stay the iPhone's.
    case assemblyAIUniversal36Pro = "assemblyai.universal-3-6-pro"
    /// AssemblyAI-STT-3.7, the company's newest speech model, which only its pre-recorded
    /// API runs: the recording is uploaded, queued and asked after (`AssemblyAIPreRecorded`),
    /// so it answers later than the Sync API does.
    case assemblyAISTT37 = "assemblyai.stt-3-7"

    /// The service's own name, the same in every language.
    var displayName: String {
        switch self {
        case .elevenLabsScribeV3: "ElevenLabs Scribe v3"
        case .assemblyAIUniversal36Pro: "AssemblyAI Universal-3.6 Pro"
        case .assemblyAISTT37: "AssemblyAI STT-3.7"
        }
    }

    /// The model without its maker, for Settings › Dictation › Model's menu ("Remote ·
    /// Scribe v3"): the line under the menu names the company.
    var modelName: String {
        switch self {
        case .elevenLabsScribeV3: "Scribe v3"
        case .assemblyAIUniversal36Pro: "Universal-3.6 Pro"
        case .assemblyAISTT37: "STT-3.7"
        }
    }

    /// Who receives the audio, for the lines that say where a dictation goes.
    var company: String {
        switch self {
        case .elevenLabsScribeV3: "ElevenLabs"
        case .assemblyAIUniversal36Pro, .assemblyAISTT37: "AssemblyAI"
        }
    }

    /// The service whose key this one uses: a company's models share the one key its
    /// account gives, so a key saved for one of them is the other's too.
    var keyHolder: RemoteTranscriptionVendor {
        switch self {
        case .elevenLabsScribeV3: .elevenLabsScribeV3
        case .assemblyAIUniversal36Pro, .assemblyAISTT37: .assemblyAIUniversal36Pro
        }
    }
}

/// Remote transcription, in the shared App Group so in-keyboard dictation reads it too.
/// Settings › Dictation › Model always lists the services beside the models on the iPhone.
/// While one is picked there (`isPicked`) and it has an API key
/// (`RemoteTranscriptionKeyStoring`), a dictation's recording goes to that service instead of
/// the speech model on the iPhone, which still transcribes whenever the service can't be
/// reached, refuses the key or takes too long. With a model on the iPhone picked, as it is
/// until someone picks a service, or without a key, nothing leaves the iPhone.
nonisolated struct RemoteTranscriptionSettings: Sendable {
    /// The Labs switch that had to be on before the menu listed the services. It is gone; what
    /// it was left at still says whether someone who has a key meant to send (`isPicked`).
    static let formerSwitchKey = "experiments.remoteTranscription"
    static let pickedKey = "experiments.remoteTranscription.picked"
    static let vendorKey = "experiments.remoteTranscription.vendor"
    static let problemKey = "experiments.remoteTranscription.lastProblem"

    /// `UserDefaults` is safe to use from any thread, though it doesn't say so.
    private nonisolated(unsafe) let defaults: UserDefaults?
    private let keys: RemoteTranscriptionKeyStoring

    init(
        defaults: UserDefaults? = KeyboardBridge.sharedDefaults,
        keys: RemoteTranscriptionKeyStoring = RemoteTranscriptionKeychain()
    ) {
        self.defaults = defaults
        self.keys = keys
    }

    /// Whether Settings › Dictation › Model has a service picked, rather than a model on the
    /// iPhone. False until one is picked there. An iPhone that had the Labs switch
    /// (`formerSwitchKey`) stays as it was: left on, it goes on sending unless a model on the
    /// iPhone was picked; left off, it sends nothing, whatever the row had picked before and
    /// even with a key still saved, until a service is picked again.
    var isPicked: Bool {
        get {
            guard let defaults, defaults.bool(forKey: Self.formerSwitchKey) else { return false }
            return defaults.object(forKey: Self.pickedKey) as? Bool ?? true
        }
        nonmutating set {
            defaults?.set(newValue, forKey: Self.pickedKey)
            if newValue { defaults?.set(true, forKey: Self.formerSwitchKey) }
        }
    }

    /// The service picked in Settings › Dictation › Model: the first one until
    /// another is picked, and again if the stored one is no longer offered. Picking another
    /// forgets the last dictation's problem, which was the other service's.
    var vendor: RemoteTranscriptionVendor {
        get {
            defaults?.string(forKey: Self.vendorKey).flatMap(RemoteTranscriptionVendor.init(rawValue:))
                ?? RemoteTranscriptionVendor.allCases[0]
        }
        nonmutating set {
            if newValue != vendor { note(nil) }
            defaults?.set(newValue.rawValue, forKey: Self.vendorKey)
        }
    }

    /// Whether the picked service has a key saved.
    var hasKey: Bool {
        keys.key(for: vendor.keyHolder) != nil
    }

    func saveKey(_ key: String) throws {
        try keys.setKey(key.trimmingCharacters(in: .whitespacesAndNewlines), for: vendor.keyHolder)
    }

    func removeKey() throws {
        try keys.setKey(nil, for: vendor.keyHolder)
    }

    /// The last dictation's problem with the service, nil once one came back from it.
    var lastProblem: RemoteTranscriptionProblem? {
        defaults?.string(forKey: Self.problemKey).flatMap(RemoteTranscriptionProblem.init(rawValue:))
    }

    func note(_ problem: RemoteTranscriptionProblem?) {
        if let problem {
            defaults?.set(problem.rawValue, forKey: Self.problemKey)
        } else if defaults?.object(forKey: Self.problemKey) != nil {
            defaults?.removeObject(forKey: Self.problemKey)
        }
    }

    /// The service and key a dictation goes to, or nil while Settings › Dictation › Model has a
    /// model on the iPhone picked, or the picked service has no key: the only place that
    /// decides whether audio leaves the iPhone.
    var active: RemoteTranscriptionPlan? {
        guard isPicked else { return nil }
        let vendor = vendor
        guard let key = keys.key(for: vendor.keyHolder), !key.isEmpty else { return nil }
        return RemoteTranscriptionPlan(vendor: vendor, apiKey: key)
    }
}

/// One dictation's service and key, read once when it starts.
nonisolated struct RemoteTranscriptionPlan: Equatable, Sendable {
    let vendor: RemoteTranscriptionVendor
    let apiKey: String
}
