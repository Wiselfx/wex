import Foundation

/// A Wex server the user added, e.g. `https://box.tail1234.ts.net`.
struct SavedHost: Identifiable, Hashable, Codable {
    var id = UUID()
    var name: String
    var url: URL
}
