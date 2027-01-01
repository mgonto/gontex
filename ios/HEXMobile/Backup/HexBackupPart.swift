import Foundation

extension HexBackup {
    /// What can be left out of an export or an import on its own. Every setting and every file
    /// Hex saves is in one of these, or in `notExported` with the reason: `HexBackupTests` reads
    /// the sources and fails on one that is in neither, so a new setting can't be forgotten.
    nonisolated enum Part: String, CaseIterable, Identifiable, Sendable {
        case keyboardSettings
        case dictationSettings
        case dictionary
        case learnedWords
        case wordUses
        case typingCorrections
        case dictationCorrections
        case tapMap
        case swipeMap
        case emoji
        case clipboard
        case apiKeys

        var id: String { rawValue }

        /// Text of yours that isn't about how you type, and keys: exported only when asked for.
        var isPrivate: Bool { self == .clipboard || self == .apiKeys }
    }
}

nonisolated extension HexBackup.Part {
    /// The settings this part carries, by their key in the App Group's defaults. The services'
    /// API keys are in the Keychain: their part names them by service.
    var keys: [String] {
        switch self {
        case .keyboardSettings:
            [
                "experiments.fullKeyboard", "experiments.spatialAutocorrect", "experiments.germanSpatialAutocorrect",
                "experiments.koreanKeyboard", "experiments.emoji", "experiments.emojiLettersUnderEmojiKey",
                "experiments.emojiFavourites", "experiments.emojiShortcodes", "experiments.keyboardThemes",
                "experiments.swipeTyping", "experiments.swipeMoreLanguages", "experiments.spanishWithVos",
                "experiments.deleteSlider", "experiments.swipeDeleteLetterByLetter", "experiments.twoThumbSelection",
                "experiments.trackpadHaptics", "experiments.coreHapticsKeyTicks",
                "experiments.hideWordSuggestions", "experiments.joinKeyboardWhenUnfolded",
                "experiments.dvorakPunctuation", "experiments.commaPeriodKeys", "experiments.noCommaKey",
                "experiments.barTools", "experiments.liveWords", "experiments.periodPunctuation",
                "experiments.holdSpaceDictates", "experiments.spaceSwipeDeletesWord",
                "experiments.rowOneNumbers", "experiments.quickAccents",
                "experiments.pullDownToUndoAutocorrect", "experiments.learnPerLanguage",
                "experiments.typingJournal",
                "settings.keyboardAutocorrect", "settings.keyboardAutoCapitalization",
                "settings.keyboardKeyPopups", "settings.keyboardAnimateSuggestions",
                "settings.keyboardHaptics", "settings.keyboardHapticStrength",
                "settings.keyboardSuggestSwearWords", "settings.keyboardEmojiSuggestions",
                "settings.keyboardTheme", "settings.keyboardHexKeyLeft", "settings.keyboardNumberRow",
                "settings.keyboardKeyFlicks", "settings.dictationBarAutoStart",
                "settings.keyboardLayout", "settings.keyboardLanguages",
                "settings.keyboardLanguages.current", "settings.keyboardLanguages.layouts",
                "settings.keyboardLanguages.switchDictation",
            ]
        case .dictationSettings:
            [
                "settings.dictationStyle", "settings.warmDuration",
                "settings.warmDuration.reviewedForKeyboardDictation",
                "settings.microphone", "settings.allowBluetoothMic",
                "settings.dictationLanguage", "settings.dictationLanguage.recent",
                "settings.dictationLanguage.removed",
                "settings.dictationLowercase", "settings.dictationEndWithPeriod",
                "settings.dictationFormatLists", "settings.dictationNumbersAsDigits",
                "settings.dictationSpokenPunctuation",
                "settings.liveDictationPreview", "settings.liveDictationTyping",
                "experiments.noOpeningMarks", "experiments.hinglish", "experiments.greeklish",
                "experiments.cleanupTagger", "experiments.appleIntelligenceCleanup",
                "experiments.cohereNano", "experiments.keyboardParakeet",
                "experiments.multilingualParakeet", "experiments.parakeetLiveWords",
                "experiments.showWhatGoesIn", "experiments.voiceIsolation", "experiments.whileDictating",
                "experiments.signature", "experiments.signatureText",
                "experiments.translateDictation", "experiments.translateDictation.target",
                "experiments.translateDictation.pastesTranslation",
                "experiments.remoteTranscription", "experiments.remoteTranscription.picked",
                "experiments.remoteTranscription.vendor",
            ]
        case .dictionary:
            ["experiments.customVocabulary", "customVocabulary.terms", "wordReplacements.entries"]
        case .learnedWords:
            [LearnedWordsStore.defaultsKey]
        case .dictationCorrections:
            ["typingJournal.disabledDictationFixes"]
        case .tapMap:
            ["adaptiveTouch.summary.taps", "adaptiveTouch.summary.active"]
        case .emoji:
            ["emoji.usage", "emoji.tones", "emoji.pins"]
        case .clipboard:
            // Its switch and how long it keeps clips go with the clips: turned off, the
            // keyboard deletes them, so another part must not carry the switch.
            ["experiments.clipboardHistory", "settings.clipboardHistoryRetention"]
        case .apiKeys:
            HexBackup.keyHolders.map(\.rawValue)
        case .typingCorrections, .swipeMap, .wordUses:
            []
        }
    }

    func owns(_ key: String) -> Bool {
        keys.contains(key) || (self == .learnedWords && LearnedWordsStore.isScopedKey(key))
    }

    /// The files this part carries, by name. The journal's is one file on the iPhone and only
    /// this part's share of it here (`TypingJournalSnapshot.only`).
    var files: [String] {
        switch self {
        case .typingCorrections, .dictationCorrections:
            [HexBackup.journalFile]
        case .tapMap:
            [HexBackup.journalFile] + HexBackup.places.map { AdaptiveTouch.fileName(for: $0) }
        case .swipeMap:
            HexBackup.places.map { SwipeMap.fileName(for: $0) }
        case .wordUses:
            [WordUseStore.fileName]
        case .clipboard:
            [HexBackup.clipsFile]
        case .keyboardSettings, .dictationSettings, .dictionary, .learnedWords, .emoji, .apiKeys:
            []
        }
    }
}

nonisolated extension HexBackup {
    static let journalFile = TypingJournal.fileName
    static let clipsFile = "clips.json"

    /// An iPhone's one screen, then a Duo's two.
    static let places: [TouchLearningPlace?] = [nil] + TouchLearningPlace.allCases

    /// The services an API key can be saved for: one for each company.
    static var keyHolders: [RemoteTranscriptionVendor] {
        RemoteTranscriptionVendor.allCases.filter { $0.keyHolder == $0 }
    }

    /// Saved by Hex and never in a file, with why. A name ending in "." stands for every key
    /// that starts with it.
    static let notExported: [(why: String, keys: [String])] = [
        ("Meetings has its own sync folder. Importing a keyboard or dictation backup must leave recording and sync choices alone.", [
            "experiments.meetings", "meetings.", "meeting.microphoneLeaseUntil",
        ]),
        ("Record typing logs has a consent screen of its own, which an import must not answer. Its recordings have Share all in Settings › Privacy.", [
            "experiments.typingLogs", "migrations.typingLogsOff.v1",
        ]),
        ("Downloads on this iPhone: which ones it has, and whether they may use mobile data.", [
            "model.installed", "settings.speechModel.mobileData",
            "experiments.cohereNano.mobileData", "experiments.cohereNano.removed",
            "experiments.cleanupTagger.cellular", "home.", "typingLM.loaded",
        ]),
        ("How a model last did on this iPhone.", [
            "cohereNano.compiledForSystem", "parakeet.compiledForSystem", "parakeetUltra.compiledForSystem",
            "simulator.",
            "experiments.cohereNano.keyboardNote", "experiments.cohereNano.keyboardState",
            "experiments.cohereNano.keyboardStateAt", "experiments.keyboardParakeet.",
            "experiments.smartContextAutocorrect.loading", "experiments.remoteTranscription.lastProblem",
            "experiments.translateDictation.lastFailure",
            "experiments.translateDictation.keyboardAutomaticLanguage",
            "settings.dictationLanguage.automatic", "settings.dictationLanguage.resolved",
            "settings.dictationLanguage.supported", "settings.dictationLanguage.speechModuleFailed",
            "settings.dictationLanguage.speechModuleStrikes", "settings.dictationLanguage.unavailable",
            "settings.dictationLanguage.unavailableStrikes", "settings.dictationLanguage.keyboardModelStrike",
            "settings.dictationLanguage.keyboardNeedsHex", "settings.dictationLanguage.keyboardNeedsHex.unavailable",
        ]),
        ("What the keyboard and Hex tell each other while they run.", [
            "liveDictation.leftover", "keyboard.command", "keyboard.snapshot", "keyboard.fullAccessOn", "keyboard.fullAccessOff",
            "keyboard.fullAccessSeenAt", "keyboard.handedDictationToHex", "keyboard.handedDictationToHexAt",
            "keyboard.heldDictation", "keyboard.hiddenAt", "keyboard.shownAt", "keyboard.interruptedRecording",
            "keyboard.lastEmptyDictationAt", "keyboard.lastInsertedResultID", "keyboard.switch.",
            "keyboard.webCaptureAvailable", "keyboard.webCaptureCheckedOn", "keyboard.clipboard.",
            "keyboard.clipboardHistory.",
        ]),
        ("When something was last erased, edited or imported here.", [
            "typingJournal.erasedAt", "typingJournal.editedAt", "adaptiveTouch.resetAt", "hexWords.undo",
            ImportStamp.prefix,
        ]),
        ("What this iPhone has been shown already.", [
            "onboarding.completed", "onboarding.page", "whatsNew.seen", "reviewPrompt.lastPromptedVersion",
            "feedback.installID", "successful_dictation_count",
        ]),
    ]
}
