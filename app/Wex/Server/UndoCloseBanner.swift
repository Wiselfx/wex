import SwiftUI
import UIKit
import WexClient
import WexProtocol

/// "Terminal Closed" with Undo Close and Dismiss, at the top of the screen for a few seconds after a
/// terminal closes (``UndoNoticePill``). The server holds the block for ``ServerSession/undoHold``;
/// the palette's Reopen Closed Terminal works after the notice is gone. When an undo finds nothing
/// held, the notice says so and offers no Undo.
struct UndoCloseBanner: View {
    let server: ServerSession
    /// The edge the notice sits at and leaves toward.
    var edge: VerticalEdge = .top
    var reopened: (BlockInfo) -> Void = { _ in }
    let failed: (any Error) -> Void

    /// How long the notice stays.
    static let shown: Duration = .seconds(4)
    /// How long it stays while VoiceOver runs.
    static let shownWithVoiceOver: Duration = .seconds(15)
    /// Points between the notice and the edge of the safe area.
    static let edgeMargin: CGFloat = 8
    /// Points between the notice and the sides of the screen.
    static let sideMargin: CGFloat = 16

    static func timeout(voiceOver: Bool) -> Duration {
        voiceOver ? shownWithVoiceOver : shown
    }

    var body: some View {
        ZStack {
            if let notice = server.lastClosed {
                UndoNoticePill(notice: notice, edge: edge, undo: undo, dismiss: dismiss, finish: finish)
                    .padding(edge == .top ? .top : .bottom, Self.edgeMargin)
                    .padding(.horizontal, Self.sideMargin)
                    .transition(.moving(.move(edge: edge == .top ? .top : .bottom).combined(with: .opacity)))
                    .task(id: notice.token) { await hold(notice) }
            }
        }
        .animation(Motion.morphing(Motion.noticeIn), value: server.lastClosed)
        .ignoresSafeArea(.keyboard)
    }

    /// Announces the notice, then clears it once its time is up unless another replaced it.
    private func hold(_ notice: UndoNotice) async {
        UIAccessibility.post(notification: .announcement, argument: notice.announcement)
        try? await Task.sleep(for: Self.timeout(voiceOver: UIAccessibility.isVoiceOverRunning))
        guard !Task.isCancelled, server.lastClosed == notice else { return }
        dismiss()
    }

    private func undo() {
        Task {
            do {
                reopened(try await server.undoClose())
            } catch let ClientError.server(error) where error.code == .notFound {
                server.lastClosed = UndoNotice(kind: .nothingToUndo)
            } catch {
                failed(error)
            }
        }
    }

    private func dismiss() {
        withAnimation(Motion.morphing(Motion.noticeIn)) { server.lastClosed = nil }
    }

    /// Clears the notice without a second motion: it already left the screen.
    private func finish() {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { server.lastClosed = nil }
    }
}
