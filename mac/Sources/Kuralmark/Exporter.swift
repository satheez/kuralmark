import Foundation
import KuralmarkCore

/// Saves the whole text as one audio file: WAV directly, MP3 through FFmpeg.
enum Exporter {
    /// `progress` gets the 0-based part being spoken, then nil while the MP3 is made.
    static func save(speaker: Speaker, parts: [Chunk], speed: Double, to target: URL, mp3 ffmpeg: URL?,
                     progress: @escaping @Sendable (Int?) -> Void) async throws {
        let fm = FileManager.default
        let wav = ffmpeg == nil ? target.appendingPathExtension("partial")
            : fm.temporaryDirectory.appendingPathComponent("kuralmark-\(UUID().uuidString).wav")
        defer { try? fm.removeItem(at: wav) }

        // This function isn't tied to the main thread, so the speaking below runs in the background.
        let writer = try WavWriter(url: wav, sampleRate: speaker.sampleRate)
        for (i, part) in parts.enumerated() {
            try Task.checkCancellation()
            progress(i)
            try writer.write(try speaker.speak(part.text, speed: speed))
            try writer.writeSilence(ms: part.pauseMs)
        }
        try writer.close()

        if let ffmpeg {
            progress(nil)
            let out = fm.temporaryDirectory.appendingPathComponent("kuralmark-\(UUID().uuidString).mp3")
            defer { try? fm.removeItem(at: out) }
            let r = try await ProcessRunner.run(ffmpeg, [
                "-hide_banner", "-loglevel", "error", "-y", "-i", wav.path,
                "-codec:a", "libmp3lame", "-b:a", "128k", out.path,
            ])
            guard r.status == 0 else { throw AppError.message(r.output.trimmingCharacters(in: .whitespacesAndNewlines)) }
            try? fm.removeItem(at: target)
            try fm.moveItem(at: out, to: target)
        } else {
            try? fm.removeItem(at: target)
            try fm.moveItem(at: wav, to: target)
        }
    }
}
