import Foundation

/// AssemblyAI's Sync API for a finished recording: one upload, one transcript back, from its
/// Universal-3.6 Pro model (`POST /v1/transcribe`,
/// https://www.assemblyai.com/docs/api-reference/sync-api/transcribe). What goes up is the
/// recording, the languages to expect and the recognition hints as keyterms. Nothing else
/// about the dictation, the field or the iPhone. This is the service's speech model alone,
/// not its Dictation API: the rewriting that one adds is Hex's own clean-up's work here.
/// The service has no streaming half in Hex, so the words shown while the keyboard records
/// stay the iPhone's (`RemoteTranscription.liveSource`).
nonisolated enum AssemblyAISync {
    static let endpoint = URL(string: "https://sync.assemblyai.com/v1/transcribe")!
    /// Named in `X-AAI-Model` on every request: the service routes by it and refuses a
    /// request without it.
    static let model = "universal-3-6-pro"
    static let maxKeyterms = 100
    /// All the keyterms together; past either limit the service refuses the request.
    static let maxKeytermBytes = 8_000

    /// The languages the model reads, as the service names them. Any other code in
    /// `language_codes` is refused with a 400, so only these are ever sent.
    static let languages: Set<String> = [
        "en", "es", "de", "fr", "it", "pt", "tr", "nl", "sv", "no", "da", "fi", "hi", "vi", "ar", "he", "ja",
        "ur", "zh", "ko", "ca", "gl", "ru", "ro", "et", "fa", "yue", "af", "mr", "zu", "xh", "nn",
    ]
    /// A language iOS names otherwise than the service does: Norwegian Bokmål is its `no`.
    static let languageAliases = ["nb": "no"]

    struct Options: Equatable, Sendable {
        /// The service's own codes (`languageCodes`), the dictation's language first.
        var languages: [String]
        var keyterms: [String] = []
    }

    enum Failure: Error, Equatable {
        case refused(status: Int)
        case unreadableAnswer
    }

    /// What the service is told to expect for a dictation in `codes` (ISO 639, its own
    /// language first): each language the model reads, in their order. Nil when it doesn't
    /// read the dictation's own language, which is then the iPhone's to transcribe.
    static func languageCodes(from codes: [String]) -> [String]? {
        let named = codes.map { languageAliases[$0] ?? $0 }
        if let own = named.first, !languages.contains(own) { return nil }
        var seen = Set<String>()
        return named.filter { languages.contains($0) && seen.insert($0).inserted }
    }

    /// The hints the service accepts as keyterms, in their order: no more than 100, and no
    /// more than 8,000 bytes between them.
    static func keyterms(from hints: [String]) -> [String] {
        var seen = Set<String>()
        var terms: [String] = []
        var bytes = 0
        for hint in hints {
            let term = hint.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            guard !term.isEmpty, bytes + term.utf8.count <= maxKeytermBytes,
                  seen.insert(term.lowercased()).inserted else { continue }
            terms.append(term)
            bytes += term.utf8.count
            if terms.count == maxKeyterms { break }
        }
        return terms
    }

    /// How usual a word has to be to be left out of the hints, as `LanguageWords.cost` (-ln
    /// of its share of a language's text): about two in a million words, or more. By the
    /// keyboard's lists that leaves out "meeting", "deploy", "github" and "dale", and keeps
    /// "quinoa", "laburo" and every word the lists don't have.
    static let commonWordCost = 13.0

    /// The hints without the ordinary ones among them: a hint all in lower case whose every
    /// word one of the dictation's languages uses often. The service asks for the names and
    /// terms it might mishear, and says that common words among its keyterms make it
    /// correct what was right and write words nobody said. For both of the company's models.
    /// A word the languages write with a capital anyway is a name, however usual and
    /// however you wrote it (`DictationLearningRule.isName`): it stays, so a name you
    /// corrected a dictation to in lower case still reaches the service.
    static func uncommon(_ hints: [String], languages: [String], words: LanguageWords = .bundled) -> [String] {
        hints.filter { hint in
            let parts = hint.split(whereSeparator: \.isWhitespace)
            guard !parts.isEmpty, hint == hint.lowercased() else { return true }
            return !parts.allSatisfy { part in
                languages.contains { (words.cost(String(part), $0) ?? .infinity) < commonWordCost }
                    && !DictationLearningRule.isName(String(part), languages: languages, words: words)
            }
        }
    }

    /// The request's `config` part. A field left nil isn't sent.
    private struct Config: Encodable {
        var sample_rate: Int?
        var channels: Int?
        var language_codes: [String]?
        var keyterms_prompt: [String]?
    }

    static func request(audio: RecordedAudio, options: Options, apiKey: String, boundary: String = UUID().uuidString) -> URLRequest {
        let keyterms = keyterms(from: options.keyterms)
        var config = Config(
            language_codes: options.languages.isEmpty ? nil : options.languages,
            keyterms_prompt: keyterms.isEmpty ? nil : keyterms
        )
        // Raw samples carry no header, so the service is told what they are.
        if case .pcm16kMono = audio {
            config.sample_rate = 16_000
            config.channels = 1
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let json = (try? encoder.encode(config)).map { String(decoding: $0, as: UTF8.self) } ?? "{}"

        var form = MultipartForm(boundary: boundary, audioBytes: audio.count)
        // The settings go ahead of the audio: the service starts on the audio as it arrives.
        form.add("config", json, type: "application/json")
        switch audio {
        case .pcm16kMono(let samples):
            form.addFile("audio", name: "audio.pcm", type: "audio/pcm", data: samples)
        case .file(let data, let name):
            form.addFile("audio", name: name, type: contentType(named: name), data: data)
        }

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue(apiKey, forHTTPHeaderField: "Authorization")
        request.setValue(model, forHTTPHeaderField: "X-AAI-Model")
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.httpBody = form.finish()
        return request
    }

    /// What the service is told a file is, by its name: it reads a compressed file's own
    /// parameters, but refuses one sent as another kind.
    static func contentType(named name: String) -> String {
        switch (name as NSString).pathExtension.lowercased() {
        case "m4a", "mp4": "audio/mp4"
        case "mp3": "audio/mpeg"
        case "aac": "audio/aac"
        case "ogg", "opus": "audio/ogg"
        case "flac": "audio/flac"
        case "webm": "audio/webm"
        default: "audio/wav"
        }
    }

    /// The transcript in the service's answer, trimmed; empty when it heard no words.
    static func text(status: Int, body: Data) throws -> String {
        guard (200..<300).contains(status) else { throw Failure.refused(status: status) }
        struct Answer: Decodable { let text: String }
        guard let answer = try? JSONDecoder().decode(Answer.self, from: body) else { throw Failure.unreadableAnswer }
        return answer.text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
