import GhosttyVt

extension Terminal {
    /// The OSC 8 hyperlink of the viewport cell at `point`, if the program set one.
    public func hyperlink(at point: CellPoint) -> String? {
        guard var ref = gridRef(at: point) else { return nil }
        var length = 0
        let sized = ghostty_grid_ref_hyperlink_uri(&ref, nil, 0, &length)
        guard sized == GHOSTTY_OUT_OF_SPACE, length > 0 else { return nil }
        var bytes = [UInt8](repeating: 0, count: length)
        guard ghostty_grid_ref_hyperlink_uri(&ref, &bytes, length, &length) == GHOSTTY_SUCCESS else { return nil }
        return String(decoding: bytes.prefix(length), as: UTF8.self)
    }
}
