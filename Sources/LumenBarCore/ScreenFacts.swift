import AppKit
import CoreGraphics

/// What AppKit knows about each screen, read on the main thread only.
///
/// `NSScreen` belongs to the main thread, and most of the work here happens on others. The main
/// thread reads it whenever it asks, and everyone else gets what it read last. Every
/// reconfiguration makes the main thread ask, so that copy is only behind for a moment, and a
/// display too new to be in it has its name from CoreDisplay instead. Never the main queue with
/// `sync`: quitting waits on the hardware queue from the main thread, and that would deadlock.
struct ScreenFacts: Sendable {
    var name: String
    var backingScale: Double
    var colorSpaceName: String?
    var edrHeadroom: Double
    var edrPotential: Double
    var referenceHeadroom: Double
    /// Hertz.
    var refreshRange: ClosedRange<Double>?

    private static let lock = NSLock()
    nonisolated(unsafe) private static var last: [CGDirectDisplayID: ScreenFacts] = [:]

    static func all() -> [CGDirectDisplayID: ScreenFacts] {
        guard Thread.isMainThread else {
            lock.lock(); defer { lock.unlock() }
            return last
        }
        var facts: [CGDirectDisplayID: ScreenFacts] = [:]
        for screen in NSScreen.screens {
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
            else { continue }
            facts[CGDirectDisplayID(number.uint32Value)] = ScreenFacts(screen)
        }
        lock.lock()
        last = facts
        lock.unlock()
        return facts
    }

    private init(_ screen: NSScreen) {
        name = screen.localizedName
        backingScale = Double(screen.backingScaleFactor)
        colorSpaceName = screen.colorSpace?.localizedName
        edrHeadroom = Double(screen.maximumExtendedDynamicRangeColorComponentValue)
        edrPotential = Double(screen.maximumPotentialExtendedDynamicRangeColorComponentValue)
        referenceHeadroom = Double(screen.maximumReferenceExtendedDynamicRangeColorComponentValue)
        if screen.maximumRefreshInterval > 0, screen.minimumRefreshInterval > 0 {
            // Intervals are seconds per frame; the shorter one is the faster rate.
            let low = 1 / screen.maximumRefreshInterval
            let high = 1 / screen.minimumRefreshInterval
            refreshRange = min(low, high) ... max(low, high)
        }
    }
}

/// A set several threads use.
public final class LockedSet: @unchecked Sendable {
    private let lock = NSLock()
    private var values: Set<String> = []

    public init() {}

    private func locked<T>(_ body: () -> T) -> T {
        lock.lock(); defer { lock.unlock() }
        return body()
    }

    public func contains(_ value: String) -> Bool { locked { values.contains(value) } }
    public func insert(_ value: String) { locked { _ = values.insert(value) } }
    public func remove(_ value: String) { locked { _ = values.remove(value) } }
    public func removeAll() { locked { values.removeAll() } }
}
