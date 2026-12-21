import Foundation

/// ElevenLabs' Scribe v3 for a finished recording: one upload, one transcript back
/// (`POST /v1/speech-to-text`, https://elevenlabs.io/docs/api-reference/speech-to-text/convert).
/// What goes up is the recording, the languages to expect, the recognition hints as keyterms
/// and whether to leave out filler words. Nothing else about the dictation, the field or the
/// iPhone. Measured against the service (`ios/docs/verification.md`, Remote transcription):
/// - `secondary_language_codes` without `language_code` is refused, so the first language is
///   always sent as `language_code`.
/// - The answer's `language_code` repeats the one sent, whatever was spoken, so the language
///   of the transcript is read from its words (`RemoteTranscriptionLanguages.identifier(of:)`).
/// - A word in another language than the sentence's comes back between quotation marks, and
///   no parameter turns that off, so the caller takes them off (`BorrowedWordQuotes`).
nonisolated enum ElevenLabsScribe {
    static let endpoint = URL(string: "https://api.elevenlabs.io/v1/speech-to-text")!
    static let model = "scribe_v3"
    /// Past 100 keyterms a request is billed for at least 20 seconds; dictation's hints stop
    /// at 100 already (`CustomVocabularySettings.maxTermCount`).
    static let maxKeyterms = 100
    static let maxKeytermLength = 50
    static let maxKeytermWords = 5
    /// Characters the service refuses in a keyterm.
    static let refusedKeytermCharacters = CharacterSet(charactersIn: "<>{}[]\\")

    struct Options: Equatable, Sendable {
        /// ISO 639 codes, the dictation's own language first.
        var languages: [String]
        var keyterms: [String] = []
        /// Leaves out filler words and false starts (`no_verbatim`).
        var dropsFillers = false
    }

    /// The recording as the request sends it; the service reads raw samples fastest.
    typealias Audio = RecordedAudio

    enum Failure: Error, Equatable {
        case refused(status: Int)
        case unreadableAnswer
    }

    static func audio(from file: Data, name: String) -> Audio {
        RecordedAudio(file, name: name)
    }

    /// The hints the service accepts as keyterms, in their order: at most 50 characters and
    /// five words each, without the characters it refuses, and no more than 100.
    static func keyterms(from hints: [String]) -> [String] {
        var seen = Set<String>()
        var terms: [String] = []
        for hint in hints {
            let term = hint.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            guard !term.isEmpty, term.count <= maxKeytermLength,
                  term.split(separator: " ").count <= maxKeytermWords,
                  term.rangeOfCharacter(from: refusedKeytermCharacters) == nil,
                  seen.insert(term.lowercased()).inserted else { continue }
            terms.append(term)
            if terms.count == maxKeyterms { break }
        }
        return terms
    }

    static func request(audio: Audio, options: Options, apiKey: String, boundary: String = UUID().uuidString) -> URLRequest {
        var form = MultipartForm(boundary: boundary, audioBytes: audio.count)
        form.add("model_id", model)
        if let first = options.languages.first {
            form.add("language_code", first)
            options.languages.dropFirst().forEach { form.add("secondary_language_codes", $0) }
        }
        // A dictation is one speaker's words: no "(laughter)", no speakers, no timings.
        form.add("tag_audio_events", "false")
        form.add("timestamps_granularity", "none")
        if options.dropsFillers { form.add("no_verbatim", "true") }
        keyterms(from: options.keyterms).forEach { form.add("keyterms", $0) }
        switch audio {
        case .pcm16kMono(let samples):
            form.add("file_format", "pcm_s16le_16")
            form.addFile("file", name: "audio.pcm", type: "application/octet-stream", data: samples)
        case .file(let data, let name):
            form.addFile("file", name: name, type: "application/octet-stream", data: data)
        }

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue(apiKey, forHTTPHeaderField: "xi-api-key")
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = form.finish()
        return request
    }

    /// The transcript in the service's answer, trimmed; empty when it heard no words.
    static func text(status: Int, body: Data) throws -> String {
        guard (200..<300).contains(status) else { throw Failure.refused(status: status) }
        struct Answer: Decodable { let text: String }
        guard let answer = try? JSONDecoder().decode(Answer.self, from: body) else { throw Failure.unreadableAnswer }
        return answer.text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
