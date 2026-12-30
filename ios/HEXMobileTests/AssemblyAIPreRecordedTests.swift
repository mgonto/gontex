import XCTest
@testable import HEX

/// Remote transcription with AssemblyAI's STT-3.7 picked: the three requests its
/// pre-recorded API takes, the key it shares with the company's Sync model, and the hints
/// both are spared. `AssemblyAISyncTests` covers the Sync model, `RemoteTranscriptionTests`
/// the switch, the menu and the fallbacks every service shares.
@MainActor
final class AssemblyAIPreRecordedTests: XCTestCase {
    private final class MemoryKeys: RemoteTranscriptionKeyStoring, @unchecked Sendable {
        var keys: [RemoteTranscriptionVendor: String] = [:]

        func key(for vendor: RemoteTranscriptionVendor) -> String? { keys[vendor] }

        func setKey(_ key: String?, for vendor: RemoteTranscriptionVendor) throws {
            keys[vendor] = (key?.isEmpty ?? true) ? nil : key
        }
    }

    /// The service's three addresses, answering as it does. The transcript is deleted from
    /// another task, so what was seen is kept behind a lock.
    private final class Service: @unchecked Sendable {
        private let lock = NSLock()
        private var seen: [URLRequest] = []
        private var asked = 0
        var upload: Result<(Int, String), Error> = .success((200, #"{"upload_url":"https://cdn.assemblyai.com/upload/abc"}"#))
        var queue = (200, #"{"id":"t-1","status":"queued"}"#)
        /// One answer a question; the last is given again to every later one.
        var progress = [
            (200, #"{"id":"t-1","status":"processing","text":null}"#),
            (200, #"{"id":"t-1","status":"completed","text":" Hola, ¿cómo andás? Mañana nos vemos. "}"#),
        ]

        var requests: [URLRequest] { lock.withLock { seen } }

        /// What was asked of the service, in order: `POST upload`, `GET transcript/t-1`.
        var calls: [String] {
            requests.map { "\($0.httpMethod ?? "GET") \($0.url!.path.replacingOccurrences(of: "/v2/", with: ""))" }
        }

        var transport: RemoteTranscription.Transport {
            { [self] request in
                let (status, body): (Int, String) = try lock.withLock {
                    seen.append(request)
                    switch (request.httpMethod ?? "GET", request.url!.lastPathComponent) {
                    case ("POST", "upload"): return try upload.get()
                    case ("POST", "transcript"): return queue
                    case ("DELETE", _): return (200, "{}")
                    default:
                        defer { asked += 1 }
                        return progress[min(asked, progress.count - 1)]
                    }
                }
                let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
                return (Data(body.utf8), response)
            }
        }
    }

    private var suiteName: String!
    private var defaults: UserDefaults!
    private var keys: MemoryKeys!
    private var recording: URL!

    /// STT-3.7 picked and AssemblyAI's key saved: every test starts sending.
    override func setUp() async throws {
        suiteName = "AssemblyAIPreRecordedTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
        keys = MemoryKeys()
        recording = FileManager.default.temporaryDirectory.appendingPathComponent("\(suiteName!).wav")
        try WAVFile.wrapping(pcm16kMono: Data(count: 3_200)).write(to: recording)
        settings.isPicked = true
        settings.vendor = .assemblyAISTT37
        try settings.saveKey("key-1")
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suiteName)
        try? FileManager.default.removeItem(at: recording)
    }

    private var settings: RemoteTranscriptionSettings {
        RemoteTranscriptionSettings(defaults: defaults, keys: keys)
    }

    private let spanishFirst = RemoteTranscriptionLanguages(identifiers: ["es-AR", "en-US"])
    private let englishFirst = RemoteTranscriptionLanguages(identifiers: ["en-US", "es-AR"])

    private func json(_ request: URLRequest) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: request.httpBody ?? Data()) as? [String: Any])
    }

    private func transcribe(_ service: Service, hints: [String] = [], dropsFillers: Bool = false) async throws -> RemoteTranscription.Heard {
        try await RemoteTranscription.transcribe(
            recording,
            plan: RemoteTranscriptionPlan(vendor: .assemblyAISTT37, apiKey: "key-1"),
            languages: spanishFirst,
            hints: hints,
            dropsFillers: dropsFillers,
            audioSeconds: 1,
            pollInterval: 0.01,
            transport: service.transport
        )
    }

    // MARK: - The model in Settings

    func testItIsListedLastAndUsesTheKeyAssemblyAIsOtherModelSaved() throws {
        let vendor = RemoteTranscriptionVendor.assemblyAISTT37
        XCTAssertEqual(RemoteTranscriptionVendor.allCases.last, vendor)
        XCTAssertEqual(vendor.rawValue, "assemblyai.stt-3-7")
        XCTAssertEqual(vendor.displayName, "AssemblyAI STT-3.7")
        XCTAssertEqual(vendor.company, "AssemblyAI")
        XCTAssertEqual(TranscriptionChoice.remote(vendor).label, "Remote · STT-3.7")
        XCTAssertEqual(TranscriptionChoice.options(modelsFit: true).last, .remote(vendor))

        // One key a company: the one saved with this model picked is the Sync model's too,
        // and it is kept where a build with only that model saved it.
        XCTAssertEqual(vendor.keyHolder, .assemblyAIUniversal36Pro)
        XCTAssertEqual(RemoteTranscriptionVendor.elevenLabsScribeV3.keyHolder, .elevenLabsScribeV3)
        XCTAssertEqual(keys.keys, [.assemblyAIUniversal36Pro: "key-1"])
        XCTAssertEqual(settings.active, RemoteTranscriptionPlan(vendor: vendor, apiKey: "key-1"))
        settings.vendor = .assemblyAIUniversal36Pro
        XCTAssertEqual(settings.active, RemoteTranscriptionPlan(vendor: .assemblyAIUniversal36Pro, apiKey: "key-1"))
        settings.vendor = .elevenLabsScribeV3
        XCTAssertFalse(settings.hasKey)

        // And removing it under one model removes it for both.
        settings.vendor = vendor
        try settings.removeKey()
        XCTAssertFalse(settings.hasKey)
        settings.vendor = .assemblyAIUniversal36Pro
        XCTAssertNil(settings.active)
    }

    // MARK: - What goes to the service

    func testADictationIsUploadedQueuedAskedAfterAndThenDeleted() async throws {
        let service = Service()
        let heard = try await transcribe(service, hints: ["brindlewick", "Río de la Plata"])
        XCTAssertEqual(heard.text, "Hola, ¿cómo andás? Mañana nos vemos.")
        XCTAssertEqual(heard.language, "es-AR")
        XCTAssertEqual(heard.vendor, .assemblyAISTT37)

        // The transcript is deleted from the account without the dictation waiting for it.
        for _ in 0..<200 where service.calls.count < 5 { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(service.calls, ["POST upload", "POST transcript", "GET transcript/t-1", "GET transcript/t-1", "DELETE transcript/t-1"])
        for request in service.requests {
            XCTAssertEqual(request.url?.host, "api.assemblyai.com")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "key-1")
        }

        // The recording goes up as a file with a header of Hex's own writing.
        let upload = try XCTUnwrap(service.requests.first)
        let file = try XCTUnwrap(upload.httpBody)
        XCTAssertEqual(file.count, 44 + 3_200)
        XCTAssertEqual(WAVFile.pcm16kMono(in: file), Data(count: 3_200))
        XCTAssertEqual(upload.value(forHTTPHeaderField: "Content-Type"), "application/octet-stream")

        // Then the model, the languages, the hints, and every word as it was said.
        let job = try json(service.requests[1])
        XCTAssertEqual(job["audio_url"] as? String, "https://cdn.assemblyai.com/upload/abc")
        XCTAssertEqual(job["speech_models"] as? [String], ["assemblyai-stt-3-7"])
        XCTAssertEqual(job["language_codes"] as? [String], ["es", "en"])
        XCTAssertNil(job["language_detection"])
        XCTAssertEqual(job["keyterms_prompt"] as? [String], ["brindlewick", "Río de la Plata"])
        XCTAssertEqual(job["disfluencies"] as? Bool, true)
        XCTAssertEqual(Set(job.keys), ["audio_url", "speech_models", "language_codes", "keyterms_prompt", "disfluencies"])
    }

    func testFillersAreLeftOutWhereCleanUpWhatISayWouldAndNoLanguageMeansTheServiceFindsIt() async throws {
        let service = Service()
        _ = try await transcribe(service, dropsFillers: true)
        let job = try json(service.requests[1])
        XCTAssertEqual(job["disfluencies"] as? Bool, false)
        XCTAssertNil(job["keyterms_prompt"], "no hints are no keyterms")

        let open = AssemblyAIPreRecorded.submit(
            audioURL: "https://cdn.assemblyai.com/upload/abc",
            options: AssemblyAIPreRecorded.Options(languages: []),
            apiKey: "key-1"
        )
        XCTAssertEqual(try json(open)["language_detection"] as? Bool, true)
        XCTAssertNil(try json(open)["language_codes"])
    }

    func testADictationInALanguageTheModelDoesntReadIsTheIPhones() async throws {
        let service = Service()
        let polish = RemoteTranscriptionLanguages(identifiers: ["pl-PL", "en-US"])
        let heard = try await RemoteTranscription.attempt(
            recording, hints: [], audioSeconds: 1, languages: polish, settings: settings, transport: service.transport
        )
        XCTAssertNil(heard)
        XCTAssertTrue(service.requests.isEmpty)
        XCTAssertNil(settings.lastProblem)
    }

    func testKeytermsKeepToTheServicesLimits() {
        XCTAssertEqual(
            AssemblyAIPreRecorded.keyterms(from: ["brindlewick", "  Río   de la\tPlata ", "Brindlewick", "", "one two three four five six seven"]),
            ["brindlewick", "Río de la Plata"]
        )
        let many = (0..<600).map { "term\($0) again" }
        XCTAssertEqual(AssemblyAIPreRecorded.keyterms(from: many).count, 500, "a thousand words in all")
    }

    /// AssemblyAI says common words among its keyterms make it correct what was right, so
    /// the ordinary words Hex learned from typing stay on the iPhone, for both models.
    func testOrdinaryWordsAreNoHintsForAssemblyAI() async throws {
        let words = LanguageWords(
            has: { _ in true },
            cost: { word, language in
                switch (word, language) {
                case ("meeting", "en"): 8.5
                case ("mañana", "es"): 7
                case ("zarzamora", "es"): 15
                case ("a", "es"): 4
                case ("ver", "es"): 6
                case ("claude", "en"): 11
                case ("lima", "en"): 12
                case ("lima", "es"): 10
                default: nil
                }
            },
            capitalShare: { word, language in language == "en" && ["claude", "lima"].contains(word) ? 99 : nil }
        )
        XCTAssertEqual(
            AssemblyAISync.uncommon(
                ["meeting", "mañana", "a ver", "mañana meeting", "zarzamora", "brindlewick", "Meeting", "a zarzamora", "gpt4", ""],
                languages: ["es", "en"],
                words: words
            ),
            // A rare word, a word of no list, a name, a phrase with either, and a term with
            // a digit stay; a phrase of everyday words goes like the words do.
            ["zarzamora", "brindlewick", "Meeting", "a zarzamora", "gpt4", ""]
        )
        XCTAssertEqual(AssemblyAISync.uncommon(["meeting"], languages: ["es"], words: words), ["meeting"], "not a word of a language dictated in")
        // A usual word that is written with a capital is a name, in lower case too, unless
        // another of the languages has it as an ordinary word.
        XCTAssertEqual(AssemblyAISync.uncommon(["claude", "lima", "a claude"], languages: ["es", "en"], words: words), ["claude", "a claude"])

        // Both models are sent what is left, from the keyboard's own lists.
        let service = Service()
        _ = try await transcribe(service, hints: ["the", "brindlewick", "para", "deploy", "pull request", "GitHub", "quinoa"])
        XCTAssertEqual(try json(service.requests[1])["keyterms_prompt"] as? [String], ["brindlewick", "GitHub", "quinoa"])
    }

    // MARK: - When the service can't

    func testEveryFailureLeavesTheDictationToTheIPhoneAndSaysWhy() async throws {
        let service = Service()
        let attempt = {
            try await RemoteTranscription.attempt(
                self.recording, hints: [], audioSeconds: 1,
                languages: self.spanishFirst, settings: self.settings, transport: service.transport
            )
        }

        service.upload = .success((401, #"{"error":"Authentication error, API token missing/invalid"}"#))
        var heard = try await attempt()
        XCTAssertNil(heard)
        XCTAssertEqual(settings.lastProblem, .keyRefused)
        XCTAssertEqual(service.calls, ["POST upload"], "nothing is queued after an upload that was refused")

        service.upload = .failure(URLError(.notConnectedToInternet))
        heard = try await attempt()
        XCTAssertNil(heard)
        XCTAssertEqual(settings.lastProblem, .unreachable)

        service.upload = .success((200, #"{"upload_url":"https://cdn.assemblyai.com/upload/abc"}"#))
        service.queue = (400, #"{"error":"speech_models is invalid"}"#)
        heard = try await attempt()
        XCTAssertNil(heard)
        XCTAssertEqual(settings.lastProblem, .refused)

        // The service took the recording and then couldn't transcribe it.
        service.queue = (200, #"{"id":"t-1","status":"queued"}"#)
        service.progress = [(200, #"{"id":"t-1","status":"error","error":"Audio file could not be decoded"}"#)]
        heard = try await attempt()
        XCTAssertNil(heard)
        XCTAssertEqual(settings.lastProblem, .refused)

        // A dictation that comes back clears it.
        service.progress = [(200, #"{"id":"t-1","status":"completed","text":"Listo."}"#)]
        heard = try await attempt()
        XCTAssertEqual(heard?.text, "Listo.")
        XCTAssertNil(settings.lastProblem)

        // No words heard: the iPhone's model says so in its own way, and that is no problem.
        service.progress = [(200, #"{"id":"t-1","status":"completed","text":""}"#)]
        heard = try await attempt()
        XCTAssertNil(heard)
        XCTAssertNil(settings.lastProblem)
    }

    func testATranscriptThatIsNeverDoneIsGivenUpOn() async throws {
        let service = Service()
        service.progress = [(200, #"{"id":"t-1","status":"processing"}"#)]
        let transport = service.transport
        do {
            _ = try await RemoteTranscription.withDeadline(0.2) {
                try await AssemblyAIPreRecorded.transcribe(
                    Data(count: 64), options: AssemblyAIPreRecorded.Options(languages: ["es"]), apiKey: "key-1",
                    pollInterval: 0.01, send: transport
                )
            }
            XCTFail("the deadline should have passed")
        } catch {
            XCTAssertEqual(error as? RemoteTranscription.Failure, .problem(.timedOut))
        }
        // What was queued is still taken out of the account.
        for _ in 0..<200 where !service.calls.contains("DELETE transcript/t-1") { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(service.calls.last, "DELETE transcript/t-1")
    }

    func testTheAnswersAreReadOrAFailure() throws {
        XCTAssertEqual(try AssemblyAIPreRecorded.uploaded(status: 200, body: Data(#"{"upload_url":"https://cdn/x"}"#.utf8)), "https://cdn/x")
        XCTAssertEqual(try AssemblyAIPreRecorded.queued(status: 200, body: Data(#"{"id":"t-9","status":"queued"}"#.utf8)), "t-9")
        XCTAssertEqual(try AssemblyAIPreRecorded.progress(status: 200, body: Data(#"{"status":"queued"}"#.utf8)), .waiting)
        XCTAssertEqual(try AssemblyAIPreRecorded.progress(status: 200, body: Data(#"{"status":"completed","text":" Hi. "}"#.utf8)), .done("Hi."))
        XCTAssertThrowsError(try AssemblyAIPreRecorded.progress(status: 200, body: Data(#"{"status":"error","error":"x"}"#.utf8))) {
            XCTAssertEqual($0 as? AssemblyAIPreRecorded.Failure, .failed)
        }
        XCTAssertThrowsError(try AssemblyAIPreRecorded.queued(status: 200, body: Data("<html>".utf8))) {
            XCTAssertEqual($0 as? AssemblyAIPreRecorded.Failure, .unreadableAnswer)
        }
        XCTAssertThrowsError(try AssemblyAIPreRecorded.uploaded(status: 429, body: Data())) {
            XCTAssertEqual($0 as? AssemblyAIPreRecorded.Failure, .refused(status: 429))
        }
        XCTAssertEqual(AssemblyAIPreRecorded.delete("t-9", apiKey: "k").httpMethod, "DELETE")
        XCTAssertEqual(AssemblyAIPreRecorded.delete("t-9", apiKey: "k").url?.absoluteString, "https://api.assemblyai.com/v2/transcript/t-9")
    }

    // MARK: - Live words

    func testTheWordsWhileRecordingNeverComeFromTheService() {
        XCTAssertNotNil(settings.active)
        XCTAssertNil(RemoteTranscription.liveSource(sampleRate: 48_000, settings: settings, languages: spanishFirst, log: { _ in }))
    }

    // MARK: - The real service (opt-in)

    /// With `ASSEMBLYAI_API_KEY` set (`TEST_RUNNER_ASSEMBLYAI_API_KEY` for xcodebuild), the
    /// bundled two-second recording goes through the real service's three steps and words
    /// come back. Without it, as in every ordinary run, nothing leaves the Mac.
    func testTheRealServiceTranscribesARecording() async throws {
        guard let key = ProcessInfo.processInfo.environment["ASSEMBLYAI_API_KEY"], !key.isEmpty else {
            throw XCTSkip("set TEST_RUNNER_ASSEMBLYAI_API_KEY to run against AssemblyAI")
        }
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "term-hex-1", withExtension: "wav"))
        let started = Date()
        let heard = try await RemoteTranscription.transcribe(
            url,
            plan: RemoteTranscriptionPlan(vendor: .assemblyAISTT37, apiKey: key),
            languages: englishFirst,
            hints: ["Hex"],
            dropsFillers: true,
            audioSeconds: 2
        )
        print(String(format: "GONTEX-REMOTE assemblyai stt-3-7 wrote \"%@\" in %.2f s", heard.text, Date().timeIntervalSince(started)))
        XCTAssertFalse(heard.text.isEmpty)
        XCTAssertEqual(heard.language, "en-US")
    }

    /// The real service's own answer to a key it doesn't know is what Labs calls a refused
    /// key. Opt-in with the test above, since it reaches the network too.
    func testTheRealServiceRefusesAKeyItDoesntKnow() async throws {
        guard ProcessInfo.processInfo.environment["ASSEMBLYAI_API_KEY"]?.isEmpty == false else {
            throw XCTSkip("set TEST_RUNNER_ASSEMBLYAI_API_KEY to run against AssemblyAI")
        }
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "term-hex-1", withExtension: "wav"))
        do {
            _ = try await RemoteTranscription.transcribe(
                url,
                plan: RemoteTranscriptionPlan(vendor: .assemblyAISTT37, apiKey: "not-a-key"),
                languages: englishFirst,
                hints: [],
                audioSeconds: 2
            )
            XCTFail("a key the service doesn't know should be refused")
        } catch {
            XCTAssertEqual(RemoteTranscription.problem(for: error), .keyRefused)
        }
    }
}
