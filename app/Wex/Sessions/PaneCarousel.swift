import SwiftUI
import WexProtocol

/// A window's panes on a narrow screen: a page per pane in layout order, paged under the
/// finger, then a page that adds a pane. Settling on a pane reports it to `settle`; a
/// `shown` set elsewhere (taskbar, palette, shortcut) pages there. The keyboard stays up
/// while paging. The paged position goes to `scroll` every frame.
struct PaneCarousel<Pane: View>: View {
    let panes: [BlockID]
    let shown: BlockID
    let scroll: PaneScroll
    let settle: (BlockID) -> Void
    let newPane: () -> Void
    @ViewBuilder let pane: (BlockID) -> Pane
    @State private var position: PaneCarouselPage?

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(pages, id: \.self) { page in
                    Group {
                        switch page {
                        case let .pane(id): pane(id)
                        case .newPane: NewPanePage(action: newPane)
                        }
                    }
                    .containerRelativeFrame([.horizontal, .vertical])
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $position)
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.never)
        .scrollEdgeEffectHidden(true, for: .all)
        .ignoresSafeArea(.keyboard)
        .onScrollGeometryChange(for: Double.self) { geometry in
            (geometry.contentOffset.x + geometry.contentInsets.leading) / max(geometry.containerSize.width, 1)
        } action: { _, progress in
            scroll.progress = progress
        }
        .onScrollPhaseChange { _, phase in
            guard phase == .idle, case let .pane(id)? = position, id != shown else { return }
            settle(id)
        }
        .onAppear { position = .pane(shown) }
        .onChange(of: shown) { follow() }
        .onChange(of: panes) { follow() }
        .accessibilityScrollAction { edge in
            guard let index = panes.firstIndex(of: shown) else { return }
            let next = edge == .trailing ? index + 1 : edge == .leading ? index - 1 : index
            if panes.indices.contains(next), next != index { settle(panes[next]) }
        }
    }

    private var pages: [PaneCarouselPage] {
        panes.map(PaneCarouselPage.pane) + [.newPane]
    }

    /// Pages to the shown pane when something other than the finger changed it.
    private func follow() {
        guard position != .pane(shown), panes.contains(shown) else { return }
        withAnimation(Motion.moving(Motion.screen)) { position = .pane(shown) }
    }
}
