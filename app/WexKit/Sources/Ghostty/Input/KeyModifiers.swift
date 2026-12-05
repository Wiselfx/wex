/// Modifier keys held during a key press (bit values match libghostty's `GHOSTTY_MODS_*`).
public struct KeyModifiers: OptionSet, Hashable, Sendable {
    public let rawValue: UInt16
    public init(rawValue: UInt16) { self.rawValue = rawValue }

    public static let shift = KeyModifiers(rawValue: 1 << 0)
    public static let control = KeyModifiers(rawValue: 1 << 1)
    public static let alt = KeyModifiers(rawValue: 1 << 2)
    /// Command on Apple keyboards.
    public static let `super` = KeyModifiers(rawValue: 1 << 3)
}
