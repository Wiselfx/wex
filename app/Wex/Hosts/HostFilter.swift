import Foundation

/// Which saved servers the host list shows: all but the ones switched off, and optionally
/// only those that are connected. Stored as a string, for `@AppStorage`. Servers saved later
/// show until switched off.
struct HostFilter: Equatable, RawRepresentable {
    /// Servers the user switched off.
    var excluded: Set<UUID> = []
    var onlineOnly = false

    private struct Stored: Codable {
        var excluded: Set<UUID>
        var onlineOnly: Bool
    }

    init() {}

    init?(rawValue: String) {
        guard let stored = try? JSONDecoder().decode(Stored.self, from: Data(rawValue.utf8)) else { return nil }
        excluded = stored.excluded
        onlineOnly = stored.onlineOnly
    }

    var rawValue: String {
        let stored = Stored(excluded: excluded, onlineOnly: onlineOnly)
        return (try? JSONEncoder().encode(stored)).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }

    /// Whether `host` shows.
    func admits(_ host: SavedHost, isOnline: Bool) -> Bool {
        !excluded.contains(host.id) && (!onlineOnly || isOnline)
    }

    /// Whether `host` is switched on.
    func includes(_ host: SavedHost) -> Bool {
        !excluded.contains(host.id)
    }

    mutating func set(_ host: SavedHost, included: Bool) {
        if included {
            excluded.remove(host.id)
        } else {
            excluded.insert(host.id)
        }
    }

    /// Whether every one of `hosts` is switched on.
    func includesAll(_ hosts: [SavedHost]) -> Bool {
        hosts.allSatisfy(includes)
    }

    /// Whether `hosts` is not empty and every one is switched off.
    func excludesAll(_ hosts: [SavedHost]) -> Bool {
        !hosts.isEmpty && hosts.allSatisfy { !includes($0) }
    }

    /// Switches every one of `hosts` on or off.
    mutating func setAll(_ hosts: [SavedHost], included: Bool) {
        for host in hosts {
            set(host, included: included)
        }
    }
}
