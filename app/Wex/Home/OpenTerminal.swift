import Foundation
import WexProtocol

/// A terminal to show: a block of one saved server. The home list pushes it.
struct OpenTerminal: Hashable {
    let host: UUID
    let block: BlockInfo
}
