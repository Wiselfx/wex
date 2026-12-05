public enum UnderlineStyle: UInt8, Hashable, Sendable {
    case none = 0, single, double, curly, dotted, dashed

    /// Decodes the underline bits of libghostty's style flags (bits 8–10).
    init(styleFlags: UInt16) {
        self = UnderlineStyle(rawValue: UInt8((styleFlags >> 8) & 0x7)) ?? .single
    }
}
