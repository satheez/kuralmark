import Foundation
import KuralmarkCore

/// Downloads what Kuralmark needs on first launch into its own folder, checking every file:
/// - the sherpa-onnx speech engine (from PyPI, pinned to one file and its SHA-256),
/// - the Tamil pronunciation data and the voices (from Hugging Face, each file against the hash listed there),
/// - FFmpeg, the first time an MP3 is saved (against the SHA-256 its publisher posts),
/// - the Tesseract language data, the first time text is read from a picture or PDF (against the SHA-256 in engine.json).
@MainActor
final class Setup: ObservableObject {
    enum Status: Equatable {
        case idle
        case working(item: String, fraction: Double?)
        case failed(String)
    }

    @Published var status: Status = .idle
    /// Bumped whenever something is installed or removed, so views refresh.
    @Published private(set) var revision = 0

    let spec: EngineSpec
    let home: URL

    init(spec: EngineSpec, home: URL) {
        self.spec = spec
        self.home = home
    }

    static let readyFile = ".ready"

    var engineFolder: URL { home.appendingPathComponent("engine", isDirectory: true) }
    var engineLibrary: URL { engineFolder.appendingPathComponent(spec.engine.library) }
    var espeakFolder: URL { home.appendingPathComponent(spec.espeak.folder, isDirectory: true) }
    func voiceFolder(_ id: String) -> URL {
        home.appendingPathComponent("voices", isDirectory: true).appendingPathComponent(id, isDirectory: true)
    }
    var ffmpegSource: EngineSpec.Ffmpeg? { spec.ffmpeg[Paths.platformKey] }
    var ffmpeg: URL { engineFolder.appendingPathComponent(ffmpegSource?.executable ?? "ffmpeg") }

    private func ready(_ folder: URL) -> Bool {
        FileManager.default.fileExists(atPath: folder.appendingPathComponent(Self.readyFile).path)
    }

    var engineReady: Bool { ready(engineFolder) }
    var espeakReady: Bool { ready(espeakFolder) }
    func voiceReady(_ id: String) -> Bool { ready(voiceFolder(id)) }
    var anyVoiceReady: Bool { spec.voices.contains { voiceReady($0.id) } }
    var ffmpegReady: Bool { FileManager.default.isExecutableFile(atPath: ffmpeg.path) }
    var ocrFolder: URL { home.appendingPathComponent("ocr", isDirectory: true) }
    func ocrReady(_ choice: EngineSpec.Ocr.Choice) -> Bool {
        choice.languages.allSatisfy { lang in
            spec.ocr.file(for: lang).map { FileManager.default.fileExists(atPath: ocrFolder.appendingPathComponent($0.file).path) } ?? false
        }
    }
    var isWorking: Bool { if case .working = status { return true } else { return false } }

    /// Everything a voice needs that isn't on this Mac yet, in megabytes.
    func megabytesNeeded(_ voice: EngineSpec.Voice) -> Int {
        var bytes = voiceReady(voice.id) ? 0 : voice.size
        if !espeakReady { bytes += 1_200_000 }
        if !engineReady { bytes += spec.engine.platforms[Paths.platformKey]?.size ?? 0 }
        return Int((Double(bytes) / 1_000_000).rounded(.up))
    }

    /// Installs the engine, the pronunciation data and the voice, whichever are missing.
    /// Returns false (with the reason in `status`) when something didn't work.
    @discardableResult
    func install(voice: EngineSpec.Voice) async -> Bool {
        guard !isWorking else { return false }
        do {
            Paths.ensure(home)
            if !engineReady { try await installEngine() }
            if !espeakReady { try await installEspeak() }
            if !voiceReady(voice.id) { try await installVoice(voice) }
            status = .idle
            revision += 1
            return true
        } catch {
            status = .failed(error.localizedDescription)
            revision += 1
            return false
        }
    }

    func installFfmpegIfNeeded() async throws {
        if ffmpegReady { return }
        guard let source = ffmpegSource, let url = URL(string: source.url), let sumsURL = URL(string: source.sums) else {
            throw AppError.message("No MP3 encoder is listed for this Mac.")
        }
        status = .working(item: "ffmpeg", fraction: nil)
        defer { if case .working = status { status = .idle } }
        let (sums, response) = try await Downloads.data(sumsURL)
        try FileDownloader.checkHTTP(response, "ffmpeg")
        let expected = String(decoding: sums, as: UTF8.self)
            .split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\n" || $0 == "\r" })
            .map(String.init)
            .first { $0.count == 64 && $0.allSatisfy(\.isHexDigit) }?.lowercased()
        guard let expected else { throw AppError.message("The MP3 encoder's checksum couldn't be read.") }
        let zip = try await download(url, item: "ffmpeg")
        defer { try? FileManager.default.removeItem(at: zip) }
        guard try Hub.sha256(of: zip) == expected else {
            throw AppError.message("The MP3 encoder didn't match its checksum, so it wasn't used.")
        }
        let unpacked = try await unzip(zip)
        defer { try? FileManager.default.removeItem(at: unpacked) }
        guard let found = Self.find(source.executable, in: unpacked) else {
            throw AppError.message("\(source.executable) wasn't in the download.")
        }
        Paths.ensure(engineFolder)
        try Self.place(found, at: ffmpeg)
        revision += 1
    }

    /// Downloads the language data a text-reading choice needs, checking each file against its SHA-256.
    func installOcr(_ choice: EngineSpec.Ocr.Choice) async throws {
        let missing = try choice.languages.map { lang -> EngineSpec.Ocr.DataFile in
            guard let file = spec.ocr.file(for: lang) else { throw AppError.message("No text-reading data is listed for \(lang).") }
            return file
        }.filter { !FileManager.default.fileExists(atPath: ocrFolder.appendingPathComponent($0.file).path) }
        if missing.isEmpty { return }
        defer { if case .working = status { status = .idle } }
        Paths.ensure(ocrFolder)
        for file in missing {
            guard let url = URL(string: spec.ocr.url(for: file)) else { throw AppError.message("Bad address for \(file.file).") }
            let download = try await self.download(url, item: "ocr")
            defer { try? FileManager.default.removeItem(at: download) }
            let actual = try await Task.detached { try Hub.sha256(of: download) }.value
            guard actual == file.sha256.lowercased() else {
                throw AppError.message("\(file.file) didn't match its checksum, so it wasn't used.")
            }
            let target = ocrFolder.appendingPathComponent(file.file)
            try? FileManager.default.removeItem(at: target)
            try FileManager.default.moveItem(at: download, to: target)
        }
        revision += 1
    }

    func removeVoice(_ id: String) {
        try? FileManager.default.removeItem(at: voiceFolder(id))
        revision += 1
    }

    // MARK: - The parts

    private func installEngine() async throws {
        guard let platform = spec.engine.platforms[Paths.platformKey], let url = URL(string: platform.url) else {
            throw AppError.message("The speech engine isn't available for this Mac.")
        }
        let wheel = try await download(url, item: "engine")
        defer { try? FileManager.default.removeItem(at: wheel) }
        guard try Hub.sha256(of: wheel) == platform.sha256.lowercased() else {
            throw AppError.message("The speech engine didn't match its checksum, so it wasn't used.")
        }
        let unpacked = try await unzip(wheel)
        defer { try? FileManager.default.removeItem(at: unpacked) }
        let staging = try fresh(engineFolder.appendingPathExtension("partial"))
        for file in platform.files {
            let source = unpacked.appendingPathComponent(file)
            guard FileManager.default.fileExists(atPath: source.path) else {
                throw AppError.message("\(file) wasn't in the speech engine download.")
            }
            let target = staging.appendingPathComponent(source.lastPathComponent)
            try FileManager.default.copyItem(at: source, to: target)
            removexattr(target.path, "com.apple.quarantine", 0)
            // The libraries are signed by their builder; signing them again here keeps macOS happy
            // if moving them changed anything. A failure is fine: the library may load anyway.
            _ = try? await ProcessRunner.run(URL(fileURLWithPath: "/usr/bin/codesign"),
                                             ["--force", "--sign", "-", target.path])
        }
        // Keep an MP3 encoder that is already installed.
        if ffmpegReady { try? FileManager.default.copyItem(at: ffmpeg, to: staging.appendingPathComponent(ffmpeg.lastPathComponent)) }
        try Data(spec.engine.version.utf8).write(to: staging.appendingPathComponent(Self.readyFile))
        try replace(staging, engineFolder)
    }

    private func installEspeak() async throws {
        let e = spec.espeak
        status = .working(item: "espeak", fraction: nil)
        let (entries, revision) = try await tree(repo: e.repo, revision: e.revision, path: e.folder)
        let staging = try fresh(espeakFolder.appendingPathExtension("partial"))
        for (i, file) in e.files.enumerated() {
            let path = e.folder + "/" + file
            guard let entry = entries.first(where: { $0.path == path }) else {
                throw AppError.message("\(path) isn't in \(e.repo).")
            }
            let target = staging.appendingPathComponent(file)
            try await fetch(repo: e.repo, revision: revision, entry: entry, to: target, item: nil)
            status = .working(item: "espeak", fraction: Double(i + 1) / Double(e.files.count))
        }
        try Data(revision.utf8).write(to: staging.appendingPathComponent(Self.readyFile))
        try replace(staging, espeakFolder)
    }

    private func installVoice(_ voice: EngineSpec.Voice) async throws {
        status = .working(item: "voice", fraction: nil)
        let (entries, revision) = try await tree(repo: voice.repo, revision: voice.revision, path: "")
        func entry(_ name: String) throws -> HubEntry {
            guard let e = entries.first(where: { $0.path == name }) else {
                throw AppError.message("\(name) isn't in \(voice.repo).")
            }
            return e
        }
        let model = try entry(voice.model)
        let config = try entry(voice.config)
        let target = voiceFolder(voice.id)
        Paths.ensure(target.deletingLastPathComponent())
        let staging = try fresh(target.appendingPathExtension("partial"))
        try await fetch(repo: voice.repo, revision: revision, entry: config,
                        to: staging.appendingPathComponent("voice.json"), item: nil)
        try await fetch(repo: voice.repo, revision: revision, entry: model,
                        to: staging.appendingPathComponent("model.onnx"), item: "voice")
        status = .working(item: "prepare", fraction: nil)
        try await Task.detached { try VoiceFiles.prepare(folder: staging) }.value
        try Data(revision.utf8).write(to: staging.appendingPathComponent(Self.readyFile))
        try replace(staging, target)
    }

    // MARK: - Hugging Face

    /// Lists a folder of a Hugging Face model at the pinned revision. If that revision has gone, it falls back
    /// to the latest one; every file is still checked against the hash listed for it.
    private func tree(repo: String, revision: String, path: String) async throws -> ([HubEntry], String) {
        for rev in [revision, "main"] {
            var all: [HubEntry] = []
            var next = URL(string: spec.hub.tree(repo: repo, revision: rev, path: path))
            var missing = false
            while let url = next {
                let (data, response) = try await Downloads.data(url)
                if response?.statusCode == 404 { missing = true; break }
                try FileDownloader.checkHTTP(response, repo)
                all += try Hub.parseTree(data)
                next = Self.nextLink(response?.value(forHTTPHeaderField: "Link"))
            }
            if !missing { return (all, rev) }
        }
        throw AppError.message("\(repo) isn't on Hugging Face any more.")
    }

    static func nextLink(_ header: String?) -> URL? {
        guard let header else { return nil }
        for part in header.split(separator: ",") {
            let bits = part.split(separator: ";")
            if bits.count > 1, bits[1].contains("rel=\"next\"") {
                let link = bits[0].trimmingCharacters(in: CharacterSet(charactersIn: " <>"))
                return URL(string: link)
            }
        }
        return nil
    }

    private func fetch(repo: String, revision: String, entry: HubEntry, to target: URL, item: String?) async throws {
        guard let url = URL(string: spec.hub.download(repo: repo, revision: revision, path: entry.path)) else {
            throw AppError.message("Bad address for \(entry.path).")
        }
        let file = try await download(url, item: item)
        defer { try? FileManager.default.removeItem(at: file) }
        let expected = Hub.expected(entry)
        let actual = try await Task.detached { try Hub.hash(expected.algorithm, of: file) }.value
        guard actual.lowercased() == expected.value.lowercased() else {
            throw AppError.message("\(target.lastPathComponent) didn't match its checksum, so it wasn't used.")
        }
        Paths.ensure(target.deletingLastPathComponent())
        try? FileManager.default.removeItem(at: target)
        try FileManager.default.moveItem(at: file, to: target)
    }

    // MARK: - Helpers

    private func download(_ url: URL, item: String?) async throws -> URL {
        if let item { status = .working(item: item, fraction: nil) }
        return try await FileDownloader().download(url) { [weak self] fraction in
            guard let item else { return }
            Task { @MainActor in self?.status = .working(item: item, fraction: fraction) }
        }
    }

    private func unzip(_ file: URL) async throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("kuralmark-\(UUID().uuidString)")
        let r = try await ProcessRunner.run(URL(fileURLWithPath: "/usr/bin/ditto"), ["-x", "-k", file.path, folder.path])
        guard r.status == 0 else { throw AppError.message("Couldn't unpack the download: \(r.output)") }
        return folder
    }

    private func fresh(_ dir: URL) throws -> URL {
        try? FileManager.default.removeItem(at: dir)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func replace(_ staging: URL, _ target: URL) throws {
        try? FileManager.default.removeItem(at: target)
        try FileManager.default.moveItem(at: staging, to: target)
    }

    static func place(_ file: URL, at target: URL) throws {
        let fm = FileManager.default
        let staging = target.appendingPathExtension("new")
        try? fm.removeItem(at: staging)
        try fm.copyItem(at: file, to: staging)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: staging.path)
        removexattr(staging.path, "com.apple.quarantine", 0)
        try? fm.removeItem(at: target)
        try fm.moveItem(at: staging, to: target)
    }

    static func find(_ name: String, in dir: URL) -> URL? {
        guard let e = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: [.isRegularFileKey]) else { return nil }
        for case let url as URL in e where url.lastPathComponent == name {
            if (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true { return url }
        }
        return nil
    }
}
