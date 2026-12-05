import QuartzCore

/// The drawn cursor gliding from where it was to its cell, in cell units, with an ease-out
/// curve. A trail draws fading copies at the positions of the last few frames.
struct CursorMotion {
    enum Style: String, CaseIterable, Identifiable {
        case off, glide, trail

        var id: Self { self }
    }

    static let duration: CFTimeInterval = 0.1
    /// Trail copies, one per 1/60 s back in time.
    static let trailLength = 5

    private var from = SIMD2<Double>.zero
    private var to = SIMD2<Double>.zero
    private var start: CFTimeInterval = 0
    private var placed = false

    /// Starts a glide to `target` from wherever the cursor is drawn now.
    mutating func move(to target: SIMD2<Double>, at now: CFTimeInterval) {
        guard placed else { return snap(to: target) }
        guard target != to else { return }
        from = position(at: now)
        to = target
        start = now
    }

    /// Puts the cursor at `target` with no glide (scrolling, a new screen).
    mutating func snap(to target: SIMD2<Double>) {
        from = target
        to = target
        start = 0
        placed = true
    }

    func position(at now: CFTimeInterval) -> SIMD2<Double> {
        let t = min(max((now - start) / Self.duration, 0), 1)
        let eased = 1 - (1 - t) * (1 - t) * (1 - t)
        return from + (to - from) * eased
    }

    func isMoving(at now: CFTimeInterval) -> Bool {
        from != to && now - start < Self.duration
    }

    /// The drawn cursor's offset from its cell, in cells.
    func offset(at now: CFTimeInterval) -> SIMD2<Double> {
        position(at: now) - to
    }

    /// Offsets and opacities of the trail's copies, oldest last; empty when still.
    func trail(at now: CFTimeInterval) -> [(offset: SIMD2<Double>, opacity: Float)] {
        guard isMoving(at: now) else { return [] }
        return (1...Self.trailLength).map { k in
            let opacity = 0.45 * (1 - Float(k) / Float(Self.trailLength + 1))
            return (position(at: now - Double(k) / 60) - to, opacity)
        }
    }
}
