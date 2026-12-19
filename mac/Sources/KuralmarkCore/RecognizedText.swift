import Foundation

/// Tidies the text that Tesseract reads from a picture or PDF before it goes into the editor
/// (the cases are in shared/tests/ocr.json).
public enum RecognizedText {
    static let pulli: Unicode.Scalar = "\u{0BCD}"
    static let zeroWidthNonJoiner: Unicode.Scalar = "\u{200C}"

    /// Drops the U+200C that Tesseract puts after every Tamil pulli, joins the lines of a paragraph with
    /// a space, keeps paragraphs (and pages) apart with a blank line, and shrinks runs of spaces to one.
    public static func clean(_ raw: String) -> String {
        var scalars: [Unicode.Scalar] = []
        var previous: Unicode.Scalar?
        var iterator = raw.unicodeScalars.makeIterator()
        while let s = iterator.next() {
            switch s {
            case "\r":
                scalars.append("\n")
            case "\n":
                if previous != "\r" { scalars.append("\n") }
            case "\u{0C}":
                scalars.append(contentsOf: ["\n", "\n"])
            case zeroWidthNonJoiner where previous == pulli:
                break
            default:
                scalars.append(s)
            }
            previous = s
        }
        var paragraphs: [String] = []
        var current: [String] = []
        for line in String(String.UnicodeScalarView(scalars)).split(separator: "\n", omittingEmptySubsequences: false) {
            let tidy = tidyLine(String(line))
            if tidy.isEmpty {
                if !current.isEmpty { paragraphs.append(current.joined(separator: " ")) }
                current = []
            } else {
                current.append(tidy)
            }
        }
        if !current.isEmpty { paragraphs.append(current.joined(separator: " ")) }
        return paragraphs.joined(separator: "\n\n")
    }

    /// Runs of spaces, tabs and no-break spaces become one space, and the ends are trimmed.
    static func tidyLine(_ line: String) -> String {
        var out = String.UnicodeScalarView()
        var inSpace = false
        for s in line.unicodeScalars {
            if s == " " || s == "\t" || s == "\u{00A0}" {
                inSpace = true
            } else {
                if inSpace && !out.isEmpty { out.append(" ") }
                inSpace = false
                out.append(s)
            }
        }
        return String(out)
    }

    /// The pages of a PDF (or a picture with several frames) as one text.
    public static func joinPages(_ pages: [String]) -> String {
        pages.map(clean).filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    /// Sinhala letters and no Tamil ones: Kuralmark shows such text but can't read it aloud.
    public static func sinhalaOnly(_ text: String) -> Bool {
        var sinhala = false
        for s in text.unicodeScalars {
            if (0x0B80...0x0BFF).contains(s.value) { return false }
            if (0x0D80...0x0DFF).contains(s.value) { sinhala = true }
        }
        return sinhala
    }

    /// How alike two texts are, from 0 to 1, ignoring how they are spaced (used by the self-test).
    public static func similarity(_ a: String, _ b: String) -> Double {
        let x = Array(a.split(whereSeparator: \.isWhitespace).joined(separator: " ").unicodeScalars)
        let y = Array(b.split(whereSeparator: \.isWhitespace).joined(separator: " ").unicodeScalars)
        if x.isEmpty || y.isEmpty { return x.isEmpty && y.isEmpty ? 1 : 0 }
        var row = Array(0...y.count)
        for i in 1...x.count {
            var diagonal = row[0]
            row[0] = i
            for j in 1...y.count {
                let above = row[j]
                row[j] = x[i - 1] == y[j - 1] ? diagonal : min(diagonal, above, row[j - 1]) + 1
                diagonal = above
            }
        }
        let distance = row[y.count]
        return 1 - Double(distance) / Double(max(x.count, y.count))
    }
}
