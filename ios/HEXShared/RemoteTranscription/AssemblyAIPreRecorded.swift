import Foundation

/// AssemblyAI's pre-recorded API for a finished recording, the only one that runs its newest
/// speech model, AssemblyAI-STT-3.7
/// (https://www.assemblyai.com/docs/pre-recorded-audio/select-the-speech-model). Unlike the
/// Sync API it is a queue, so a dictation is three steps: the recording is uploaded
/// (`POST /v2/upload`), a transcript is asked for (`POST /v2/transcript`), and it is asked
/// after until it is done (`GET /v2/transcript/{id}`). What goes up is the recording, the
/// languages to expect and the recognition hints, as for the Sync API. The service keeps a
/// transcript in the account until it is deleted, so Hex deletes it once it has read it.
nonisolated enum AssemblyAIPreRecorded {
    static let base = URL(string: "https://api.assemblyai.com/v2")!
    static let model = "assemblyai-stt-3-7"
    /// The service's limits for keyterms: six words a phrase, a thousand words between them.
    static let maxKeytermWords = 6
    static let maxKeytermWordsInAll = 1_000
    /// How long is waited between two questions after a transcript: a short recording's is
    /// done within a few of them.
    static let pollInterval = 0.3

    struct Options: Equatable, Sendable {
        /// The service's own codes (`AssemblyAISync.languageCodes`), the dictation's first.
        var languages: [String]
        var keyterms: [String] = []
        /// Leave out filler words, repetitions and false starts.
        var dropsFillers = false
    }

    enum Failure: Error, Equatable {
        case refused(status: Int)
        case unreadableAnswer
        /// The service took the recording and then said it couldn't transcribe it.
        case failed
    }

    /// Where a transcript stands when asked after.
    enum Progress: Equatable {
        case waiting
        case done(String)
    }

    /// The hints the service accepts as keyterms, in their order: phrases of six words at
    /// most, a thousand words in all.
    static func keyterms(from hints: [String]) -> [String] {
        var seen = Set<String>()
        var terms: [String] = []
        var words = 0
        for hint in hints {
            let parts = hint.split(whereSeparator: \.isWhitespace)
            guard !parts.isEmpty, parts.count <= maxKeytermWords, words + parts.count <= maxKeytermWordsInAll else { continue }
            let term = parts.joined(separator: " ")
            guard seen.insert(term.lowercased()).inserted else { continue }
            terms.append(term)
            words += parts.count
        }
        return terms
    }

    /// The recording going up, as the bytes of the file.
    static func upload(_ file: Data, apiKey: String) -> URLRequest {
        var request = URLRequest(url: base.appendingPathComponent("upload"))
        request.httpMethod = "POST"
        request.setValue(apiKey, forHTTPHeaderField: "Authorization")
        request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        request.httpBody = file
        return request
    }

    /// Where the service put the uploaded recording.
    static func uploaded(status: Int, body: Data) throws -> String {
        struct Answer: Decodable { let upload_url: String }
        return try decode(Answer.self, status: status, body: body).upload_url
    }

    /// The transcript's request. A field left nil isn't sent.
    private struct Job: Encodable {
        var audio_url: String
        var speech_models: [String]
        var language_codes: [String]?
        var language_detection: Bool?
        var keyterms_prompt: [String]?
        var disfluencies: Bool
    }

    static func submit(audioURL: String, options: Options, apiKey: String) -> URLRequest {
        let keyterms = keyterms(from: options.keyterms)
        let job = Job(
            audio_url: audioURL,
            speech_models: [model],
            language_codes: options.languages.isEmpty ? nil : options.languages,
            // With no language named the service would take the recording for English.
            language_detection: options.languages.isEmpty ? true : nil,
            keyterms_prompt: keyterms.isEmpty ? nil : keyterms,
            // This model writes every "um", repetition and false start unless told not to.
            disfluencies: !options.dropsFillers
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        var request = URLRequest(url: base.appendingPathComponent("transcript"))
        request.httpMethod = "POST"
        request.setValue(apiKey, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? encoder.encode(job)
        return request
    }

    /// The name the service gave the transcript it queued.
    static func queued(status: Int, body: Data) throws -> String {
        struct Answer: Decodable { let id: String }
        return try decode(Answer.self, status: status, body: body).id
    }

    static func ask(after id: String, apiKey: String) -> URLRequest {
        var request = URLRequest(url: base.appendingPathComponent("transcript").appendingPathComponent(id))
        request.setValue(apiKey, forHTTPHeaderField: "Authorization")
        return request
    }

    /// Takes the transcript out of the account; the service deletes the uploaded recording
    /// with it.
    static func delete(_ id: String, apiKey: String) -> URLRequest {
        var request = ask(after: id, apiKey: apiKey)
        request.httpMethod = "DELETE"
        return request
    }

    static func progress(status: Int, body: Data) throws -> Progress {
        struct Answer: Decodable {
            let status: String
            let text: String?
        }
        let answer = try decode(Answer.self, status: status, body: body)
        switch answer.status {
        case "queued", "processing":
            return .waiting
        case "completed":
            return .done((answer.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines))
        default:
            throw Failure.failed
        }
    }

    /// The three steps in turn, each sent with `send`; the transcript is deleted from the
    /// account once read, without the dictation waiting for that. The caller sets the
    /// deadline: a cancelled task stops between any two steps.
    static func transcribe(
        _ file: Data,
        options: Options,
        apiKey: String,
        pollInterval: Double = AssemblyAIPreRecorded.pollInterval,
        send: @escaping RemoteTranscription.Transport
    ) async throws -> String {
        let (uploadBody, uploadResponse) = try await send(upload(file, apiKey: apiKey))
        let audioURL = try uploaded(status: Self.status(uploadResponse), body: uploadBody)
        let (jobBody, jobResponse) = try await send(submit(audioURL: audioURL, options: options, apiKey: apiKey))
        let id = try queued(status: Self.status(jobResponse), body: jobBody)
        defer {
            let forget = delete(id, apiKey: apiKey)
            Task.detached { _ = try? await send(forget) }
        }
        while true {
            try await Task.sleep(for: .seconds(pollInterval))
            let (body, response) = try await send(ask(after: id, apiKey: apiKey))
            if case .done(let text) = try progress(status: Self.status(response), body: body) { return text }
        }
    }

    private static func status(_ response: URLResponse) -> Int {
        (response as? HTTPURLResponse)?.statusCode ?? 0
    }

    private static func decode<Answer: Decodable>(_ type: Answer.Type, status: Int, body: Data) throws -> Answer {
        guard (200..<300).contains(status) else { throw Failure.refused(status: status) }
        guard let answer = try? JSONDecoder().decode(type, from: body) else { throw Failure.unreadableAnswer }
        return answer
    }
}
