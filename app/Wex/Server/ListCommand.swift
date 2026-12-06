/// What the command palette asks of the server list it sits above.
enum ListCommand: Hashable {
    /// Flip the activity view.
    case toggleActivity
    /// Open the list's search field.
    case focusSearch
}
