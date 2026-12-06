import SwiftUI
import WexProtocol

/// A window's panes on a narrow screen: a page per pane in layout order, paged under the
/// finger, then a page that adds a pane. Settling on a pane reports it to `settle`; a
/// `shown` set elsewhere (taskbar, palette, shortcut) pages there. While the pane segments
/// are scrubbed, the carousel follows the finger page by fraction. The keyboard stays up
/// while paging. The paged position goes to `scroll` every frame.
struct PaneCarousel<Pane: View>: View {
    let panes: [BlockID]
    let shown: BlockID
    let scroll: PaneScroll
    let settle: (BlockID) -> Void
    let newPane: () -> Void
    @ViewBuilder let pane: (BlockID) -> Pane
    @State private var position = ScrollPosition(idType: PaneCarouselPage.self)
    @State private var pageWidth: CGFloat = 0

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
        .scrollPosition($position)
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.never)
        .scrollEdgeEffectHidden(true, for: .all)
        .ignoresSafeArea(.keyboard)
        .onScrollGeometryChange(for: CGRect.self) { geometry in
            CGRect(origin: CGPoint(x: geometry.contentOffset.x + geometry.contentInsets.leading, y: 0), size: geometry.containerSize)
        } action: { _, frame in
            pageWidth = frame.width
            scroll.progress = frame.minX / max(frame.width, 1)
        }
        .onScrollPhaseChange { _, phase in
            guard phase == .idle, scroll.scrub == nil,
                  case let .pane(id)? = position.viewID(type: PaneCarouselPage.self), id != shown else { return }
            settle(id)
        }
        .onChange(of: scroll.scrub) { _, page in
            // Released: back onto a whole page, the one shown.
            guard let page else { return follow() }
            position.scrollTo(x: page * pageWidth)
        }
        .onAppear { position.scrollTo(id: PaneCarouselPage.pane(shown)) }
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
        guard position.viewID(type: PaneCarouselPage.self) != .pane(shown), panes.contains(shown) else { return }
        withAnimation(Motion.moving(Motion.screen)) { position.scrollTo(id: PaneCarouselPage.pane(shown)) }
    }
}
