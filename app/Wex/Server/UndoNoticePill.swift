import SwiftUI

/// The close notice itself: a line of text and two glass circles, Undo Close and Dismiss. A drag
/// toward `edge` carries it off; a drag away from it barely moves it.
struct UndoNoticePill: View {
    let notice: UndoNotice
    let edge: VerticalEdge
    let undo: () -> Void
    /// Dismiss by button or accessibility action.
    let dismiss: () -> Void
    /// The notice flew off the screen after a drag.
    let finish: () -> Void

    /// Points the pill has moved toward the edge; negative when it was dragged away from it.
    @State private var displacement: CGFloat = 0

    /// Smallest drag that starts moving the pill.
    static let minimumDrag: CGFloat = 8
    /// Share of a drag away from the edge the pill follows.
    static let resistance: CGFloat = 0.2
    /// Travel toward the edge that dismisses, measured on the lower of the finger and its predicted end.
    static let dismissDistance: CGFloat = 20
    /// How far the pill flies when dismissed.
    static let exitDistance: CGFloat = 220

    /// +1 where moving toward the edge increases `y`.
    private var direction: CGFloat { edge == .top ? -1 : 1 }

    var body: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                Text(notice.message)
                    .font(.footnote.weight(.medium))
                    .lineLimit(1)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .glassEffect(.regular, in: .capsule)
                    .accessibilityLabel(notice.spokenLabel)
                if notice.canUndo {
                    Button("Undo Close", systemImage: "arrow.counterclockwise", action: undo)
                        .buttonStyle(.glass)
                        .buttonBorderShape(.circle)
                }
                Button("Dismiss", systemImage: "xmark", action: dismiss)
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
            }
            .labelStyle(.iconOnly)
            .font(.footnote.weight(.semibold))
            .controlSize(.small)
        }
        .offset(y: direction * displacement)
        .highPriorityGesture(drag)
        .accessibilityElement(children: .contain)
        .accessibilityActions {
            if notice.canUndo {
                Button("Undo Close", action: undo)
            }
            Button("Dismiss", action: dismiss)
        }
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: Self.minimumDrag)
            .onChanged { value in
                let travel = toward(value.translation.height)
                displacement = travel > 0 ? travel : travel * Self.resistance
            }
            .onEnded { value in
                let reach = min(toward(value.translation.height), toward(value.predictedEndTranslation.height))
                if reach > Self.dismissDistance {
                    fly()
                } else {
                    withAnimation(Motion.moving(Motion.noticeReturn)) { displacement = 0 }
                }
            }
    }

    /// Travel toward the edge in `height`, a vertical translation.
    private func toward(_ height: CGFloat) -> CGFloat {
        height * direction
    }

    /// Carries the pill off toward its edge, then clears the notice. Under Reduce Motion it goes at once.
    private func fly() {
        guard let animation = Motion.moving(Motion.noticeOut) else {
            finish()
            return
        }
        withAnimation(animation) {
            displacement = Self.exitDistance
        } completion: {
            finish()
        }
    }
}
