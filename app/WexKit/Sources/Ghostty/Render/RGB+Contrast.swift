import Foundation

extension RGB {
    /// WCAG relative luminance, 0 (black) to 1 (white).
    public var luminance: Double {
        func linear(_ c: UInt8) -> Double {
            let v = Double(c) / 255
            return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
    }

    /// WCAG contrast ratio, 1 to 21.
    public func contrast(with other: RGB) -> Double {
        let (a, b) = (luminance, other.luminance)
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    /// This color, or the nearest mix of it toward black or white that reaches `minimum`
    /// contrast against `background`. The direction is the one with more room.
    public func ensuringContrast(_ minimum: Double, against background: RGB) -> RGB {
        guard minimum > 1, contrast(with: background) < minimum else { return self }
        let target = RGB(r: 255, g: 255, b: 255).contrast(with: background) >= RGB(r: 0, g: 0, b: 0).contrast(with: background)
            ? RGB(r: 255, g: 255, b: 255) : RGB(r: 0, g: 0, b: 0)
        guard target.contrast(with: background) > minimum else { return target }
        var (low, high) = (0.0, 1.0)
        for _ in 0..<12 {
            let mid = (low + high) / 2
            if mixed(with: target, by: mid).contrast(with: background) >= minimum { high = mid } else { low = mid }
        }
        return mixed(with: target, by: high)
    }

    /// `amount` 0 is this color, 1 is `other`.
    func mixed(with other: RGB, by amount: Double) -> RGB {
        func mix(_ a: UInt8, _ b: UInt8) -> UInt8 {
            UInt8((Double(a) + (Double(b) - Double(a)) * amount).rounded())
        }
        return RGB(r: mix(r, other.r), g: mix(g, other.g), b: mix(b, other.b))
    }
}
