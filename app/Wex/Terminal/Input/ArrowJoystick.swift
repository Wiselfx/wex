import Ghostty
import SwiftUI

/// One key for all four arrows: drag from it in a direction to send that arrow, and keep
/// holding to repeat. Changing direction mid-drag switches arrows without lifting. Repeat
/// ends with the touch however it ends: lifted, cancelled by the system, or the app leaving
/// the front.
///
/// While touched, a dial shows under the finger with the chosen direction's quarter lit;
/// the quarter flashes on each repeat, and a light tap marks each change of direction.
struct ArrowJoystick: View {
    var haptics = true
    var timing = JoystickTiming()
    let send: (KeyCode) -> Void
    @State private var direction: Direction?
    @State private var repeating: Task<Void, Never>?
    @State private var steps = 0
    /// Reset by SwiftUI when the gesture ends or is cancelled, even without `onEnded`.
    @GestureState private var isTouching = false
    @Environment(\.scenePhase) private var scenePhase

    /// Points of travel before a direction is chosen.
    static let threshold: CGFloat = 10

    enum Direction {
        case up, down, left, right

        init?(_ translation: CGSize) {
            let (dx, dy) = (translation.width, translation.height)
            guard max(abs(dx), abs(dy)) >= ArrowJoystick.threshold else { return nil }
            if abs(dx) > abs(dy) {
                self = dx > 0 ? .right : .left
            } else {
                self = dy > 0 ? .down : .up
            }
        }

        var key: KeyCode {
            switch self {
            case .up: .up
            case .down: .down
            case .left: .left
            case .right: .right
            }
        }

        var symbol: String {
            switch self {
            case .up: "dpad.up.filled"
            case .down: "dpad.down.filled"
            case .left: "dpad.left.filled"
            case .right: "dpad.right.filled"
            }
        }

        /// Radians clockwise from the right.
        var angle: Double {
            switch self {
            case .right: 0
            case .down: .pi / 2
            case .left: .pi
            case .up: -.pi / 2
            }
        }

        func interval(_ timing: JoystickTiming) -> Duration {
            switch self {
            case .up, .down: timing.vertical
            case .left, .right: timing.horizontal
            }
        }
    }

    var body: some View {
        Image(systemName: direction?.symbol ?? "dpad")
            .font(.title2)
            .foregroundStyle(direction == nil ? .secondary : .primary)
            .frame(width: 44, height: 44)
            .background { dial }
            .contentShape(.rect)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .updating($isTouching) { _, touching, _ in touching = true }
                    .onChanged { value in steer(Direction(value.translation)) }
                    .onEnded { _ in steer(nil) }
            )
            .onChange(of: isTouching) { _, touching in if !touching { steer(nil) } }
            .onChange(of: scenePhase) { _, phase in if phase != .active { steer(nil) } }
            .sensoryFeedback(.impact(weight: .light), trigger: direction) { _, new in haptics && new != nil }
            .onDisappear { steer(nil) }
            .accessibilityElement()
            .accessibilityLabel("Arrow Keys")
            .accessibilityHint("Drag in a direction to send arrow keys.")
            .accessibilityAction(named: "Up") { send(.up) }
            .accessibilityAction(named: "Down") { send(.down) }
            .accessibilityAction(named: "Left") { send(.left) }
            .accessibilityAction(named: "Right") { send(.right) }
    }

    /// The dial: a disc that springs in under the finger, the chosen quarter lit, flashing
    /// on each repeat.
    private var dial: some View {
        ZStack {
            Circle().fill(.secondary.opacity(0.15))
            if let direction {
                JoystickWedge(angle: direction.angle)
                    .fill(.tint)
                    .keyframeAnimator(initialValue: 0.35, trigger: steps) { wedge, opacity in
                        wedge.opacity(opacity)
                    } keyframes: { _ in
                        LinearKeyframe(0.7, duration: 0.02)
                        LinearKeyframe(0.35, duration: 0.2)
                    }
            }
        }
        .frame(width: 44, height: 44)
        .scaleEffect(isTouching ? 1 : 0.6)
        .opacity(isTouching ? 1 : 0)
        .animation(Motion.moving(.spring(duration: 0.25, bounce: 0.3)), value: isTouching)
        .accessibilityHidden(true)
    }

    private func steer(_ new: Direction?) {
        guard new != direction else { return }
        direction = new
        repeating?.cancel()
        repeating = nil
        guard let new else { return }
        step(new)
        let timing = timing
        repeating = Task {
            try? await Task.sleep(for: timing.delay)
            while !Task.isCancelled {
                step(new)
                try? await Task.sleep(for: new.interval(timing))
            }
        }
    }

    private func step(_ direction: Direction) {
        steps += 1
        send(direction.key)
    }
}
