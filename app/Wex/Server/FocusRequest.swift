import Foundation
import WexProtocol

/// A request to show a block (`wex focus`); each request is distinct, so a repeat shows the
/// block again.
struct FocusRequest: Hashable {
    let id = UUID()
    let block: BlockID
}
