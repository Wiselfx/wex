import Foundation
import WexProtocol

/// A session of one saved server. Session ids are the server's own, so two servers may repeat one.
struct SessionKey: Hashable {
    let host: UUID
    let session: SessionID
}
