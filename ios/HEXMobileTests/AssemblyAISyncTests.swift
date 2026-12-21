import XCTest
@testable import HEX

/// Labs › Remote transcription with AssemblyAI picked: what goes to its Sync API, which
/// dictations stay the iPhone's all the same, and that the words shown while the keyboard
/// records never come from it. `RemoteTranscriptionTests` covers the switch, the menu and
/// the fallbacks every service shares.
@MainActor
final class AssemblyAISyncTests: XCTestCase {
    private final class MemoryKeys: RemoteTranscriptionKeyStoring, @unchecked Sendable {
        var keys: [RemoteTranscriptionVendor: String] = [:]

        func key(for vendor: RemoteTranscriptionVendor) -> String? { keys[vendor] }

        func setKey(_ key: String?, for vendor: RemoteTranscriptionVendor) throws {
            keys[vendor] = (key?.isEmpty ?? true) ? nil : key
        }
    }

    /// What a transport saw and what it answers.
    private final class Service: @unchecked Sendable {
        var requests: [URLRequest] = []
        var answer: Result<(Int, String), Error> = .success((200, #"{"text":"Hola, ¿cómo andás? Mañana nos vemos en la oficina.","words":[],"confidence":0.93,"audio_duration_ms":100,"session_id":"s"}"#))

        var transport: RemoteTranscription.Transport {
            { [self] request in
                requests.append(request)
                let (status, body) = try answer.get()
                let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
                return (Data(body.utf8), response)
            }
        }
    }

    private final class Lines: @unchecked Sendable {
        var all: [String] = []
    }

    private var suiteName: String!
    private var defaults: UserDefaults!
    private var keys: MemoryKeys!
    private var recording: URL!

    /// The switch on, AssemblyAI picked and its key saved: every test starts sending.
    override func setUp() async throws {
        suiteName = "AssemblyAISyncTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
        keys = MemoryKeys()
        recording = FileManager.default.temporaryDirectory.appendingPathComponent("\(suiteName!).wav")
        try Self.wav(rate: 16_000, samples: 1_600).write(to: recording)
        settings.isEnabled = true
        settings.vendor = .assemblyAIUniversal36Pro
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

    /// A mono 16-bit RIFF/WAVE file of silence.
    private static func wav(rate: UInt32, samples: Int) -> Data {
        func le<T: FixedWidthInteger>(_ value: T) -> Data { withUnsafeBytes(of: value.littleEndian) { Data($0) } }
        var body = Data("WAVE".utf8)
        body += Data("fmt ".utf8) + le(UInt32(16)) + le(UInt16(1)) + le(UInt16(1)) + le(rate)
        body += le(rate * 2) + le(UInt16(2)) + le(UInt16(16))
        body += Data("data".utf8) + le(UInt32(samples * 2)) + Data(count: samples * 2)
        return Data("RIFF".utf8) + le(UInt32(body.count)) + body
    }

    private func form(_ request: URLRequest) -> String {
        String(decoding: request.httpBody ?? Data(), as: UTF8.self)
    }

    /// The JSON in a body's `config` part.
    private func config(in body: String) throws -> [String: Any] {
        let head = "name=\"config\"\r\nContent-Type: application/json\r\n\r\n"
        let start = try XCTUnwrap(body.range(of: head)).upperBound
        let end = try XCTUnwrap(body.range(of: "\r\n--", range: start..<body.endIndex)).lowerBound
        return try XCTUnwrap(JSONSerialization.jsonObject(with: Data(body[start..<end].utf8)) as? [String: Any])
    }

    // MARK: - The service in Settings

    func testItIsAServiceOfItsOwnWithItsOwnNameAndKey() throws {
        // The first service is the one picked until another is, so a stored pick stays right.
        XCTAssertEqual(RemoteTranscriptionVendor.allCases, [.elevenLabsScribeV3, .assemblyAIUniversal36Pro, .assemblyAISTT37])
        XCTAssertEqual(defaults.string(forKey: RemoteTranscriptionSettings.vendorKey), "assemblyai.universal-3-6-pro")
        let vendor = RemoteTranscriptionVendor.assemblyAIUniversal36Pro
        XCTAssertEqual(vendor.displayName, "AssemblyAI Universal-3.6 Pro")
        XCTAssertEqual(vendor.company, "AssemblyAI")
        XCTAssertEqual(TranscriptionChoice.remote(vendor).label, "Remote · Universal-3.6 Pro")
        XCTAssertEqual(
            TranscriptionChoice.options(modelsFit: true, remote: settings),
            [.local(.english), .local(.multilingual), .remote(.elevenLabsScribeV3), .remote(vendor), .remote(.assemblyAISTT37)]
        )
        XCTAssertEqual(TranscriptionChoice.current(modelsFit: true, localModel: .english, remote: settings), .remote(vendor))
        let plan = RemoteTranscriptionPlan(vendor: vendor, apiKey: "key-1")
        XCTAssertEqual(settings.active, plan)

        // The other service has no key of its own: picked in the menu, nothing is sent, and
        // this one picked back sends with the key it had.
        TranscriptionChoice.remote(.elevenLabsScribeV3).select(remote: settings) { _ in }
        XCTAssertFalse(settings.hasKey)
        XCTAssertNil(settings.active)
        TranscriptionChoice.remote(vendor).select(remote: settings) { _ in }
        XCTAssertEqual(settings.active, plan)
    }

    func testAProblemIsForgottenWhenAnotherServiceIsPicked() {
        settings.note(.keyRefused)
        settings.vendor = .assemblyAIUniversal36Pro
        XCTAssertEqual(settings.lastProblem, .keyRefused, "the same service picked again keeps it")
        settings.vendor = .elevenLabsScribeV3
        XCTAssertNil(settings.lastProblem, "it was the other service's")
    }

    // MARK: - What goes to the service

    func testTheRequestCarriesTheRecordingTheLanguagesAndTheHints() async throws {
        let service = Service()
        let heard = try await RemoteTranscription.attempt(
            recording, hints: ["brindlewick", "Río de la Plata"], dropsFillers: true, audioSeconds: 1,
            languages: self.englishFirst, settings: settings, transport: service.transport
        )

        let request = try XCTUnwrap(service.requests.first)
        XCTAssertEqual(request.url?.absoluteString, "https://sync.assemblyai.com/v1/transcribe")
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "key-1")
        XCTAssertEqual(request.value(forHTTPHeaderField: "X-AAI-Model"), "universal-3-6-pro")
        // The key is in a header, never in the address.
        XCTAssertFalse(request.url?.absoluteString.contains("key-1") ?? true)

        let body = form(request)
        let config = try config(in: body)
        // The dictation's own language, then the other keyboards'.
        XCTAssertEqual(config["language_codes"] as? [String], ["en", "es"])
        XCTAssertEqual(config["keyterms_prompt"] as? [String], ["brindlewick", "Río de la Plata"])
        // Hex's own 16 kHz recording goes as the raw samples, and the service is told so.
        XCTAssertEqual(config["sample_rate"] as? Int, 16_000)
        XCTAssertEqual(config["channels"] as? Int, 1)
        // Nothing else: the service has nothing to ask about filler words.
        XCTAssertEqual(config.count, 4)
        XCTAssertTrue(body.contains("name=\"audio\"; filename=\"audio.pcm\"\r\nContent-Type: audio/pcm\r\n\r\n"))
        XCTAssertFalse(body.contains("RIFF"))
        XCTAssertGreaterThan(request.httpBody?.count ?? 0, 3_200)
        // The settings are ahead of the audio.
        let configAt = try XCTUnwrap(body.range(of: "name=\"config\"")).lowerBound
        let audioAt = try XCTUnwrap(body.range(of: "name=\"audio\"")).lowerBound
        XCTAssertLessThan(configAt, audioAt)

        // The words were Spanish, though English was the dictation's language.
        XCTAssertEqual(heard?.language, "es-AR")
        XCTAssertEqual(heard?.text, "Hola, ¿cómo andás? Mañana nos vemos en la oficina.")
        XCTAssertEqual(heard?.vendor, .assemblyAIUniversal36Pro)
    }

    func testARecordingThatIsNotHexsOwnGoesUpAsTheFileItIs() throws {
        let other = Self.wav(rate: 48_000, samples: 100)
        let request = AssemblyAISync.request(
            audio: RecordedAudio(other, name: "a.wav"),
            options: AssemblyAISync.Options(languages: ["en"]),
            apiKey: "k",
            boundary: "b"
        )
        let body = form(request)
        XCTAssertTrue(body.contains("name=\"audio\"; filename=\"a.wav\"\r\nContent-Type: audio/wav\r\n\r\n"))
        XCTAssertTrue(body.contains("RIFF"))
        // A file says its own rate, and no hints are no keyterms.
        XCTAssertEqual(try config(in: body).keys.sorted(), ["language_codes"])
        XCTAssertTrue(body.hasSuffix("--b--\r\n"))
        XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "multipart/form-data; boundary=b")

        XCTAssertEqual(AssemblyAISync.contentType(named: "voice.M4A"), "audio/mp4")
        XCTAssertEqual(AssemblyAISync.contentType(named: "voice.mp3"), "audio/mpeg")
        XCTAssertEqual(AssemblyAISync.contentType(named: "voice"), "audio/wav")

        // With nothing to say about it, the settings part is still there, and empty.
        let bare = AssemblyAISync.request(
            audio: .file(other, name: "a.wav"), options: AssemblyAISync.Options(languages: []), apiKey: "k", boundary: "b"
        )
        XCTAssertTrue(form(bare).contains("name=\"config\"\r\nContent-Type: application/json\r\n\r\n{}\r\n"))
    }

    func testKeytermsStopAtTheServicesLimits() {
        XCTAssertEqual(
            AssemblyAISync.keyterms(from: ["brindlewick", "  Río   de la\tPlata ", "Brindlewick", "", "a<b"]),
            ["brindlewick", "Río de la Plata", "a<b"]
        )
        let many = (0..<150).map { "word\($0)" }
        XCTAssertEqual(AssemblyAISync.keyterms(from: many), Array(many.prefix(100)))
        // 8,000 bytes between them: the term that would pass it is left out, and a shorter
        // one after it still goes.
        let long = String(repeating: "a", count: 3_000)
        XCTAssertEqual(
            AssemblyAISync.keyterms(from: [long, long + "b", long + "c", "short"]),
            [long, long + "b", "short"]
        )
    }

    // MARK: - Languages

    func testOnlyTheLanguagesTheModelReadsAreSent() {
        XCTAssertEqual(AssemblyAISync.languageCodes(from: ["es", "en"]), ["es", "en"])
        // A keyboard in a language the model doesn't read is left out, not refused for.
        XCTAssertEqual(AssemblyAISync.languageCodes(from: ["en", "pl", "es"]), ["en", "es"])
        // Norwegian Bokmål is the service's `no`.
        XCTAssertEqual(AssemblyAISync.languageCodes(from: ["nb", "en", "no"]), ["no", "en"])
        XCTAssertEqual(AssemblyAISync.languageCodes(from: []), [])
        // The dictation's own language is one it doesn't read.
        XCTAssertNil(AssemblyAISync.languageCodes(from: ["pl", "en"]))
    }

    func testADictationInALanguageTheModelDoesntReadIsTheIPhones() async throws {
        let service = Service()
        let lines = Lines()
        settings.note(.unreachable)
        let heard = try await RemoteTranscription.attempt(
            recording, hints: [], audioSeconds: 1,
            languages: RemoteTranscriptionLanguages(identifiers: ["pl-PL", "en-US"]),
            settings: settings, transport: service.transport, log: { lines.all.append($0) }
        )
        XCTAssertNil(heard)
        XCTAssertTrue(service.requests.isEmpty, "nothing is sent")
        XCTAssertEqual(settings.lastProblem, .unreachable, "nothing went wrong either: Labs keeps what it said")
        XCTAssertEqual(lines.all, ["remote: assemblyai.universal-3-6-pro doesn't read pl, transcribing on this iPhone"])

        // English with a Polish keyboard beside it goes, as English.
        _ = try await RemoteTranscription.attempt(
            recording, hints: [], audioSeconds: 1,
            languages: RemoteTranscriptionLanguages(identifiers: ["en-US", "pl-PL"]),
            settings: settings, transport: service.transport
        )
        let request = try XCTUnwrap(service.requests.first)
        XCTAssertEqual(try config(in: form(request))["language_codes"] as? [String], ["en"])
    }

    // MARK: - The answer

    func testTheAnswerIsItsTextOrAFailure() throws {
        let answer = #"{"text":" Hello there. ","words":[{"text":"Hello","confidence":0.9}],"confidence":0.9,"audio_duration_ms":2000,"session_id":"s","request_time_ms":243.7}"#
        XCTAssertEqual(try AssemblyAISync.text(status: 200, body: Data(answer.utf8)), "Hello there.")
        XCTAssertThrowsError(try AssemblyAISync.text(status: 401, body: Data(#"{"status":401,"title":"Unauthorized","detail":"bad key"}"#.utf8))) {
            XCTAssertEqual($0 as? AssemblyAISync.Failure, .refused(status: 401))
        }
        XCTAssertThrowsError(try AssemblyAISync.text(status: 200, body: Data("<html>".utf8))) {
            XCTAssertEqual($0 as? AssemblyAISync.Failure, .unreadableAnswer)
        }
    }

    func testEveryFailureLeavesTheDictationToTheIPhoneAndSaysWhy() async throws {
        let service = Service()
        let attempt = {
            try await RemoteTranscription.attempt(
                self.recording, hints: [], audioSeconds: 1,
                languages: self.spanishFirst, settings: self.settings, transport: service.transport
            )
        }

        service.answer = .success((401, #"{"status":401,"title":"Unauthorized","detail":"bad key"}"#))
        var heard = try await attempt()
        XCTAssertNil(heard)
        XCTAssertEqual(settings.lastProblem, .keyRefused)

        service.answer = .success((503, #"{"status":503,"title":"Capacity Exceeded","detail":"busy"}"#))
        heard = try await attempt()
        XCTAssertNil(heard)
        XCTAssertEqual(settings.lastProblem, .refused)

        service.answer = .failure(URLError(.notConnectedToInternet))
        heard = try await attempt()
        XCTAssertNil(heard)
        XCTAssertEqual(settings.lastProblem, .unreachable)

        // A dictation that comes back clears it.
        service.answer = .success((200, #"{"text":"Listo."}"#))
        heard = try await attempt()
        XCTAssertEqual(heard?.text, "Listo.")
        XCTAssertNil(settings.lastProblem)

        // No words heard: the iPhone's model says so in its own way, and that is no problem.
        service.answer = .success((200, #"{"text":""}"#))
        heard = try await attempt()
        XCTAssertNil(heard)
        XCTAssertNil(settings.lastProblem)
    }

    // MARK: - Live words

    func testTheWordsWhileRecordingNeverComeFromTheService() {
        XCTAssertNotNil(settings.active)
        XCTAssertNil(RemoteTranscription.liveSource(sampleRate: 48_000, settings: settings, languages: spanishFirst, log: { _ in }))
    }

    // MARK: - The real service (opt-in)

    /// With `ASSEMBLYAI_API_KEY` set (`TEST_RUNNER_ASSEMBLYAI_API_KEY` for xcodebuild), the
    /// bundled two-second recording goes to the real service and words come back. Without
    /// it, as in every ordinary run, nothing leaves the Mac.
    func testTheRealServiceTranscribesARecording() async throws {
        guard let key = ProcessInfo.processInfo.environment["ASSEMBLYAI_API_KEY"], !key.isEmpty else {
            throw XCTSkip("set TEST_RUNNER_ASSEMBLYAI_API_KEY to run against AssemblyAI")
        }
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "term-hex-1", withExtension: "wav"))
        let started = Date()
        let heard = try await RemoteTranscription.transcribe(
            url,
            plan: RemoteTranscriptionPlan(vendor: .assemblyAIUniversal36Pro, apiKey: key),
            languages: englishFirst,
            hints: ["Hex"],
            audioSeconds: 2
        )
        print(String(format: "GONTEX-REMOTE assemblyai wrote \"%@\" in %.2f s", heard.text, Date().timeIntervalSince(started)))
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
                plan: RemoteTranscriptionPlan(vendor: .assemblyAIUniversal36Pro, apiKey: "not-a-key"),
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
