import Foundation

/// When each control was last moved by the person, so that a slow reading of the hardware never
/// overwrites something newer than itself.
///
/// Reading a DDC monitor takes hundreds of milliseconds, and the panel starts one every time it
/// opens: exactly when somebody reaches for a slider.
public struct TouchLog<Key: Hashable> {
    private var moved: [Key: Date] = [:]
    /// A move is written to the hardware a moment after it is made. A reading that started inside
    /// that moment can still see the old value.
    private let writeDelay: TimeInterval

    public init(writeDelay: TimeInterval = 0.6) { self.writeDelay = writeDelay }

    public mutating func touch(_ key: Key, at date: Date = Date()) { moved[key] = date }

    /// Whether a value read by a reading that started at `start` is older than what the person did.
    public func isNewer(_ key: Key, thanReadingFrom start: Date) -> Bool {
        guard let date = moved[key] else { return false }
        return date.addingTimeInterval(writeDelay) >= start
    }
}
