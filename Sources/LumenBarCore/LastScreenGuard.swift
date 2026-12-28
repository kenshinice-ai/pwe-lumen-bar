import CoreGraphics
import Foundation

/// The rule that a Mac is never left without a picture while this app holds a way back.
///
/// Pure values, so every combination is tested without touching a screen.
public enum LastScreenGuard {

    /// Which switched-off displays to bring back right now, built-in first; empty when nothing
    /// needs doing.
    ///
    /// How a display was switched off does not matter: by hand, by the rule or from the command
    /// line, a person looking at no picture wants the same thing. The one exception is somebody
    /// who switched it off with only a virtual or AirPlay display left. That was the picture they
    /// chose, so it is respected for as long as such a display is there.
    public static func recordsToRestore(online: [PowerEngine.RemainingDisplay],
                                        off records: [OffRecord]) -> [OffRecord] {
        guard !online.contains(where: \.givesPicture) else { return [] }
        let virtualIsThere = online.contains { !$0.isPhysical && !$0.isMirror }
        return records
            .filter { !($0.leftOnlyVirtual == true && virtualIsThere) }
            .sorted { ($0.key == "builtin" ? 0 : 1, $0.slot) < ($1.key == "builtin" ? 0 : 1, $1.slot) }
    }
}

/// "Put the built-in panel away when an external display connects."
///
/// The rule acts when an external picture arrives, not whenever one happens to be there.
/// Otherwise turning the panel back on by hand is undone a moment later.
public struct AutoCollapseRule: Sendable {
    /// The panel was turned back on by hand, so the rule waits for the next external display.
    public private(set) var isPaused = false

    public init() {}

    public mutating func turnedBackOnByHand() { isPaused = true }

    /// Whether to put the built-in panel away now. Called with every change of displays, because
    /// "no external picture" is what ends a pause.
    public mutating func shouldCollapse(isOn: Bool, builtInIsOnline: Bool, hasExternalPicture: Bool) -> Bool {
        if !hasExternalPicture || !isOn { isPaused = false }
        return isOn && builtInIsOnline && hasExternalPicture && !isPaused
    }
}

/// When to try again after a display did not come back.
///
/// Every attempt is itself a display reconfiguration, and a reconfiguration asks this question
/// again. Without a gap between tries that is a loop. A display arriving or leaving is new
/// information and starts over at once.
public struct RestoreBackoff: Sendable {
    public static let delays: [TimeInterval] = [1, 2, 4, 8]
    /// After those, for as long as there is still no picture.
    public static let idle: TimeInterval = 30

    private var attempts = 0
    private var lastOnline: Set<CGDirectDisplayID>?

    public init() {}

    /// Seconds to wait before the next try, counting this call as that try.
    public mutating func nextDelay(online: Set<CGDirectDisplayID>) -> TimeInterval {
        if online != lastOnline { attempts = 0; lastOnline = online }
        defer { attempts += 1 }
        guard attempts > 0 else { return 0 }
        return attempts <= Self.delays.count ? Self.delays[attempts - 1] : Self.idle
    }

    /// True when nothing has changed since the try now waiting, so that try still stands.
    public func isWaiting(online: Set<CGDirectDisplayID>) -> Bool { online == lastOnline }

    public mutating func reset() { attempts = 0; lastOnline = nil }
}
