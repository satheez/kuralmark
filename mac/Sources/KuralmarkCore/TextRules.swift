import Foundation

/// One part of the text, read in one go, and the silence after it.
public struct Chunk: Equatable, Sendable {
    public let text: String
    public let pauseMs: Int

    public init(text: String, pauseMs: Int) {
        self.text = text
        self.pauseMs = pauseMs
    }
}

/// The text rules in shared/text.json. scripts/check-shared.mjs and the Windows app have the same rules,
/// and shared/tests/*.json holds the cases every version must agree on. Lengths count Unicode code points.
public enum TextRulesEngine {
    typealias Scalars = [Unicode.Scalar]

    enum Kind: Int {
        case sentence = 0, line, paragraph, end

        var name: String {
            switch self {
            case .sentence: return "sentence"
            case .line: return "line"
            case .paragraph: return "paragraph"
            case .end: return "end"
            }
        }
    }

    struct Unit {
        var text: Scalars
        var kind: Kind
    }

    static let space: Unicode.Scalar = " "
    static let newline: Unicode.Scalar = "\n"

    public static func isMark(_ s: Unicode.Scalar) -> Bool {
        switch s.properties.generalCategory {
        case .nonspacingMark, .spacingMark, .enclosingMark: return true
        default: return false
        }
    }

    public static func isWordChar(_ s: Unicode.Scalar) -> Bool {
        switch s.properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter,
             .decimalNumber, .letterNumber, .otherNumber:
            return true
        default:
            return false
        }
    }

    static func isSpaceLike(_ s: Unicode.Scalar) -> Bool {
        switch s.value {
        case 0x09, 0x0B, 0x0C, 0xA0, 0x1680, 0x2000...0x200A, 0x2028, 0x2029, 0x202F, 0x205F, 0x3000: return true
        default: return false
        }
    }

    static func scalars(_ s: String) -> Scalars { Array(s.unicodeScalars) }

    static func string<S: Sequence>(_ s: S) -> String where S.Element == Unicode.Scalar {
        var view = String.UnicodeScalarView()
        view.append(contentsOf: s)
        return String(view)
    }

    static func trim(_ s: Scalars, _ c: Unicode.Scalar) -> Scalars {
        var start = 0
        var end = s.count
        while start < end && s[start] == c { start += 1 }
        while end > start && s[end - 1] == c { end -= 1 }
        return Array(s[start..<end])
    }

    static func set(_ s: String) -> Set<Unicode.Scalar> { Set(s.unicodeScalars) }

    public static func length(_ s: String) -> Int { s.unicodeScalars.count }

    /// Line endings become \n, every other kind of space becomes a plain space, invisible characters go,
    /// runs of spaces shrink to one and each line is trimmed.
    public static func normalize(_ text: String) -> String { string(normalized(scalars(text))) }

    static func normalized(_ text: Scalars) -> Scalars {
        var cleaned: Scalars = []
        cleaned.reserveCapacity(text.count)
        var afterCR = false
        for s in text {
            if s == "\n" && afterCR { afterCR = false; continue }
            afterCR = false
            if s == "\r" { cleaned.append(newline); afterCR = true; continue }
            if s.value == 0xFEFF || s.value == 0x200B { continue }
            cleaned.append(isSpaceLike(s) ? space : s)
        }
        var out: Scalars = []
        out.reserveCapacity(cleaned.count)
        var first = true
        for line in cleaned.split(separator: newline, omittingEmptySubsequences: false) {
            if !first { out.append(newline) }
            first = false
            var l: Scalars = []
            for s in line where !(s == space && l.last == space) { l.append(s) }
            out.append(contentsOf: trim(l, space))
        }
        return out
    }

    static func lines(_ text: Scalars) -> [Scalars] {
        text.split(separator: newline, omittingEmptySubsequences: false).map { Array($0) }
    }

    static func stripBullet(_ line: Scalars, _ r: TextRules) -> Scalars {
        let bullets = set(r.bullets)
        var i = 0
        while true {
            var j = i
            while j < line.count && bullets.contains(line[j]) { j += 1 }
            if j == i || j >= line.count || line[j] != space { break }
            i = j + 1
        }
        return Array(line[i...])
    }

    static func sentences(_ line: Scalars, _ r: TextRules) -> [Scalars] {
        let terminators = set(r.terminators)
        let closers = set(r.closers)
        var out: [Scalars] = []
        var start = 0
        var i = 0
        while i < line.count {
            if terminators.contains(line[i]) {
                var j = i + 1
                while j < line.count && (terminators.contains(line[j]) || closers.contains(line[j])) { j += 1 }
                if j == line.count || line[j] == space {
                    out.append(trim(Array(line[start..<j]), space))
                    start = j
                    i = j
                    continue
                }
            }
            i += 1
        }
        let rest = trim(Array(line[start...]), space)
        if !rest.isEmpty { out.append(rest) }
        return out.filter { !$0.isEmpty }
    }

    /// Cuts a piece longer than maxChunk after its last , ; or :, else at its last space, else just before
    /// maxChunk without separating a vowel sign from its letter.
    static func splitLong(_ text: Scalars, _ r: TextRules) -> [Scalars] {
        let soft = set(r.softBreaks)
        var pieces: [Scalars] = []
        var cps = text
        while cps.count > r.maxChunk {
            var cut = -1
            var i = r.maxChunk - 1
            while i > 0 { if soft.contains(cps[i]) { cut = i + 1; break }; i -= 1 }
            if cut < 0 {
                i = r.maxChunk - 1
                while i > 0 { if cps[i] == space { cut = i; break }; i -= 1 }
            }
            if cut < 0 {
                cut = r.maxChunk
                while cut > 1 && isMark(cps[cut]) { cut -= 1 }
            }
            pieces.append(trim(Array(cps[..<cut]), space))
            cps = trim(Array(cps[cut...]), space)
        }
        if !cps.isEmpty { pieces.append(cps) }
        return pieces
    }

    public static func chunks(_ text: String, _ r: TextRules) -> [Chunk] {
        var paragraphs: [[Scalars]] = []
        var current: [Scalars] = []
        for line in lines(normalized(scalars(text))) {
            if line.isEmpty {
                if !current.isEmpty { paragraphs.append(current) }
                current = []
            } else {
                current.append(line)
            }
        }
        if !current.isEmpty { paragraphs.append(current) }

        var units: [Unit] = []
        for paragraph in paragraphs {
            for (l, line) in paragraph.enumerated() {
                let ss = sentences(stripBullet(line, r), r)
                for (s, sentence) in ss.enumerated() {
                    let kind: Kind = s < ss.count - 1 ? .sentence : (l < paragraph.count - 1 ? .line : .paragraph)
                    let pieces = splitLong(sentence, r)
                    for (k, piece) in pieces.enumerated() {
                        units.append(Unit(text: piece, kind: k == pieces.count - 1 ? kind : .sentence))
                    }
                }
            }
        }

        var kept: [Unit] = []
        for u in units {
            if u.text.contains(where: isWordChar) {
                kept.append(u)
            } else if let last = kept.last, u.kind.rawValue > last.kind.rawValue {
                kept[kept.count - 1].kind = u.kind
            }
        }

        var result: [Unit] = []
        for u in kept {
            if let last = result.last, last.kind == .sentence {
                let a = last.text.count
                let b = u.text.count
                if a < r.minChunk && a + 1 + b <= r.maxChunk {
                    result[result.count - 1].text = last.text + [space] + u.text
                    result[result.count - 1].kind = u.kind
                    continue
                }
            }
            result.append(u)
        }
        if !result.isEmpty { result[result.count - 1].kind = .end }
        return result.map { Chunk(text: string($0.text), pauseMs: r.pauses[$0.kind.name] ?? 0) }
    }

    public static func clampSpeed(_ x: Double, _ r: TextRules) -> Double {
        guard x.isFinite else { return r.speed.default }
        let c = Swift.min(r.speed.max, Swift.max(r.speed.min, x))
        let steps = (c / r.speed.step).rounded(.toNearestOrAwayFromZero)
        return (steps * r.speed.step * 100).rounded(.toNearestOrAwayFromZero) / 100
    }

    public static func speedLabel(_ x: Double, _ r: TextRules) -> String {
        var s = String(format: "%.2f", clampSpeed(x, r))
        while s.hasSuffix("0") { s.removeLast() }
        if s.hasSuffix(".") { s.removeLast() }
        return s + "×"
    }

    /// Seconds of speech, counting letters, digits and signs but not spaces or punctuation.
    public static func estimateSeconds(_ text: String, speed: Double, _ r: TextRules) -> Int {
        let n = text.unicodeScalars.filter { isWordChar($0) || isMark($0) }.count
        if n == 0 { return 0 }
        return Int((Double(n) / r.charsPerSecond / clampSpeed(speed, r)).rounded(.up))
    }

    public static func suggestFileName(_ text: String, _ r: TextRules) -> String {
        let first = lines(normalized(scalars(text)))
            .map { stripBullet($0, r) }
            .first { $0.contains(where: isWordChar) } ?? []
        let mapped: Scalars = first.map { isWordChar($0) || isMark($0) || $0 == "-" ? $0 : space }
        let cleaned = trim(trim(trim(normalized(mapped), space), "-"), space)
        var output: Scalars = []
        let words = cleaned.split(separator: space, omittingEmptySubsequences: true).map { Array($0) }
        for word in words {
            let candidate = output.isEmpty ? word : output + [space] + word
            if candidate.count <= r.fileName.maxLength {
                output = candidate
                continue
            }
            if output.isEmpty {
                var cut = r.fileName.maxLength
                while cut > 1 && isMark(word[cut]) { cut -= 1 }
                output = Array(word[..<cut])
            }
            break
        }
        return output.isEmpty ? r.fileName.fallback : string(output)
    }
}
