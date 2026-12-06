/// How the interface moves: panes, pages, banners and sheets of the app's own making.
/// Smooth scrolling and resizing are separate settings.
enum AnimationStyle: String, CaseIterable, Identifiable {
    /// Quick, with little overshoot.
    case snappy
    /// Slower, eased.
    case natural
    /// Changes appear at once.
    case off

    var id: Self { self }

    static let key = "appearance.animationStyle"
}
