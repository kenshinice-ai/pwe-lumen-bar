import Foundation

/// When a display that follows the built-in panel moves, and where to.
public struct AmbientFollow {
    /// macOS moves the built-in panel in small steps; anything below this is noise not worth a
    /// DDC write.
    static let threshold = 0.01

    /// The built-in brightness the followers were last set for. Not the last one read: a slow
    /// sunset is hundreds of steps too small to act on, and compared one by one none of them counts.
    private var followed: Double?

    public init() {}

    /// Whether the followers should move for this reading of the built-in panel.
    public mutating func shouldMove(for builtIn: Double) -> Bool {
        guard let followed else {
            self.followed = builtIn
            return false
        }
        guard abs(builtIn - followed) >= Self.threshold else { return false }
        self.followed = builtIn
        return true
    }

    public static func target(builtIn: Double, ratio: Double?) -> Double {
        min(max(builtIn * (ratio ?? 1), 0), 1)
    }

    /// How bright a follower is next to the built-in panel. Nil when that is too dark to divide by.
    public static func ratio(of value: Double, to builtIn: Double?) -> Double? {
        guard let builtIn, builtIn > 0.01 else { return nil }
        return value / builtIn
    }
}
