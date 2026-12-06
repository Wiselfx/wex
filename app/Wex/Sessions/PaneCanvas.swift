import SwiftUI
import UniformTypeIdentifiers
import WexProtocol

/// A window's panes side by side as its layout places them (wide screens). Dividers
/// between panes resize them; a pane's header focuses, zooms, and drags it onto another
/// pane to swap or move it. A zoomed pane fills the canvas; the others stay connected
/// underneath. Panes other than the focused one are dimmed.
struct PaneCanvas<Pane: View>: View {
    let window: WindowView
    let focused: BlockID
    let title: (BlockID) -> String
    let act: (PaneAction) -> Void
    let resize: (LayoutDivider, Double) async -> Void
    @ViewBuilder let pane: (BlockID) -> Pane

    /// Ratios of dividers being dragged, or sent and not yet in the layout.
    @State private var ratios: [SplitID: Double] = [:]
    @State private var dropZones: [BlockID: PaneDropZone] = [:]

    static var gap: CGFloat { 6 }
    private static var corner: CGFloat { 10 }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let isSplit = window.layout.blocks.count > 1
            let zoomed = window.zoomedBlock
            let gap = isSplit ? Self.gap : 0
            let geometry = LayoutGeometry(
                window.layout, width: size.width, height: size.height, gap: gap, ratios: ratios
            )
            ZStack(alignment: .topLeading) {
                ForEach(geometry.panes) { item in
                    let isZoomed = item.block == zoomed
                    let isHidden = zoomed != nil && !isZoomed
                    let frame = isZoomed ? CGRect(origin: .zero, size: size) : item.rect.cgRect
                    tile(item.block, size: frame.size, showsHeader: isSplit, isZoomed: isZoomed)
                        .frame(width: frame.width, height: frame.height)
                        .position(x: frame.midX, y: frame.midY)
                        .opacity(isHidden ? 0 : 1)
                        .allowsHitTesting(!isHidden)
                        .accessibilityHidden(isHidden)
                        .zIndex(isZoomed ? 1 : 0)
                }
                if zoomed == nil {
                    ForEach(geometry.dividers) { divider in
                        SplitHandle(divider: divider, gap: gap, dragging: ratio(of: divider)) { ratio in
                            commit(divider, ratio)
                        }
                    }
                }
            }
            .coordinateSpace(.named(PaneCanvasSpace.name))
        }
        .background(Color(uiColor: .secondarySystemBackground))
        .animation(Motion.moving(.snappy(duration: 0.3)), value: window.layout)
        .animation(Motion.moving(.snappy(duration: 0.3)), value: window.zoomedBlock)
    }

    private func tile(_ block: BlockID, size: CGSize, showsHeader: Bool, isZoomed: Bool) -> some View {
        let isFocused = block == focused
        let dims = showsHeader && !isFocused
        return VStack(spacing: 0) {
            if showsHeader {
                PaneHeader(block: block, title: title(block), isFocused: isFocused, isZoomed: isZoomed, act: act)
            }
            pane(block)
                .overlay {
                    if dims {
                        Color.black.opacity(0.22).allowsHitTesting(false)
                    }
                }
        }
        .clipShape(.rect(cornerRadius: showsHeader ? Self.corner : 0))
        .overlay {
            if let zone = dropZones[block] {
                let rect = zone.highlight(in: size)
                RoundedRectangle(cornerRadius: Self.corner)
                    .fill(.tint.opacity(0.18))
                    .overlay(RoundedRectangle(cornerRadius: Self.corner).strokeBorder(.tint, lineWidth: 2))
                    .frame(width: rect.width, height: rect.height)
                    .position(x: rect.midX, y: rect.midY)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .animation(Motion.fading(.snappy(duration: 0.2)), value: dropZones[block])
        .onDrop(of: [.plainText], delegate: PaneDropDelegate(target: block, size: size, zone: zone(of: block)) { dragged, zone in
            act(.drop(dragged, onto: block, zone))
        })
    }

    private func ratio(of divider: LayoutDivider) -> Binding<Double?> {
        Binding { ratios[divider.split] } set: { ratios[divider.split] = $0 }
    }

    private func zone(of block: BlockID) -> Binding<PaneDropZone?> {
        Binding { dropZones[block] } set: { dropZones[block] = $0 }
    }

    /// Keeps the ratio shown until the server's layout has it.
    private func commit(_ divider: LayoutDivider, _ ratio: Double) {
        ratios[divider.split] = ratio
        Task {
            await resize(divider, ratio)
            ratios[divider.split] = nil
        }
    }
}
