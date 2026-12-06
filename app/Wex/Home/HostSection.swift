import SwiftUI

/// One saved server in the home list: its header and, unless folded, its sessions. The header
/// shows even before the server's session exists or connects. A search opens every host.
struct HostSection: View {
    let host: SavedHost
    /// Nil until the hub has started the host's session.
    let session: ServerSession?
    let scope: ListScope
    let trays: SwipeTrayController
    let space: Namespace.ID

    @Environment(HomeFolds.self) private var folds

    var body: some View {
        let isFolded = folds.isFolded(.host(host.id)) && !scope.isSearching
        VStack(spacing: 0) {
            HostHeader(host: host, session: session, isFolded: isFolded, toggle: toggle)
            if !isFolded, let session {
                HostContent(host: host, session: session, scope: scope, trays: trays, space: space)
            }
        }
    }

    private func toggle() {
        withAnimation(Motion.moving(Motion.fold)) { folds.toggle(.host(host.id)) }
    }
}
