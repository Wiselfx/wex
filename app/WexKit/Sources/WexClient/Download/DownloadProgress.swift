#if !canImport(FoundationNetworking)
import Foundation

/// Reports a download's received fraction: learns the task when the session creates it and
/// reads its byte count every 100 ms until stopped.
final class DownloadProgress: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let total: UInt64
    private let report: (@Sendable (Double) -> Void)?
    private let lock = NSLock()
    private var poll: Task<Void, Never>?

    init(total: UInt64, report: (@Sendable (Double) -> Void)?) {
        self.total = total
        self.report = report
    }

    func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) {
        guard let report, total > 0 else { return }
        let total = Double(total)
        let poll = Task {
            while !Task.isCancelled {
                report(min(Double(task.countOfBytesReceived) / total, 1))
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
        lock.withLock { self.poll = poll }
    }

    func stop() {
        lock.withLock { poll }?.cancel()
    }
}
#endif
