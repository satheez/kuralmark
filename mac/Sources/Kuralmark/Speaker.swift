import CSherpa
import Foundation
import KuralmarkCore

/// One loaded voice. sherpa-onnx turns Tamil text into speech sounds with espeak-ng's Tamil rules,
/// then the Piper voice model speaks them. Calls are made one at a time.
final class Speaker: @unchecked Sendable {
    let voiceID: String
    let sampleRate: Int
    private let handle: OpaquePointer
    private let lock = NSLock()

    private static let loadLock = NSLock()
    private static var loaded = false

    /// Opens the engine library once per launch.
    static func loadEngine(_ library: URL) throws {
        loadLock.lock()
        defer { loadLock.unlock() }
        if loaded { return }
        let size = 1024
        var error = [CChar](repeating: 0, count: size)
        guard kt_load(library.path, &error, Int32(size)) == 1 else {
            throw AppError.message(String(cString: error))
        }
        loaded = true
    }

    init(voiceID: String, voiceFolder: URL, espeakFolder: URL, threads: Int) throws {
        let config = try VoiceFiles.parse(Data(contentsOf: voiceFolder.appendingPathComponent("voice.json")))
        let inference = VoiceFiles.inference(config)
        let model = voiceFolder.appendingPathComponent("model.onnx").path
        let tokens = voiceFolder.appendingPathComponent("tokens.txt").path
        guard let handle = kt_create(model, tokens, espeakFolder.path, inference.noise, inference.noiseW,
                                     inference.length, Int32(threads)) else {
            throw AppError.message("The voice files couldn't be read.")
        }
        self.handle = handle
        self.voiceID = voiceID
        self.sampleRate = Int(kt_sample_rate(handle))
    }

    deinit { kt_destroy(handle) }

    /// Speaks one part of the text. `speed` 1 is the voice's own pace; 2 is twice as fast.
    func speak(_ text: String, speed: Double) throws -> [Float] {
        lock.lock()
        defer { lock.unlock() }
        var samples: UnsafeMutablePointer<Float>? = nil
        let n = text.withCString { kt_generate(handle, $0, 0, Float(speed), &samples) }
        defer { kt_free_samples(samples) }
        guard n >= 0 else { throw AppError.message("The engine couldn't read this text.") }
        guard n > 0, let samples else { return [] }
        return Array(UnsafeBufferPointer(start: samples, count: Int(n)))
    }

    static var threads: Int { max(1, min(4, ProcessInfo.processInfo.activeProcessorCount)) }
}
