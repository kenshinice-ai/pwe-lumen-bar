import Foundation

/// Whether a display is showing softer text than it has to.
public enum Sharpness {
    /// The HiDPI mode that keeps everything the size it is now, when the current mode is a 1x one.
    /// Same size and nothing else: a different size is a matter of taste, this is not.
    public static func sharperAtTheSameSize(than current: DisplayMode?, among modes: [DisplayMode]) -> DisplayMode? {
        guard let current, !current.isHiDPI else { return nil }
        let candidates = modes.filter { $0.isHiDPI && $0.width == current.width && $0.height == current.height }
        // At the refresh rate in use when it exists, or the nearest one.
        return candidates.min { abs($0.refreshRate - current.refreshRate) < abs($1.refreshRate - current.refreshRate) }
    }
}
