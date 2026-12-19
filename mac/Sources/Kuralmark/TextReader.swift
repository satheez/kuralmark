import AppKit
import CTesseract
import Foundation
import ImageIO
import KuralmarkCore
import PDFKit
import UniformTypeIdentifiers

/// Reads the text in a picture or a PDF with Tesseract, which is built into the app
/// (Contents/Frameworks/libtesseract.dylib), using the language data that Setup downloads.
final class TextReader {
    /// Which page is being read, and how many there are.
    typealias Progress = @Sendable (_ page: Int, _ pages: Int) -> Void

    static var library: URL? {
        Bundle.main.privateFrameworksURL?.appendingPathComponent("libtesseract.dylib")
    }

    /// Pictures and PDFs that Kuralmark reads text from (everything else opens as text).
    static func canRead(_ url: URL) -> Bool {
        guard let type = UTType(filenameExtension: url.pathExtension.lowercased()) else { return false }
        return type.conforms(to: .image) || type.conforms(to: .pdf)
    }

    static func loadLibrary() throws {
        guard let path = library, FileManager.default.fileExists(atPath: path.path) else {
            throw AppError.message("This copy of Kuralmark was built without its text-reading library.")
        }
        var error = [CChar](repeating: 0, count: 512)
        guard ko_load(path.path, &error, Int32(error.count)) == 1 else {
            throw AppError.message(String(cString: error))
        }
    }

    private let reader: OpaquePointer
    private let dpi: Int
    private let maxSide: Int

    /// `languages` is a Tesseract choice like "tam+eng", with its .traineddata files in `dataFolder`.
    init(languages: String, dataFolder: URL, dpi: Int, maxSide: Int) throws {
        try Self.loadLibrary()
        guard let r = ko_create(dataFolder.path, languages) else {
            throw AppError.message("The text-reading data for \(languages) couldn't be loaded.")
        }
        reader = r
        self.dpi = dpi
        self.maxSide = maxSide
    }

    deinit { ko_destroy(reader) }

    /// The text of every page, tidied (RecognizedText.joinPages). Stops between pages when the task is cancelled.
    func read(_ url: URL, progress: Progress) throws -> String {
        var pages: [String] = []
        if UTType(filenameExtension: url.pathExtension.lowercased())?.conforms(to: .pdf) == true {
            guard let document = PDFDocument(url: url) else {
                throw AppError.message("This PDF couldn't be opened.")
            }
            if document.isLocked { throw AppError.message("This PDF is locked with a password.") }
            for i in 0..<document.pageCount {
                try Task.checkCancellation()
                progress(i, document.pageCount)
                guard let page = document.page(at: i) else { continue }
                pages.append(try read(pixels: render(page)))
            }
        } else {
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
                throw AppError.message("This picture couldn't be opened.")
            }
            // A TIFF can hold several scanned pages; other pictures are read once.
            let isTiff = CGImageSourceGetType(source).map { UTType($0 as String)?.conforms(to: .tiff) == true } ?? false
            let count = isTiff ? max(CGImageSourceGetCount(source), 1) : 1
            for i in 0..<count {
                try Task.checkCancellation()
                progress(i, count)
                pages.append(try read(pixels: picture(source, index: i)))
            }
        }
        return RecognizedText.joinPages(pages)
    }

    // MARK: - Pixels

    /// 8-bit grey pixels on white.
    struct Grey {
        let width: Int
        let height: Int
        var bytes: [UInt8]
        let dpi: Int
    }

    private func read(pixels: Grey) throws -> String {
        try pixels.bytes.withUnsafeBufferPointer { buffer in
            guard let text = ko_read(reader, buffer.baseAddress, Int32(pixels.width), Int32(pixels.height),
                                     Int32(pixels.width), Int32(pixels.dpi)) else {
                throw AppError.message("The text couldn't be read.")
            }
            defer { ko_free_text(text) }
            return String(cString: text)
        }
    }

    private func greyContext(width: Int, height: Int) -> (CGContext, UnsafeMutablePointer<UInt8>)? {
        let data = UnsafeMutablePointer<UInt8>.allocate(capacity: width * height)
        guard let context = CGContext(data: data, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else {
            data.deallocate()
            return nil
        }
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.interpolationQuality = .high
        return (context, data)
    }

    private func grey(width: Int, height: Int, dpi: Int, draw: (CGContext) -> Void) throws -> Grey {
        guard width > 0, height > 0, let (context, data) = greyContext(width: width, height: height) else {
            throw AppError.message("This page is empty.")
        }
        defer { data.deallocate() }
        draw(context)
        return Grey(width: width, height: height, bytes: Array(UnsafeBufferPointer(start: data, count: width * height)), dpi: dpi)
    }

    /// One frame of a picture, turned the right way up (as a camera recorded it) and made smaller if huge.
    private func picture(_ source: CGImageSource, index: Int) throws -> Grey {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxSide,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, index, options as CFDictionary) else {
            throw AppError.message("This picture couldn't be opened.")
        }
        let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
        let stated = (properties?[kCGImagePropertyDPIWidth] as? NSNumber)?.intValue ?? 0
        // Pictures often say 72 dpi whatever they hold; Tesseract does better with its usual guess then.
        let dpi = stated >= 150 ? stated : self.dpi
        return try grey(width: image.width, height: image.height, dpi: dpi) { context in
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
    }

    /// A PDF page drawn at the reading resolution, turned the way the PDF says.
    private func render(_ page: PDFPage) throws -> Grey {
        let box = page.bounds(for: .mediaBox)
        let turned = (page.rotation / 90) % 2 != 0
        let points = turned ? CGSize(width: box.height, height: box.width) : box.size
        var scale = CGFloat(dpi) / 72
        let longest = max(points.width, points.height) * scale
        if longest > CGFloat(maxSide) { scale *= CGFloat(maxSide) / longest }
        let width = Int((points.width * scale).rounded())
        let height = Int((points.height * scale).rounded())
        guard let pdfPage = page.pageRef else { throw AppError.message("This page couldn't be read.") }
        return try grey(width: width, height: height, dpi: Int((scale * 72).rounded())) { context in
            context.scaleBy(x: scale, y: scale)
            // Fits the page (turned as the PDF says) into a rectangle of its own size, so only the turn applies.
            context.concatenate(pdfPage.getDrawingTransform(.mediaBox, rect: CGRect(origin: .zero, size: points),
                                                            rotate: 0, preserveAspectRatio: true))
            context.drawPDFPage(pdfPage)
        }
    }
}
