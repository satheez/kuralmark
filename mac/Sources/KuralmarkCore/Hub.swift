import CryptoKit
import Foundation

/// A file in a Hugging Face model's listing. Big files have an lfs part with their SHA-256;
/// small ones only have their git hash.
public struct HubEntry: Codable, Sendable {
    public struct Lfs: Codable, Sendable {
        public let oid: String?
        public let size: Int?
    }
    public let type: String
    public let oid: String
    public let size: Int?
    public let path: String
    public let lfs: Lfs?
}

public struct ExpectedHash: Equatable, Sendable {
    public let algorithm: String  // "sha256" or "git-sha1"
    public let value: String

    public init(algorithm: String, value: String) {
        self.algorithm = algorithm
        self.value = value
    }
}

public enum Hub {
    public static func expected(_ e: HubEntry) -> ExpectedHash {
        if let oid = e.lfs?.oid, oid.count == 64 { return ExpectedHash(algorithm: "sha256", value: oid) }
        return ExpectedHash(algorithm: "git-sha1", value: e.oid)
    }

    public static func parseTree(_ data: Data) throws -> [HubEntry] {
        try JSONDecoder().decode([HubEntry].self, from: data)
    }

    static func hex<D: Sequence>(_ digest: D) -> String where D.Element == UInt8 {
        digest.map { String(format: "%02x", $0) }.joined()
    }

    public static func gitBlobSha1(_ data: Data) -> String {
        var hasher = Insecure.SHA1()
        hasher.update(data: Data("blob \(data.count)\0".utf8))
        hasher.update(data: data)
        return hex(hasher.finalize())
    }

    public static func sha256(of file: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty { hasher.update(data: chunk) }
        return hex(hasher.finalize())
    }

    /// The file's hash in the form Hugging Face lists it.
    public static func hash(_ algorithm: String, of file: URL) throws -> String {
        if algorithm == "sha256" { return try sha256(of: file) }
        let size = (try FileManager.default.attributesOfItem(atPath: file.path)[.size] as? NSNumber)?.intValue ?? 0
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hasher = Insecure.SHA1()
        hasher.update(data: Data("blob \(size)\0".utf8))
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty { hasher.update(data: chunk) }
        return hex(hasher.finalize())
    }
}
