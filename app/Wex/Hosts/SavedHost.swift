import Foundation

/// A stored server address.
struct SavedHost: Identifiable, Hashable, Codable {
    var id = UUID()
    var name: String
    var url: URL
    /// Connect through the in-app tailnet node. Hosts stored before this field existed: true.
    var viaTailnet = true

    init(name: String, url: URL, viaTailnet: Bool) {
        self.name = name
        self.url = url
        self.viaTailnet = viaTailnet
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        url = try container.decode(URL.self, forKey: .url)
        viaTailnet = try container.decodeIfPresent(Bool.self, forKey: .viaTailnet) ?? true
    }
}
