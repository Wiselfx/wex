import Ghostty
import SwiftUI

/// One key for all four arrows: drag from it in a direction to send that arrow, and keep
/// holding to repeat. Changing direction mid-drag switches arrows without lifting.
struct ArrowJoystick: View {
    var haptics = true
    let send: (KeyCode) -> Void
    @State private var direction: Direction?
    @State private var repeating: Task<Void, Never>?
    @State private var steps = 0

    /// Points of travel before a direction is chosen.
    static let threshold: CGFloat = 12
    static let repeatDelay: Duration = .milliseconds(320)
    static let verticalInterval: Duration = .milliseconds(90)
    static let horizontalInterval: Duration = .milliseconds(55)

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

        var interval: Duration {
            switch self {
            case .up, .down: ArrowJoystick.verticalInterval
            case .left, .right: ArrowJoystick.horizontalInterval
            }
        }
    }

    var body: some View {
        Image(systemName: direction?.symbol ?? "dpad")
            .font(.title2)
            .foregroundStyle(direction == nil ? .secondary : .primary)
            .frame(width: 44, height: 44)
            .contentShape(.rect)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in steer(Direction(value.translation)) }
                    .onEnded { _ in steer(nil) }
            )
            .sensoryFeedback(.selection, trigger: steps) { _, _ in haptics }
            .onDisappear { steer(nil) }
            .accessibilityElement()
            .accessibilityLabel("Arrow Keys")
            .accessibilityHint("Drag in a direction to send arrow keys.")
            .accessibilityAction(named: "Up") { send(.up) }
            .accessibilityAction(named: "Down") { send(.down) }
            .accessibilityAction(named: "Left") { send(.left) }
            .accessibilityAction(named: "Right") { send(.right) }
    }

    private func steer(_ new: Direction?) {
        guard new != direction else { return }
        direction = new
        repeating?.cancel()
        repeating = nil
        guard let new else { return }
        step(new)
        repeating = Task {
            try? await Task.sleep(for: Self.repeatDelay)
            while !Task.isCancelled {
                step(new)
                try? await Task.sleep(for: new.interval)
            }
        }
    }

    private func step(_ direction: Direction) {
        steps += 1
        send(direction.key)
    }
}
