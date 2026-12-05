import AppIntents
import Foundation

/// A saved server, for shortcuts.
struct HostEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Server"
    static let defaultQuery = HostQuery()

    let id: UUID
    let name: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }

    init(_ host: SavedHost) {
        id = host.id
        name = host.name
    }
}

struct HostQuery: EntityQuery {
    @MainActor
    func entities(for identifiers: [UUID]) async throws -> [HostEntity] {
        HostStore().hosts.filter { identifiers.contains($0.id) }.map(HostEntity.init)
    }

    @MainActor
    func suggestedEntities() async throws -> [HostEntity] {
        HostStore().hosts.map(HostEntity.init)
    }
}
