import XCTest
@testable import KuralmarkCore

/// Runs the cases in shared/tests. The Windows tests run the same files, so both apps behave alike.
final class SharedCasesTests: XCTestCase {
    static let repo = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    static let shared = repo.appendingPathComponent("shared")

    var files: SharedFiles!

    override func setUpWithError() throws {
        files = try SharedFiles.load(from: Self.shared)
    }

    func json(_ name: String) throws -> Any {
        try JSONSerialization.jsonObject(with: Data(contentsOf: Self.shared.appendingPathComponent("tests/\(name)")))
    }

    func double(_ v: Any) -> Double { (v as! NSNumber).doubleValue }
    func int(_ v: Any) -> Int { (v as! NSNumber).intValue }

    func testChunks() throws {
        for case let c as [String: Any] in try json("chunks.json") as! [Any] {
            let want = (c["chunks"] as! [[String: Any]]).map { Chunk(text: $0["text"] as! String, pauseMs: int($0["pause"]!)) }
            let got = TextRulesEngine.chunks(c["text"] as! String, files.text)
            XCTAssertEqual(got, want, c["name"] as! String)
        }
    }

    func testFileNames() throws {
        for case let c as [String: Any] in try json("filenames.json") as! [Any] {
            XCTAssertEqual(TextRulesEngine.suggestFileName(c["text"] as! String, files.text), c["name"] as! String)
        }
    }

    func testSpeed() throws {
        let s = try json("speed.json") as! [String: Any]
        for case let c as [Any] in s["clamp"] as! [Any] {
            XCTAssertEqual(TextRulesEngine.clampSpeed(double(c[0]), files.text), double(c[1]), "\(c[0])")
        }
        for case let c as [Any] in s["labels"] as! [Any] {
            XCTAssertEqual(TextRulesEngine.speedLabel(double(c[0]), files.text), c[1] as! String)
        }
        for case let c as [String: Any] in s["estimate"] as! [Any] {
            XCTAssertEqual(TextRulesEngine.estimateSeconds(c["text"] as! String, speed: double(c["speed"]!), files.text),
                           int(c["seconds"]!), c["text"] as! String)
        }
        XCTAssertEqual(TextRulesEngine.clampSpeed(.nan, files.text), files.text.speed.default)
    }

    func testVoice() throws {
        let v = try json("voice.json") as! [String: Any]
        let config = v["config"] as! [String: Any]
        XCTAssertEqual(VoiceFiles.tokensFile(config), v["tokens"] as! String)
        let want = (v["metadata"] as! [[String]]).map { VoiceFiles.Metadata($0[0], $0[1]) }
        XCTAssertEqual(VoiceFiles.metadata(config), want)
        XCTAssertEqual(Hub.hex(VoiceFiles.metadataBytes(want)), v["metadataHex"] as! String)
        let inference = VoiceFiles.inference(config)
        XCTAssertEqual(inference.noise, 0.667)
        XCTAssertEqual(inference.noiseW, 0.8)
        XCTAssertEqual(inference.length, 1)
    }

    func testAudioRules() throws {
        let a = try json("audio.json") as! [String: Any]
        for case let c as [Any] in a["pcm16"] as! [Any] {
            XCTAssertEqual(Int(AudioRules.toPcm16(double(c[0]))), int(c[1]), "\(c[0])")
        }
        for case let c as [Any] in a["silence"] as! [Any] {
            XCTAssertEqual(AudioRules.silenceSamples(sampleRate: int(c[0]), ms: int(c[1])), int(c[2]))
        }
        for case let c as [String: Any] in a["upsample"] as! [Any] {
            let input = (c["in"] as! [NSNumber]).map(\.floatValue)
            let output = (c["out"] as! [NSNumber]).map(\.floatValue)
            XCTAssertEqual(AudioRules.upsample2x(input), output)
        }
        for case let c as [String: Any] in a["header"] as! [Any] {
            let header = AudioRules.wavHeader(sampleRate: int(c["sampleRate"]!), samples: int(c["samples"]!))
            XCTAssertEqual(Hub.hex(header), c["hex"] as! String)
        }
    }

    func testWavWriterMatchesHeader() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("kuralmark-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: url) }
        let writer = try WavWriter(url: url, sampleRate: 22050)
        try writer.write([0, 0.5, -1])
        try writer.writeSilence(ms: 1)
        try writer.close()
        let bytes = try Data(contentsOf: url)
        let n = 3 + AudioRules.silenceSamples(sampleRate: 22050, ms: 1)
        XCTAssertEqual(bytes.prefix(44), AudioRules.wavHeader(sampleRate: 22050, samples: n))
        XCTAssertEqual(bytes.count, 44 + n * 2)
        XCTAssertEqual(Int16(bitPattern: UInt16(bytes[46]) | UInt16(bytes[47]) << 8), 16384)
    }

    func testHubHashes() throws {
        let h = try json("hub.json") as! [String: Any]
        for case let c as [String: Any] in h["blobs"] as! [Any] {
            XCTAssertEqual(Hub.gitBlobSha1(Data((c["text"] as! String).utf8)), c["sha1"] as! String)
        }
        for case let c as [String: Any] in h["entries"] as! [Any] {
            let entry = try JSONDecoder().decode(HubEntry.self, from: JSONSerialization.data(withJSONObject: c["entry"]!))
            let e = c["expected"] as! [String: String]
            XCTAssertEqual(Hub.expected(entry), ExpectedHash(algorithm: e["algorithm"]!, value: e["value"]!))
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("kuralmark-\(UUID().uuidString).txt")
        defer { try? FileManager.default.removeItem(at: url) }
        try Data("hello\n".utf8).write(to: url)
        XCTAssertEqual(try Hub.hash("git-sha1", of: url), "ce013625030ba8dba906f756967f9e9ca394464a")
    }

    func testSharedFilesLoad() throws {
        XCTAssertEqual(files.engine.defaultVoice.id, "valli")
        XCTAssertEqual(files.engine.voice(id: "kumaran").id, "kumaran")
        XCTAssertEqual(files.text.pauses["paragraph"], 700)
        let strings = Strings(table: files.strings, language: "ta")
        XCTAssertEqual(strings.language, "ta")
        XCTAssertTrue(strings.t("play.progress", ["current": "3", "total": "9"]).contains("3"))
        XCTAssertEqual(Strings(table: files.strings, language: "fr").t("app.name"), "Kuralmark")
    }

    func testRecognizedText() throws {
        let c = try json("ocr.json") as! [String: Any]
        for case let x as [String: Any] in c["clean"] as! [Any] {
            XCTAssertEqual(RecognizedText.clean(x["raw"] as! String), x["text"] as! String, x["name"] as! String)
        }
        for case let x as [String: Any] in c["pages"] as! [Any] {
            XCTAssertEqual(RecognizedText.joinPages(x["pages"] as! [String]), x["text"] as! String, x["name"] as! String)
        }
        for case let x as [Any] in c["sinhalaOnly"] as! [Any] {
            XCTAssertEqual(RecognizedText.sinhalaOnly(x[0] as! String), x[1] as! Bool, x[0] as! String)
        }
        XCTAssertEqual(RecognizedText.similarity("அகர முதல", "அகர  முதல"), 1)
        XCTAssertEqual(RecognizedText.similarity("abcd", "abxd"), 0.75, accuracy: 0.0001)
        XCTAssertEqual(RecognizedText.similarity("", "a"), 0)
        XCTAssertEqual(files.engine.ocr.defaultChoice.languages, ["tam", "eng"])
        for choice in files.engine.ocr.choices {
            for language in choice.languages { XCTAssertNotNil(files.engine.ocr.file(for: language), choice.id) }
        }
    }
}
