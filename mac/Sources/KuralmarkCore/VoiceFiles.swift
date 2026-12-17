import Foundation

/// Turns a Piper voice (an .onnx model and its .onnx.json) into what sherpa-onnx reads: a tokens.txt file,
/// and the model with a few lines of information added to its end. The Windows app does the same.
public enum VoiceFiles {
    public struct Metadata: Equatable, Sendable {
        public let key: String
        public let value: String

        public init(_ key: String, _ value: String) {
            self.key = key
            self.value = value
        }
    }

    public static func parse(_ data: Data) throws -> [String: Any] {
        guard let config = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return config
    }

    /// "symbol id" on each line, ordered by id, from the voice's phoneme_id_map.
    public static func tokensFile(_ config: [String: Any]) -> String {
        guard let map = config["phoneme_id_map"] as? [String: Any] else { return "" }
        var rows: [(symbol: String, scalars: [UInt32], id: Int64)] = []
        for (symbol, value) in map {
            guard let ids = value as? [Any], let first = ids.first as? NSNumber else { continue }
            if symbol.unicodeScalars.contains(where: { $0 == "\n" || $0 == "\r" }) { continue }
            rows.append((symbol, symbol.unicodeScalars.map(\.value), first.int64Value))
        }
        rows.sort { a, b in
            if a.id != b.id { return a.id < b.id }
            return a.scalars.lexicographicallyPrecedes(b.scalars)
        }
        var out = ""
        for row in rows { out += "\(row.symbol) \(row.id)\n" }
        return out
    }

    static func value(_ config: [String: Any], _ path: String...) -> String? {
        var current: Any = config
        for key in path {
            guard let object = current as? [String: Any], let next = object[key] else { return nil }
            current = next
        }
        if let s = current as? String { return s }
        if let n = current as? NSNumber { return n.stringValue }
        return nil
    }

    /// The model information sherpa-onnx reads to treat a Piper voice as one.
    public static func metadata(_ config: [String: Any]) -> [Metadata] {
        [
            Metadata("model_type", "vits"),
            Metadata("comment", "piper"),
            Metadata("language", value(config, "language", "name_english") ?? "Tamil"),
            Metadata("voice", value(config, "espeak", "voice") ?? "ta"),
            Metadata("has_espeak", "1"),
            Metadata("n_speakers", value(config, "num_speakers") ?? "1"),
            Metadata("sample_rate", value(config, "audio", "sample_rate") ?? "22050"),
        ]
    }

    static func varint(_ out: inout [UInt8], _ value: Int) {
        var n = value
        while n >= 0x80 {
            out.append(UInt8((n & 0x7f) | 0x80))
            n >>= 7
        }
        out.append(UInt8(n))
    }

    /// Bytes to append to an .onnx file so it carries metadata_props (field 14 of ModelProto).
    /// A protobuf message read to its end takes fields in any order, so appending is enough.
    public static func metadataBytes(_ pairs: [Metadata]) -> [UInt8] {
        var out: [UInt8] = []
        for pair in pairs {
            let k = Array(pair.key.utf8)
            let v = Array(pair.value.utf8)
            var entry: [UInt8] = [0x0a]
            varint(&entry, k.count)
            entry += k
            entry.append(0x12)
            varint(&entry, v.count)
            entry += v
            out.append(0x72)
            varint(&out, entry.count)
            out += entry
        }
        return out
    }

    /// The voice's own speaking settings, or Piper's usual ones.
    public static func inference(_ config: [String: Any]) -> (noise: Float, noiseW: Float, length: Float) {
        let inf = config["inference"] as? [String: Any] ?? [:]
        func number(_ key: String, _ fallback: Float) -> Float {
            (inf[key] as? NSNumber)?.floatValue ?? fallback
        }
        return (number("noise_scale", 0.667), number("noise_w", 0.8), number("length_scale", 1))
    }

    /// Writes tokens.txt and adds the information sherpa-onnx looks for to the end of model.onnx.
    public static func prepare(folder: URL) throws {
        let config = try parse(Data(contentsOf: folder.appendingPathComponent("voice.json")))
        try Data(tokensFile(config).utf8).write(to: folder.appendingPathComponent("tokens.txt"))
        let model = try FileHandle(forWritingTo: folder.appendingPathComponent("model.onnx"))
        defer { try? model.close() }
        _ = try model.seekToEnd()
        try model.write(contentsOf: Data(metadataBytes(metadata(config))))
    }
}
