import Foundation

/// Where Kuralmark keeps its files. KURALMARK_HOME moves everything (used by the self-test).
enum Paths {
    static var home: URL {
        if let custom = ProcessInfo.processInfo.environment["KURALMARK_HOME"], !custom.isEmpty {
            return URL(fileURLWithPath: custom, isDirectory: true)
        }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Kuralmark", isDirectory: true)
    }

    static var defaultSaveFolder: URL {
        FileManager.default.urls(for: .musicDirectory, in: .userDomainMask)[0]
    }

    static func ensure(_ dir: URL) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    static var platformKey: String {
        #if arch(arm64)
        return "mac-arm64"
        #else
        return "mac-x64"
        #endif
    }
}
