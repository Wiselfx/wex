import SwiftUI
import WexProtocol

/// A block's program status as a short capsule: what it is doing or what it needs.
struct ActivityBadge: View {
    let activity: Activity

    var body: some View {
        if let label {
            HStack(spacing: 4) {
                if isWorking {
                    ProgressView()
                        .controlSize(.mini)
                } else {
                    Image(systemName: symbol)
                        .imageScale(.small)
                }
                Text(label)
                    .lineLimit(1)
            }
            .font(.caption.weight(.medium))
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .foregroundStyle(color)
            .background(color.opacity(0.15), in: .capsule)
            .accessibilityElement(children: .combine)
        }
    }

    private var isWorking: Bool {
        activity.state == .working || (activity.state == nil && activity.busy)
    }

    private var label: LocalizedStringKey? {
        switch activity.state {
        case .blocked:
            switch activity.need {
            case .permission: return "Waiting for Permission"
            case .question: return "Waiting for an Answer"
            case .auth: return "Waiting for a Password"
            case nil: return "Waiting"
            }
        case .working:
            if let progress = activity.progress { return "Working \(progress)%" }
            return "Working"
        case .done:
            return "Done"
        case .error:
            return "Failed"
        case .idle:
            return nil
        case nil:
            if activity.failed { return "Failed" }
            if let progress = activity.progress { return "\(progress)%" }
            return activity.busy ? "Working" : nil
        }
    }

    private var symbol: String {
        switch activity.state {
        case .blocked: "hand.raised.fill"
        case .done: "checkmark.circle.fill"
        case .error: "exclamationmark.triangle.fill"
        default: activity.failed ? "exclamationmark.triangle.fill" : "circle.dotted"
        }
    }

    private var color: Color {
        switch activity.state {
        case .blocked: .orange
        case .done: .green
        case .error: .red
        default: activity.failed ? .red : .accentColor
        }
    }
}
