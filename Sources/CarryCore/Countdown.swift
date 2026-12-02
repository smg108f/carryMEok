import Foundation

/// The 3-2-1 dots before a line that follows a long instrumental gap (an intro, a solo, a break),
/// so the singer knows exactly when to come back in. Short pauses between lines get none.
public enum Countdown {
    /// Gaps at least this long (seconds) get a countdown.
    public static let minimumGap = 5.0
    /// The dots go out one per second over the last three seconds before the line.
    public static let dotCount = 3

    /// Start times of the lines that come in after a long gap. The song's first line counts
    /// when its intro is long enough.
    public static func entries(_ lines: [SongLine]) -> [Double] {
        var out: [Double] = []
        var lastEnd = 0.0
        for l in lines where l.kind != .section {
            guard l.start.isFinite, l.end.isFinite else { continue }
            if l.start - lastEnd >= minimumGap { out.append(l.start) }
            lastEnd = max(lastEnd, l.end)
        }
        return out
    }

    /// How many dots to show at time `t` (3, 2 or 1), or nil when no countdown is running.
    public static func dots(_ lines: [SongLine], at t: Double) -> Int? {
        guard t.isFinite else { return nil }
        for s in entries(lines) where t < s && t >= s - Double(dotCount) {
            return min(max(Int((s - t).rounded(.up)), 1), dotCount)
        }
        return nil
    }
}
