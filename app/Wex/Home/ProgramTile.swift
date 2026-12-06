import Ghostty
import SwiftUI
import WexProtocol

/// The program's mark on a small rounded square with a thin edge.
struct ProgramTile: View {
    let block: BlockInfo

    private static let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
    /// The mark's share of the tile: it sits inside the edge with room around it.
    private static let markSize = HomeListMetrics.tileSize * 0.625

    var body: some View {
        ProgramIcon(block: block, size: Self.markSize)
            .frame(width: HomeListMetrics.tileSize, height: HomeListMetrics.tileSize)
            .background(.quaternary, in: Self.shape)
            .overlay { Self.shape.strokeBorder(.separator, lineWidth: 1) }
    }
}
