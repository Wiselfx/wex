import UIKit

/// A file chosen for upload: a private copy in the app's temporary directory, and how its
/// upload is going.
struct Attachment: Identifiable, Equatable {
    enum Kind: Equatable {
        case image
        case file
    }

    enum State: Equatable {
        case waiting
        case uploading(Double)
        /// On the server at this path.
        case uploaded(String)
        case failed(String)
    }

    let id = UUID()
    let kind: Kind
    let name: String
    let file: URL
    let size: UInt64
    var thumbnail: UIImage?
    var state: State = .waiting

    var path: String? {
        if case let .uploaded(path) = state { path } else { nil }
    }

    var isFinished: Bool {
        switch state {
        case .uploaded, .failed: true
        case .waiting, .uploading: false
        }
    }

    /// Removes the local copy.
    func discard() {
        try? FileManager.default.removeItem(at: file.deletingLastPathComponent())
    }
}
