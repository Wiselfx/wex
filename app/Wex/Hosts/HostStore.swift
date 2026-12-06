import Foundation
import Observation

/// Saved servers, persisted in user defaults.
@MainActor
@Observable
final class HostStore {
    private(set) var hosts: [SavedHost]
    private let defaults: UserDefaults
    private static let key = "savedHosts"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.key),
           let saved = try? JSONDecoder().decode([SavedHost].self, from: data) {
            hosts = saved
        } else {
            hosts = []
        }
    }

    func add(_ host: SavedHost) {
        hosts.append(host)
        save()
    }

    func update(_ host: SavedHost) {
        guard let index = hosts.firstIndex(where: { $0.id == host.id }) else { return }
        hosts[index] = host
        save()
    }

    func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        hosts.move(fromOffsets: source, toOffset: destination)
        save()
    }

    func remove(atOffsets offsets: IndexSet) {
        hosts.remove(atOffsets: offsets)
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(hosts) {
            defaults.set(data, forKey: Self.key)
        }
    }
}
