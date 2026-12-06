import Foundation

/// A saved server the home list shows, with the scope its part of the list is built under: the
/// search, unless the search matched the server's own name or address, which shows all of it.
struct ShownHost: Identifiable {
    let host: SavedHost
    /// Nil until the hub has started the server's session.
    let session: ServerSession?
    let scope: ListScope

    var id: UUID { host.id }
}
