import AVFoundation
import Foundation
import KuralmarkCore

/// Reads the parts aloud one after another. Each part is spoken just ahead of time (at most two waiting),
/// so long texts start quickly and don't fill memory.
@MainActor
final class Player {
    enum Event {
        case started(part: Int)   // 0-based
        case finished
        case failed(String)
    }

    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private var producer: Task<Void, Never>?
    private var session = 0
    private var waiting = 0
    private var total = 0
    private(set) var isPaused = false

    init() {
        engine.attach(node)
    }

    func play(_ parts: [Chunk], speaker: Speaker, speed: Double, onEvent: @escaping (Event) -> Void) {
        stop()
        session += 1
        let current = session
        total = parts.count
        waiting = 0
        isPaused = false

        guard let format = AVAudioFormat(standardFormatWithSampleRate: Double(speaker.sampleRate), channels: 1) else {
            onEvent(.failed("Unsupported sample rate."))
            return
        }
        engine.connect(node, to: engine.mainMixerNode, format: format)
        do {
            try engine.start()
        } catch {
            onEvent(.failed(error.localizedDescription))
            return
        }

        producer = Task { [weak self] in
            for (i, part) in parts.enumerated() {
                while let self, self.session == current, self.waiting >= 2 {
                    try? await Task.sleep(nanoseconds: 50_000_000)
                }
                guard let self, self.session == current, !Task.isCancelled else { return }
                let samples: [Float]
                do {
                    samples = try await Task.detached(priority: .userInitiated) {
                        try speaker.speak(part.text, speed: speed)
                    }.value
                } catch {
                    if self.session == current { onEvent(.failed(error.localizedDescription)) }
                    return
                }
                guard self.session == current, !Task.isCancelled else { return }
                let silence = AudioRules.silenceSamples(sampleRate: speaker.sampleRate, ms: part.pauseMs)
                guard let buffer = Self.buffer(samples, silence: silence, format: format) else { continue }
                self.waiting += 1
                self.node.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { _ in
                    Task { @MainActor [weak self] in
                        guard let self, self.session == current else { return }
                        self.waiting -= 1
                        if i + 1 < self.total {
                            onEvent(.started(part: i + 1))
                        } else {
                            self.finish()
                            onEvent(.finished)
                        }
                    }
                }
                if i == 0 {
                    if !self.isPaused { self.node.play() }
                    onEvent(.started(part: 0))
                }
            }
        }
    }

    func pause() {
        guard producer != nil else { return }
        isPaused = true
        node.pause()
    }

    func resume() {
        guard producer != nil else { return }
        isPaused = false
        node.play()
    }

    func stop() {
        session += 1
        producer?.cancel()
        producer = nil
        node.stop()
        engine.stop()
        waiting = 0
        isPaused = false
    }

    private func finish() {
        producer = nil
        node.stop()
        engine.stop()
    }

    static func buffer(_ samples: [Float], silence: Int, format: AVAudioFormat) -> AVAudioPCMBuffer? {
        // At least one sample, so every part gets its turn even if the engine returned nothing.
        let count = max(1, samples.count + silence)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)),
              let channel = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = AVAudioFrameCount(count)
        samples.withUnsafeBufferPointer { src in
            if let base = src.baseAddress { channel.update(from: base, count: samples.count) }
        }
        if count > samples.count { (channel + samples.count).update(repeating: 0, count: count - samples.count) }
        return buffer
    }
}
