import SwiftUI
import WexProtocol

/// "Closed NAME · Undo" for a few seconds after a terminal closes; a swipe toward its edge
/// or sideways dismisses it. The server holds the block for ``ServerSession/undoHold``; the
/// palette's Reopen Closed Terminal works after the banner is gone.
struct UndoCloseBanner: View {
    let server: ServerSession
    var edge: VerticalEdge = .bottom
    var reopened: (BlockInfo) -> Void = { _ in }
    let failed: (any Error) -> Void

    /// How long the banner stays.
    static let shown: Duration = .seconds(8)
    @State private var drag: CGSize = .zero

    var body: some View {
        if let closed = server.lastClosed {
            HStack(spacing: 12) {
                Text("Closed \(closed.name)")
                    .lineLimit(1)
                    .truncationMode(.middle)
                Button("Undo") {
                    Task {
                        do {
                            reopened(try await server.undoClose())
                        } catch {
                            failed(error)
                        }
                    }
                }
                .bold()
            }
            .font(.callout)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .glassEffect(.regular.interactive(), in: .capsule)
            .offset(drag)
            .gesture(dismissal)
            .padding(edge == .bottom ? .bottom : .top, 12)
            .transition(.moving(.move(edge: edge == .bottom ? .bottom : .top).combined(with: .opacity)))
            .task(id: closed.id) {
                try? await Task.sleep(for: Self.shown)
                guard !Task.isCancelled, server.lastClosed == closed else { return }
                withAnimation(Motion.fading(Motion.state)) { server.lastClosed = nil }
            }
            .accessibilityElement(children: .combine)
            .accessibilityAction(named: "Dismiss") { server.lastClosed = nil }
            .accessibilityAction(named: "Undo") {
                Task { if let info = try? await server.undoClose() { reopened(info) } }
            }
        }
    }

    /// Follows the finger toward the edge or sideways; far or fast enough dismisses.
    private var dismissal: some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { value in
                let toward = edge == .bottom ? max(value.translation.height, 0) : min(value.translation.height, 0)
                drag = CGSize(width: value.translation.width, height: toward)
            }
            .onEnded { value in
                let predicted = value.predictedEndTranslation
                let far = abs(predicted.width) > 120 || (edge == .bottom ? predicted.height > 60 : predicted.height < -60)
                withAnimation(Motion.fading(Motion.state)) {
                    if far { server.lastClosed = nil }
                    drag = .zero
                }
            }
    }
}
