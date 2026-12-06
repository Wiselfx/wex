import Foundation
import WexProtocol

/// What the home list can fold shut: a host's sessions, a session's tabs, or a group of the
/// activity view.
enum FoldKey: Hashable {
    case host(UUID)
    case session(SessionKey)
    case group(host: UUID, state: Activity.State)
}
