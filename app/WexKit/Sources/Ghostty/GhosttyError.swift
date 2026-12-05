import GhosttyVt

/// A libghostty-vt call failed.
public struct GhosttyError: Error, Hashable, Sendable, CustomStringConvertible {
    public let code: Int32
    public let operation: String

    init(_ result: GhosttyResult, _ operation: String) {
        self.code = Int32(truncatingIfNeeded: result.rawValue)
        self.operation = operation
    }

    public var description: String {
        let name = switch code {
        case -1: "out of memory"
        case -2: "invalid value"
        case -3: "out of space"
        case -4: "no value"
        case -5: "I/O error"
        default: "error \(code)"
        }
        return "\(operation): \(name)"
    }
}

/// Throws unless `result` is `GHOSTTY_SUCCESS`.
@inline(__always)
func check(_ result: GhosttyResult, _ operation: @autoclosure () -> String) throws(GhosttyError) {
    guard result == GHOSTTY_SUCCESS else { throw GhosttyError(result, operation()) }
}
