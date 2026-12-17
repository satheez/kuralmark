import Foundation

public enum AudioRules {
    /// A sample from -1…1 as a 16-bit value, rounded half away from zero.
    public static func toPcm16(_ x: Double) -> Int16 {
        let c = Swift.min(1, Swift.max(-1, x)) * 32767
        return Int16((c + (c >= 0 ? 0.5 : -0.5)).rounded(.towardZero))
    }

    public static func silenceSamples(sampleRate: Int, ms: Int) -> Int { sampleRate * ms / 1000 }

    /// Doubles the sample rate, filling each gap with the average of its neighbours.
    public static func upsample2x(_ x: [Float]) -> [Float] {
        var out = [Float](repeating: 0, count: x.count * 2)
        for i in 0..<x.count {
            out[2 * i] = x[i]
            out[2 * i + 1] = i + 1 < x.count ? (x[i] + x[i + 1]) / 2 : x[i]
        }
        return out
    }

    /// The 44-byte header of a 16-bit mono PCM WAV file.
    public static func wavHeader(sampleRate: Int, samples: Int) -> Data {
        var d = Data()
        func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        func u16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        let data = UInt32(samples * 2)
        d.append(contentsOf: Array("RIFF".utf8)); u32(36 + data)
        d.append(contentsOf: Array("WAVE".utf8)); d.append(contentsOf: Array("fmt ".utf8))
        u32(16); u16(1); u16(1)
        u32(UInt32(sampleRate)); u32(UInt32(sampleRate * 2))
        u16(2); u16(16)
        d.append(contentsOf: Array("data".utf8)); u32(data)
        return d
    }
}

/// Writes a 16-bit mono WAV file piece by piece, then fills in its header.
public final class WavWriter {
    private let handle: FileHandle
    public let sampleRate: Int
    public private(set) var samples = 0
    private var closed = false

    public init(url: URL, sampleRate: Int) throws {
        self.sampleRate = sampleRate
        FileManager.default.createFile(atPath: url.path, contents: nil)
        handle = try FileHandle(forWritingTo: url)
        try handle.truncate(atOffset: 0)
        try handle.write(contentsOf: AudioRules.wavHeader(sampleRate: sampleRate, samples: 0))
    }

    public func write(_ buffer: [Float]) throws {
        var bytes = [UInt8](repeating: 0, count: buffer.count * 2)
        for (i, x) in buffer.enumerated() {
            let v = UInt16(bitPattern: AudioRules.toPcm16(Double(x)))
            bytes[2 * i] = UInt8(v & 0xff)
            bytes[2 * i + 1] = UInt8(v >> 8)
        }
        try handle.write(contentsOf: bytes)
        samples += buffer.count
    }

    public func writeSilence(ms: Int) throws {
        try write([Float](repeating: 0, count: AudioRules.silenceSamples(sampleRate: sampleRate, ms: ms)))
    }

    public func close() throws {
        guard !closed else { return }
        closed = true
        try handle.seek(toOffset: 0)
        try handle.write(contentsOf: AudioRules.wavHeader(sampleRate: sampleRate, samples: samples))
        try handle.close()
    }

    deinit { try? close() }
}
