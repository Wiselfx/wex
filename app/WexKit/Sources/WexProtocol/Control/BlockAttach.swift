/// `block.attach` parameters.
///
/// Pass the client's size whenever it is known: the server resizes before taking the
/// snapshot, so history streams in at the right width. (libghostty can't apply history
/// pages to a terminal whose width changed after its snapshot's READY point.)
public struct BlockAttach: Hashable, Sendable, Codable {
    public var block: BlockID
    public var size: TerminalSize?

    public init(block: BlockID, size: TerminalSize? = nil) {
        self.block = block
        self.size = size
    }
}
