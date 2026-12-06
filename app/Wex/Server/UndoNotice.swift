import Foundation

/// What the close notice shows: a close that can be undone, or the end of the undo history.
struct UndoNotice: Equatable {
    enum Kind: Equatable {
        /// A terminal closed; the server holds it.
        case terminal
        /// An undo found nothing held.
        case nothingToUndo
    }

    let kind: Kind
    /// The closed thing's name; spoken, not shown.
    var name = ""
    /// Differs between notices, so a new one restarts the timer of the one it replaces.
    let token = UUID()

    var message: String {
        switch kind {
        case .terminal: String(localized: "Terminal Closed")
        case .nothingToUndo: String(localized: "End of undo history")
        }
    }

    var canUndo: Bool { kind != .nothingToUndo }

    /// What VoiceOver reads for the notice: the message, then the name.
    var spokenLabel: String {
        name.isEmpty ? message : String(localized: "\(message): \(name)")
    }

    /// What VoiceOver announces when the notice appears.
    var announcement: String {
        canUndo ? String(localized: "\(message). Undo available.") : message
    }
}
