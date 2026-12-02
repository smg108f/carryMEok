import Foundation

/// Keeps a chosen color readable: WCAG contrast math on 0xRRGGBB colors.
public enum ColorContrast {
    /// Relative luminance, 0 (black) to 1 (white).
    public static func luminance(_ hex: UInt32) -> Double {
        func channel(_ v: UInt32) -> Double {
            let c = Double(v & 0xFF) / 255
            return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(hex >> 16) + 0.7152 * channel(hex >> 8) + 0.0722 * channel(hex)
    }

    /// Contrast ratio between two colors, 1 to 21.
    public static func ratio(_ a: UInt32, _ b: UInt32) -> Double {
        let la = luminance(a), lb = luminance(b)
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }

    /// The color itself if it already reads on `background`, otherwise the same hue mixed toward
    /// black (on a light background) or white (on a dark one), just far enough to reach `minimum`.
    public static func readable(_ hex: UInt32, on background: UInt32, minimum: Double = 4.5) -> UInt32 {
        let target: Double = luminance(background) > 0.5 ? 0 : 255
        var color = hex
        var t = 0.0
        while ratio(color, background) < minimum && t < 1 {
            t += 0.02
            color = mix(hex, toward: target, by: t)
        }
        return color
    }

    static func mix(_ hex: UInt32, toward v: Double, by t: Double) -> UInt32 {
        func ch(_ s: UInt32) -> UInt32 {
            let c = Double((hex >> s) & 0xFF)
            return UInt32(min(max((c + (v - c) * t).rounded(), 0), 255)) << s
        }
        return ch(16) | ch(8) | ch(0)
    }

    /// `0xRRGGBB` from "#RRGGBB" or "RRGGBB"; nil if it isn't one.
    public static func parse(_ s: String) -> UInt32? {
        let t = s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "#", with: "")
        guard t.count == 6 else { return nil }
        return UInt32(t, radix: 16)
    }

    /// "#RRGGBB".
    public static func hexString(_ hex: UInt32) -> String { String(format: "#%06X", hex & 0xFFFFFF) }
}
