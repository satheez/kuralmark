import Foundation

/// shared/text.json: how text is split into parts that are read one at a time.
public struct TextRules: Codable, Sendable {
    public struct Speed: Codable, Sendable {
        public let min: Double
        public let max: Double
        public let step: Double
        public let `default`: Double
    }
    public struct FileName: Codable, Sendable {
        public let maxLength: Int
        public let fallback: String
    }
    public let minChunk: Int
    public let maxChunk: Int
    public let terminators: String
    public let closers: String
    public let softBreaks: String
    public let bullets: String
    public let pauses: [String: Int]
    public let speed: Speed
    public let charsPerSecond: Double
    public let fileName: FileName
}

/// shared/engine.json: where the engine, the pronunciation data, the voices and the MP3 encoder come from.
public struct EngineSpec: Codable, Sendable {
    public struct Platform: Codable, Sendable {
        public let url: String
        public let sha256: String
        public let size: Int
        public let files: [String]
    }
    public struct Engine: Codable, Sendable {
        public let name: String
        public let version: String
        public let library: String
        public let platforms: [String: Platform]
    }
    public struct Espeak: Codable, Sendable {
        public let name: String
        public let repo: String
        public let revision: String
        public let folder: String
        public let files: [String]
    }
    public struct Voice: Codable, Sendable, Identifiable, Hashable {
        public let id: String
        public let label: String
        public let detail: String
        public let repo: String
        public let revision: String
        public let model: String
        public let config: String
        public let size: Int
        public let `default`: Bool
    }
    public struct HubLinks: Codable, Sendable {
        public let api: String
        public let file: String

        public func tree(repo: String, revision: String, path: String) -> String {
            fill(api, repo, revision, path)
        }
        public func download(repo: String, revision: String, path: String) -> String {
            fill(file, repo, revision, path)
        }
        private func fill(_ template: String, _ repo: String, _ revision: String, _ path: String) -> String {
            template.replacingOccurrences(of: "{repo}", with: repo)
                .replacingOccurrences(of: "{revision}", with: revision)
                .replacingOccurrences(of: "{path}", with: path)
        }
    }
    public struct Ffmpeg: Codable, Sendable {
        public let url: String
        public let sums: String
        public let asset: String
        public let executable: String
    }

    /// Reading text from pictures and PDFs: the Tesseract language data and the language choices.
    public struct Ocr: Codable, Sendable {
        public struct DataFile: Codable, Sendable {
            public let language: String
            public let file: String
            public let sha256: String
            public let size: Int
        }
        public struct Choice: Codable, Sendable, Identifiable, Hashable {
            public let id: String
            public let label: String
            public let `default`: Bool
            /// The Tesseract languages, like ["tam", "eng"] for "tam+eng".
            public var languages: [String] { id.split(separator: "+").map(String.init) }
        }
        public let name: String
        public let data: String
        public let dpi: Int
        public let maxSide: Int
        public let files: [DataFile]
        public let choices: [Choice]

        public var defaultChoice: Choice { choices.first { $0.default } ?? choices[0] }
        public func choice(id: String) -> Choice { choices.first { $0.id == id } ?? defaultChoice }
        public func file(for language: String) -> DataFile? { files.first { $0.language == language } }
        public func url(for file: DataFile) -> String { data.replacingOccurrences(of: "{file}", with: file.file) }
    }

    public let version: Int
    public let engine: Engine
    public let espeak: Espeak
    public let voices: [Voice]
    public let hub: HubLinks
    public let ffmpeg: [String: Ffmpeg]
    public let ocr: Ocr

    public var defaultVoice: Voice { voices.first { $0.default } ?? voices[0] }
    public func voice(id: String) -> Voice { voices.first { $0.id == id } ?? defaultVoice }
}

/// Everything in shared/, loaded once.
public struct SharedFiles: Sendable {
    public let directory: URL
    public let text: TextRules
    public let engine: EngineSpec
    public let strings: [String: [String: String]]

    public static func load(from dir: URL) throws -> SharedFiles {
        func read<T: Decodable>(_ name: String, as type: T.Type) throws -> T {
            try JSONDecoder().decode(T.self, from: Data(contentsOf: dir.appendingPathComponent(name)))
        }
        var strings: [String: [String: String]] = [:]
        for lang in ["en", "ta"] {
            strings[lang] = try read("strings/\(lang).json", as: [String: String].self)
        }
        return SharedFiles(
            directory: dir,
            text: try read("text.json", as: TextRules.self),
            engine: try read("engine.json", as: EngineSpec.self),
            strings: strings
        )
    }

    /// The shared/ folder: inside the app bundle, or (when run from the repo) the repo's own shared/.
    public static func locate(bundle: Bundle = .main) -> URL? {
        let fm = FileManager.default
        if let res = bundle.resourceURL?.appendingPathComponent("shared"),
           fm.fileExists(atPath: res.appendingPathComponent("text.json").path) {
            return res
        }
        var starts: [URL] = [URL(fileURLWithPath: fm.currentDirectoryPath)]
        if let exe = bundle.executableURL { starts.append(exe.deletingLastPathComponent()) }
        for start in starts {
            var dir = start
            for _ in 0..<8 {
                let candidate = dir.appendingPathComponent("shared")
                if fm.fileExists(atPath: candidate.appendingPathComponent("text.json").path) { return candidate }
                dir.deleteLastPathComponent()
            }
        }
        return nil
    }
}

/// Looks up UI text in shared/strings/<lang>.json and fills in {placeholders}.
public struct Strings: Sendable {
    public let table: [String: [String: String]]
    public let language: String

    public init(table: [String: [String: String]], language: String) {
        self.table = table
        self.language = table[language] == nil ? "en" : language
    }

    public func t(_ key: String, _ values: [String: String] = [:]) -> String {
        var s = table[language]?[key] ?? table["en"]?[key] ?? key
        for (name, value) in values { s = s.replacingOccurrences(of: "{\(name)}", with: value) }
        return s
    }
}
