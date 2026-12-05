import SwiftUI
import WexProtocol

/// "Closed NAME · Undo" for a few seconds after a terminal closes. The server holds the
/// block for ``ServerSession/undoHold``; the palette's Reopen Closed Terminal works after
/// the banner is gone.
struct UndoCloseBanner: View {
    let server: ServerSession
    var edge: VerticalEdge = .bottom
    var reopened: (BlockInfo) -> Void = { _ in }
    let failed: (any Error) -> Void

    /// How long the banner stays.
    static let shown: Duration = .seconds(8)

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
            .padding(edge == .bottom ? .bottom : .top, 12)
            .transition(.move(edge: edge == .bottom ? .bottom : .top).combined(with: .opacity))
            .task(id: closed.id) {
                try? await Task.sleep(for: Self.shown)
                guard !Task.isCancelled, server.lastClosed == closed else { return }
                withAnimation(.snappy) { server.lastClosed = nil }
            }
            .accessibilityElement(children: .combine)
            .accessibilityAction(named: "Undo") {
                Task { if let info = try? await server.undoClose() { reopened(info) } }
            }
        }
    }
}
