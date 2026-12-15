import Foundation

/// URLSession delivers chunk progress; only report percentage changes to the UI.
final class UpdateDownloadProgress: NSObject, URLSessionDownloadDelegate {
    private let onProgress: ((Double) -> Void)?
    private var lastPercent = -1
    private let lock = NSLock()

    init(onProgress: ((Double) -> Void)?) { self.onProgress = onProgress }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                    totalBytesExpectedToWrite: Int64) {
        guard totalBytesExpectedToWrite > 0 else { return }
        let percent = min(99, Int(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite) * 100))
        lock.lock()
        let changed = percent > lastPercent
        if changed { lastPercent = percent }
        lock.unlock()
        if changed { onProgress?(Double(percent) / 100) }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {}
}
