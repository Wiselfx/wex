extension RGB {
    /// The candidate closest to this color as the eye sees it (the "redmean" weighting of
    /// red, green and blue differences); self when there are no candidates.
    public func nearest(in candidates: [RGB]) -> RGB {
        candidates.min { distance(to: $0) < distance(to: $1) } ?? self
    }

    private func distance(to other: RGB) -> Int {
        let meanRed = (Int(r) + Int(other.r)) / 2
        let dr = Int(r) - Int(other.r), dg = Int(g) - Int(other.g), db = Int(b) - Int(other.b)
        return ((512 + meanRed) * dr * dr >> 8) + 4 * dg * dg + ((767 - meanRed) * db * db >> 8)
    }
}
