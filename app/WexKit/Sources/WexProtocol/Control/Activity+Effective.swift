extension Activity {
    /// The state lists group by. Servers that report no `state` still say whether a program
    /// failed, shows progress or is busy; those read as failed and working, anything else idle.
    public var effectiveState: State {
        if let state { return state }
        if failed { return .error }
        if progress != nil || busy { return .working }
        return .idle
    }
}
