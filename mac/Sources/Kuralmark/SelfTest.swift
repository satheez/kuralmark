import CTesseract
import Foundation
import KuralmarkCore

/// `Kuralmark --self-test <folder>`: downloads the speech engine, the pronunciation data and the default voice
/// into a fresh folder (or KURALMARK_HOME), reads a Tamil sentence, and saves it as WAV and MP3. When
/// KURALMARK_OCR_SAMPLES names shared/tests/ocr, it also reads the text in scan.png and scan.pdf there.
/// Writes self-test.log into the folder and exits 0 when every step worked.
@MainActor
enum SelfTest {
    private static var log = ""
    private static var folder = URL(fileURLWithPath: NSTemporaryDirectory())

    static func note(_ s: String) {
        print(s)
        log += s + "\n"
        try? Data(log.utf8).write(to: folder.appendingPathComponent("self-test.log"))
    }

    static func start(folder: URL) {
        self.folder = folder
        Paths.ensure(folder)
        if ProcessInfo.processInfo.environment["KURALMARK_HOME"] == nil {
            setenv("KURALMARK_HOME", folder.appendingPathComponent("home").path, 1)
        }
        Task {
            let code: Int32
            do {
                code = try await run()
            } catch {
                note("✗ \(error.localizedDescription)")
                code = 1
            }
            exit(code)
        }
    }

    private static func run() async throws -> Int32 {
        guard let dir = SharedFiles.locate() else { throw AppError.message("The shared files are missing.") }
        let files = try SharedFiles.load(from: dir)
        note("Shared files: \(dir.path)")
        let setup = Setup(spec: files.engine, home: Paths.home)
        let voice = files.engine.defaultVoice
        guard await setup.install(voice: voice) else {
            if case .failed(let reason) = setup.status { throw AppError.message(reason) }
            throw AppError.message("The download didn't finish.")
        }
        note("✓ speech engine, pronunciation data and the \(voice.id) voice are installed")

        try Speaker.loadEngine(setup.engineLibrary)
        let speaker = try Speaker(voiceID: voice.id, voiceFolder: setup.voiceFolder(voice.id),
                                  espeakFolder: setup.espeakFolder, threads: Speaker.threads)
        note("✓ voice loaded (\(speaker.sampleRate) Hz)")

        let text = "வணக்கம். இது குரல்மார்க்கின் சோதனை.\nதமிழ் ஒரு பழமையான மொழி, 2024-இல் இதைப் படிக்கிறேன்!"
        let parts = TextRulesEngine.chunks(text, files.text)
        let samples = try speaker.speak(parts[0].text, speed: 1)
        let seconds = Double(samples.count) / Double(speaker.sampleRate)
        note(String(format: "✓ first part spoken: %.2f s", seconds))
        if seconds < 0.3 {
            note("✗ that is too short to be speech")
            return 1
        }

        let wav = folder.appendingPathComponent("self-test.wav")
        try await Exporter.save(speaker: speaker, parts: parts, speed: 1.25, to: wav, mp3: nil) { _ in }
        note("✓ WAV saved: \(size(wav)) bytes")

        try await setup.installFfmpegIfNeeded()
        let mp3 = folder.appendingPathComponent("self-test.mp3")
        try await Exporter.save(speaker: speaker, parts: parts, speed: 1, to: mp3, mp3: setup.ffmpeg) { _ in }
        note("✓ MP3 saved: \(size(mp3)) bytes")

        if let samples = ProcessInfo.processInfo.environment["KURALMARK_OCR_SAMPLES"], !samples.isEmpty {
            return try await readPictures(URL(fileURLWithPath: samples, isDirectory: true), files: files, setup: setup)
        }
        note("- text from pictures not checked (KURALMARK_OCR_SAMPLES isn't set)")
        return 0
    }

    /// Downloads the default text-reading data, then reads a picture and a two-page PDF and compares the
    /// text with the words on the pages.
    private static func readPictures(_ samples: URL, files: SharedFiles, setup: Setup) async throws -> Int32 {
        let ocr = files.engine.ocr
        let choice = ocr.defaultChoice
        try await setup.installOcr(choice)
        note("✓ text-reading data for \(choice.id) is installed")
        let reader = try TextReader(languages: choice.id, dataFolder: setup.ocrFolder, dpi: ocr.dpi, maxSide: ocr.maxSide)
        note("✓ Tesseract \(String(cString: ko_version())) loaded")
        struct Pages: Decodable { let pages: [String] }
        let pages = try JSONDecoder().decode(Pages.self, from: Data(contentsOf: samples.appendingPathComponent("pages.json"))).pages
        var code: Int32 = 0
        for (file, expected) in [("scan.png", pages[0]), ("scan.pdf", pages.joined(separator: "\n\n"))] {
            let started = Date()
            let text = try reader.read(samples.appendingPathComponent(file)) { _, _ in }
            let score = RecognizedText.similarity(text, expected)
            note(String(format: "%@ %@: %.1f%% the same as the page, %.1f s", score >= 0.9 ? "✓" : "✗", file,
                        score * 100, Date().timeIntervalSince(started)))
            note("  " + text.replacingOccurrences(of: "\n", with: "\n  "))
            if score < 0.9 { code = 1 }
        }
        return code
    }

    private static func size(_ url: URL) -> Int {
        (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.intValue ?? 0
    }
}
