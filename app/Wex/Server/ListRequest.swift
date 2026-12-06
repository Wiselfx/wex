import Foundation

/// A ``ListCommand`` asked for from a terminal; each request is distinct, so a repeat runs
/// again.
struct ListRequest: Hashable {
    let id = UUID()
    let command: ListCommand
}
