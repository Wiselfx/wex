/// One key of a key bar group, shown or hidden: a letter sent with Control (Shortcuts) or a
/// function key number (Function Keys).
struct KeyBarGroupItem: Codable, Equatable, Identifiable {
    var key: String
    var isShown: Bool
    var id: String { key }
}
