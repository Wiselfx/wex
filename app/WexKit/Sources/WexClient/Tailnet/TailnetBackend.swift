/// tsnet backend state, as reported in its status JSON.
public enum TailnetBackend: Equatable, Sendable {
    case noState
    case needsLogin
    case needsMachineAuth
    case stopped
    case starting
    case running
    case other(String)

    init(_ raw: String) {
        self = switch raw {
        case "NoState": .noState
        case "NeedsLogin": .needsLogin
        case "NeedsMachineAuth": .needsMachineAuth
        case "Stopped": .stopped
        case "Starting": .starting
        case "Running": .running
        default: .other(raw)
        }
    }
}
