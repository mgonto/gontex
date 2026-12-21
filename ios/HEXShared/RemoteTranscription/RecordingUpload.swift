import Foundation

/// A recording as a service's request sends it: raw 16 kHz mono 16-bit samples where the
/// file holds exactly that (both of Hex's captures do), which needs no header read on the
/// other side and survives a recording cut short, else the file as it is.
nonisolated enum RecordedAudio: Equatable, Sendable {
    case pcm16kMono(Data)
    case file(Data, name: String)

    init(_ file: Data, name: String) {
        if let samples = WAVFile.pcm16kMono(in: file) {
            self = .pcm16kMono(samples)
        } else {
            self = .file(file, name: name)
        }
    }

    var count: Int {
        switch self {
        case .pcm16kMono(let data), .file(let data, _): data.count
        }
    }

    /// The recording as a file a service can read by itself: Hex's samples under a header
    /// written here, so one a recorder left unfinished is never sent, else the file as it is.
    var asFile: Data {
        switch self {
        case .pcm16kMono(let samples): WAVFile.wrapping(pcm16kMono: samples)
        case .file(let data, _): data
        }
    }
}

/// A `multipart/form-data` body, built in memory with the audio copied into it once.
nonisolated struct MultipartForm {
    let boundary: String
    private var body = Data()

    init(boundary: String, audioBytes: Int = 0) {
        self.boundary = boundary
        // Room for the audio and the fields around it (a hundred keyterms are about 10 KB),
        // so the body is never grown and copied while the audio is in it.
        body.reserveCapacity(audioBytes + 16_384)
    }

    /// A text field; `type` is its Content-Type where the service wants one named (a JSON part).
    mutating func add(_ name: String, _ value: String, type: String? = nil) {
        let typeLine = type.map { "\r\nContent-Type: \($0)" } ?? ""
        body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\(typeLine)\r\n\r\n\(value)\r\n".utf8))
    }

    mutating func addFile(_ field: String, name: String, type: String, data: Data) {
        body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(field)\"; filename=\"\(name)\"\r\nContent-Type: \(type)\r\n\r\n".utf8))
        body.append(data)
        body.append(Data("\r\n".utf8))
    }

    /// Closes the body and hands it over. Once: nothing is added after it.
    mutating func finish() -> Data {
        body.append(Data("--\(boundary)--\r\n".utf8))
        return body
    }
}

/// Reads a RIFF/WAVE file's chunks. A recorder may put other chunks before the samples, so
/// the samples are found by walking them, never at a fixed offset.
nonisolated enum WAVFile {
    /// The file's samples when it is 16 kHz, mono, 16-bit linear PCM; nil for anything else.
    /// They are a slice of `file`, sharing its bytes: its indices are the file's, not from
    /// zero, so read it by its own `startIndex` or append it whole.
    static func pcm16kMono(in file: Data) -> Data? {
        guard file.count >= 12, tag(file, 0) == "RIFF", tag(file, 8) == "WAVE" else { return nil }
        var offset = 12
        var isWanted = false
        while offset + 8 <= file.count {
            let id = tag(file, offset)
            let size = Int(uint32(file, offset + 4))
            let start = offset + 8
            if id == "fmt " {
                guard size >= 16, start + 16 <= file.count else { return nil }
                let format = uint16(file, start)
                let channels = uint16(file, start + 2)
                let rate = uint32(file, start + 4)
                let bits = uint16(file, start + 14)
                isWanted = format == 1 && channels == 1 && rate == 16_000 && bits == 16
            } else if id == "data" {
                guard isWanted else { return nil }
                // A recording cut short can claim more samples than it holds.
                let end = min(file.count, start + size)
                let length = (end - start) & ~1
                guard length > 0 else { return nil }
                // A slice, not a copy: the recording is mapped from its file, and a keyboard
                // has little memory to hold it twice.
                return file[(file.startIndex + start)..<(file.startIndex + start + length)]
            }
            // Chunks are padded to an even size.
            offset = start + size + (size & 1)
        }
        return nil
    }

    /// A WAV file of 16 kHz mono 16-bit samples: the 44-byte header, then the samples.
    static func wrapping(pcm16kMono samples: Data) -> Data {
        var file = Data()
        file.reserveCapacity(44 + samples.count)
        func append(_ value: UInt32) { withUnsafeBytes(of: value.littleEndian) { file.append(contentsOf: $0) } }
        func append(_ value: UInt16) { withUnsafeBytes(of: value.littleEndian) { file.append(contentsOf: $0) } }
        file.append(Data("RIFF".utf8))
        append(UInt32(36 + samples.count))
        file.append(Data("WAVEfmt ".utf8))
        append(UInt32(16))
        append(UInt16(1))
        append(UInt16(1))
        append(UInt32(16_000))
        append(UInt32(32_000))
        append(UInt16(2))
        append(UInt16(16))
        file.append(Data("data".utf8))
        append(UInt32(samples.count))
        file.append(samples)
        return file
    }

    private static func tag(_ data: Data, _ offset: Int) -> String {
        String(decoding: data[(data.startIndex + offset)..<(data.startIndex + offset + 4)], as: UTF8.self)
    }

    private static func uint16(_ data: Data, _ offset: Int) -> UInt16 {
        let at = data.startIndex + offset
        return UInt16(data[at]) | UInt16(data[at + 1]) << 8
    }

    private static func uint32(_ data: Data, _ offset: Int) -> UInt32 {
        let at = data.startIndex + offset
        return UInt32(data[at]) | UInt32(data[at + 1]) << 8 | UInt32(data[at + 2]) << 16 | UInt32(data[at + 3]) << 24
    }
}
