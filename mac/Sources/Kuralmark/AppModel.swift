import AppKit
import Foundation
import KuralmarkCore
import UniformTypeIdentifiers

/// Everything the window shows: the text, the chosen voice and speed, reading aloud and saving.
@MainActor
final class AppModel: ObservableObject {
    enum PlayState { case idle, preparing, playing, paused }

    static let shared = AppModel()

    let files: SharedFiles
    let setup: Setup
    private let player = Player()
    private var speakers: [String: Speaker] = [:]
    private var saveTask: Task<Void, Never>?
    private var readTask: Task<Void, Never>?
    private let defaults = UserDefaults.standard

    @Published var text = "" { didSet { if text != oldValue { error = ""; notice = "" } } }
    /// The language of the text in pictures and PDFs (a Tesseract choice like "tam+eng").
    @Published var ocrChoiceID: String { didSet { defaults.set(ocrChoiceID, forKey: "ocrLanguage") } }
    @Published private(set) var isReading = false
    @Published private(set) var readingStatus = ""
    @Published private(set) var readingFraction: Double?
    /// A note under the editor that isn't an error, like where read text came from.
    @Published var notice = ""
    @Published var language: String { didSet { defaults.set(language, forKey: "language") } }
    @Published var voiceID: String { didSet { defaults.set(voiceID, forKey: "voice"); stop() } }
    @Published var speed: Double { didSet { defaults.set(speed, forKey: "speed") } }
    @Published private(set) var playState: PlayState = .idle
    @Published private(set) var status = ""
    @Published private(set) var partFraction = 0.0
    @Published private(set) var saveStatus = ""
    @Published private(set) var isSaving = false
    @Published private(set) var savedFile: URL?
    @Published var error = ""

    init() {
        guard let dir = SharedFiles.locate(), let files = try? SharedFiles.load(from: dir) else {
            fatalError("Kuralmark's shared files are missing from the app.")
        }
        self.files = files
        setup = Setup(spec: files.engine, home: Paths.home)
        let defaults = UserDefaults.standard
        let systemTamil = Locale.preferredLanguages.first?.hasPrefix("ta") == true
        language = defaults.string(forKey: "language") ?? (systemTamil ? "ta" : "en")
        voiceID = files.engine.voice(id: defaults.string(forKey: "voice") ?? "").id
        ocrChoiceID = files.engine.ocr.choice(id: defaults.string(forKey: "ocrLanguage") ?? "").id
        let saved = defaults.double(forKey: "speed")
        speed = TextRulesEngine.clampSpeed(saved == 0 ? files.text.speed.default : saved, files.text)
    }

    var rules: TextRules { files.text }
    var strings: Strings { Strings(table: files.strings, language: language) }
    func t(_ key: String, _ values: [String: String] = [:]) -> String { strings.t(key, values) }

    var voice: EngineSpec.Voice { files.engine.voice(id: voiceID) }
    var needsSetup: Bool { !setup.engineReady || !setup.anyVoiceReady }
    var voiceMissing: Bool { !needsSetup && !setup.voiceReady(voiceID) }

    var speedLabel: String { TextRulesEngine.speedLabel(speed, rules) }

    var countText: String {
        let seconds = TextRulesEngine.estimateSeconds(text, speed: speed, rules)
        let time = seconds < 60 ? t("time.seconds", ["n": String(seconds)])
            : t("time.minutes", ["n": String(Int((Double(seconds) / 60).rounded(.up)))])
        let chars = TextRulesEngine.length(text).formatted()
        return t("editor.count", ["chars": chars, "time": time])
    }

    var setupMessage: String {
        switch setup.status {
        case .idle: return ""
        case .failed(let reason): return t("setup.failed", ["error": reason])
        case .working(let item, let fraction):
            if item == "prepare" { return t("setup.preparing") }
            let name = t("item.\(item)")
            return t("setup.downloading", ["item": name, "percent": String(Int(((fraction ?? 0) * 100).rounded()))])
        }
    }

    // MARK: - Setup

    func download(_ voice: EngineSpec.Voice? = nil) {
        let wanted = voice ?? self.voice
        Task {
            await setup.install(voice: wanted)
            objectWillChange.send()
        }
    }

    func removeVoice(_ id: String) {
        if speakers[id] != nil { stop() }
        speakers[id] = nil
        setup.removeVoice(id)
    }

    /// The loaded voice, loading the engine and the voice the first time.
    func speaker(for id: String) async throws -> Speaker {
        if let s = speakers[id] { return s }
        let library = setup.engineLibrary
        let voiceFolder = setup.voiceFolder(id)
        let espeak = setup.espeakFolder
        let s = try await Task.detached(priority: .userInitiated) {
            try Speaker.loadEngine(library)
            return try Speaker(voiceID: id, voiceFolder: voiceFolder, espeakFolder: espeak, threads: Speaker.threads)
        }.value
        speakers[id] = s
        return s
    }

    // MARK: - Text

    func openFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.plainText, .text, .image, .pdf]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        open(url)
    }

    func open(_ url: URL) {
        if TextReader.canRead(url) {
            readText(in: url)
            return
        }
        do {
            var encoding = String.Encoding.utf8
            text = try String(contentsOf: url, usedEncoding: &encoding)
        } catch {
            do { text = try String(contentsOf: url, encoding: .utf8) } catch let e {
                self.error = t("error.open", ["error": e.localizedDescription])
            }
        }
    }

    var ocrChoice: EngineSpec.Ocr.Choice { files.engine.ocr.choice(id: ocrChoiceID) }

    /// Reads the text in a picture or PDF into the editor, downloading the language data the first time.
    func readText(in url: URL) {
        guard !isReading else { return }
        stop()
        let name = url.lastPathComponent
        let choice = ocrChoice
        let ocr = files.engine.ocr
        let dataFolder = setup.ocrFolder
        error = ""
        notice = ""
        isReading = true
        readingFraction = nil
        readingStatus = t("ocr.reading", ["name": name])
        readTask = Task {
            defer {
                isReading = false
                readingStatus = ""
                readTask = nil
            }
            do {
                if !setup.ocrReady(choice) {
                    readingStatus = t("setup.downloading", ["item": t("item.ocr"), "percent": "0"])
                    try await setup.installOcr(choice)
                    readingStatus = t("ocr.reading", ["name": name])
                }
                let worker = Task.detached(priority: .userInitiated) { () throws -> String in
                    let reader = try TextReader(languages: choice.id, dataFolder: dataFolder, dpi: ocr.dpi, maxSide: ocr.maxSide)
                    return try reader.read(url) { page, pages in
                        Task { @MainActor [weak self] in
                            guard let self, self.isReading, pages > 1 else { return }
                            self.readingFraction = Double(page) / Double(pages)
                            self.readingStatus = self.t("ocr.page", ["current": String(page + 1), "total": String(pages), "name": name])
                        }
                    }
                }
                // Cancel stops the reading between pages.
                let read = try await withTaskCancellationHandler {
                    try await worker.value
                } onCancel: {
                    worker.cancel()
                }
                try Task.checkCancellation()
                if read.isEmpty {
                    error = t("ocr.nothing", ["name": name])
                } else {
                    text = read
                    notice = RecognizedText.sinhalaOnly(read) ? t("ocr.sinhala") : t("ocr.done", ["name": name])
                }
            } catch is CancellationError {
            } catch {
                self.error = t("error.ocr", ["name": name, "error": error.localizedDescription])
            }
        }
    }

    func cancelReading() {
        readTask?.cancel()
    }

    /// While the language data downloads, what Setup says; otherwise which page is being read.
    var readingMessage: String {
        if case .working(let item, _) = setup.status, item == "ocr" { return setupMessage }
        return readingStatus
    }

    func paste() {
        if let s = NSPasteboard.general.string(forType: .string) { text = s }
    }

    func clear() {
        stop()
        text = ""
    }

    private func readableParts() -> [Chunk]? {
        if RecognizedText.sinhalaOnly(text) {
            error = t("ocr.sinhala")
            return nil
        }
        let parts = TextRulesEngine.chunks(text, rules)
        if parts.isEmpty {
            error = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? t("error.empty") : t("error.noLetters")
            return nil
        }
        return parts
    }

    // MARK: - Reading aloud

    var playLabel: String {
        switch playState {
        case .playing: return t("play.pause")
        case .paused: return t("play.resume")
        default: return t("play.play")
        }
    }

    func playOrPause() {
        switch playState {
        case .playing:
            player.pause()
            playState = .paused
        case .paused:
            player.resume()
            playState = .playing
        case .preparing:
            break
        case .idle:
            play()
        }
    }

    private func play() {
        guard let parts = readableParts() else { return }
        error = ""
        playState = .preparing
        status = t("play.preparing")
        partFraction = 0
        let id = voiceID
        let speed = TextRulesEngine.clampSpeed(self.speed, rules)
        Task {
            let speaker: Speaker
            do {
                speaker = try await self.speaker(for: id)
            } catch {
                self.error = t("error.engine", ["error": error.localizedDescription])
                self.playState = .idle
                self.status = ""
                return
            }
            guard playState == .preparing, id == voiceID else { return }
            player.play(parts, speaker: speaker, speed: speed) { [weak self] event in
                guard let self else { return }
                switch event {
                case .started(let i):
                    if self.playState == .preparing { self.playState = .playing }
                    self.status = self.t("play.progress", ["current": String(i + 1), "total": String(parts.count)])
                    self.partFraction = Double(i + 1) / Double(parts.count)
                case .finished:
                    self.playState = .idle
                    self.status = self.t("play.done")
                    self.partFraction = 1
                case .failed(let message):
                    self.error = self.t("error.synth", ["error": message])
                    self.stop()
                }
            }
        }
    }

    func stop() {
        player.stop()
        playState = .idle
        status = ""
        partFraction = 0
    }

    // MARK: - Saving

    func save(mp3: Bool) {
        guard !isSaving, let parts = readableParts() else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [mp3 ? .mp3 : .wav]
        panel.nameFieldStringValue = TextRulesEngine.suggestFileName(text, rules) + (mp3 ? ".mp3" : ".wav")
        let folder = defaults.string(forKey: "saveFolder").map { URL(fileURLWithPath: $0, isDirectory: true) }
        panel.directoryURL = folder.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil } ?? Paths.defaultSaveFolder
        guard panel.runModal() == .OK, let url = panel.url else { return }
        defaults.set(url.deletingLastPathComponent().path, forKey: "saveFolder")
        export(parts, to: url, mp3: mp3)
    }

    func export(_ parts: [Chunk], to url: URL, mp3: Bool) {
        isSaving = true
        savedFile = nil
        error = ""
        saveStatus = t("play.preparing")
        let id = voiceID
        let speed = TextRulesEngine.clampSpeed(self.speed, rules)
        saveTask = Task {
            defer { self.isSaving = false; self.saveTask = nil }
            do {
                if mp3 {
                    if !setup.ffmpegReady { saveStatus = t("setup.downloading", ["item": t("item.ffmpeg"), "percent": "0"]) }
                    try await setup.installFfmpegIfNeeded()
                }
                let speaker = try await self.speaker(for: id)
                let total = parts.count
                try await Exporter.save(speaker: speaker, parts: parts, speed: speed, to: url,
                                        mp3: mp3 ? setup.ffmpeg : nil) { [weak self] part in
                    Task { @MainActor in
                        guard let self else { return }
                        if let part {
                            self.saveStatus = self.t("save.progress", ["current": String(part + 1), "total": String(total)])
                        } else {
                            self.saveStatus = self.t("save.encoding")
                        }
                    }
                }
                saveStatus = t("save.done", ["name": url.lastPathComponent])
                savedFile = url
            } catch is CancellationError {
                saveStatus = ""
            } catch {
                self.error = t("error.save", ["error": error.localizedDescription])
                saveStatus = ""
            }
        }
    }

    func cancelSave() {
        saveTask?.cancel()
    }

    func showSavedFile() {
        if let savedFile { NSWorkspace.shared.activateFileViewerSelecting([savedFile]) }
    }

    func openDataFolder() {
        Paths.ensure(Paths.home)
        NSWorkspace.shared.open(Paths.home)
    }
}
