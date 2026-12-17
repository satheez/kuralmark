import Foundation

enum AppError: LocalizedError {
    case message(String)
    var errorDescription: String? {
        switch self {
        case .message(let m): return m
        }
    }
}

/// Downloads one file to a temporary place, reporting progress.
final class FileDownloader: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private var continuation: CheckedContinuation<URL, Error>?
    private var progress: ((Double?) -> Void)?
    private var lastReport = Date.distantPast
    private let lock = NSLock()

    static func checkHTTP(_ response: URLResponse?, _ name: String) throws {
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw AppError.message("\(name): the server answered \(http.statusCode).")
        }
    }

    func download(_ url: URL, progress: @escaping (Double?) -> Void) async throws -> URL {
        self.progress = progress
        return try await withCheckedThrowingContinuation { c in
            lock.lock()
            continuation = c
            lock.unlock()
            var request = URLRequest(url: url)
            request.setValue(Downloads.userAgent, forHTTPHeaderField: "User-Agent")
            let session = URLSession(configuration: .ephemeral, delegate: self, delegateQueue: nil)
            session.downloadTask(with: request).resume()
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard Date().timeIntervalSince(lastReport) > 0.2 else { return }
        lastReport = Date()
        progress?(totalBytesExpectedToWrite > 0 ? Double(totalBytesWritten) / Double(totalBytesExpectedToWrite) : nil)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        do {
            try Self.checkHTTP(downloadTask.response, downloadTask.originalRequest?.url?.lastPathComponent ?? "download")
            let kept = FileManager.default.temporaryDirectory.appendingPathComponent("kuralmark-dl-\(UUID().uuidString)")
            try FileManager.default.moveItem(at: location, to: kept)
            finish(.success(kept))
        } catch {
            finish(.failure(error))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error { finish(.failure(error)) }
        session.finishTasksAndInvalidate()
    }

    private func finish(_ result: Result<URL, Error>) {
        lock.lock()
        let c = continuation
        continuation = nil
        lock.unlock()
        c?.resume(with: result)
    }
}

enum Downloads {
    static var userAgent: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
        return "Kuralmark/\(version)"
    }

    static func data(_ url: URL) async throws -> (Data, HTTPURLResponse?) {
        var request = URLRequest(url: url)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        return (data, response as? HTTPURLResponse)
    }
}
