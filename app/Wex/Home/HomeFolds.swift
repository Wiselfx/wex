import Observation

/// The folds of the home list, per scene: not kept across launches. Searching opens everything;
/// callers apply that, this holds only what the user folded.
@MainActor
@Observable
final class HomeFolds {
    private(set) var folded: Set<FoldKey> = []

    func isFolded(_ key: FoldKey) -> Bool {
        folded.contains(key)
    }

    /// Folds `key`, or opens it when folded. Callers animate the change.
    func toggle(_ key: FoldKey) {
        folded.formSymmetricDifference([key])
    }
}
