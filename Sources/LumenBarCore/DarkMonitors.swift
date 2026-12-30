import Foundation

/// Monitors whose power this app cut over DDC, and whether each is still to be counted as dark.
///
/// Such a monitor may stay online and dark, leave the system until its button is pressed (the
/// Philips 27B1U3900 does), or drop off and come back seconds later in standby, still dark. So
/// neither "it is online" nor "it left" says whether there is a picture. A monitor that left is
/// asked when it comes back; until there is an answer it counts as dark. Being wrong that way
/// leaves the built-in panel on. Being wrong the other way leaves nobody a picture.
///
/// Pure values: the caller passes the online list, the clock and what the monitor answered.
public struct DarkMonitors: Sendable {

    /// What the monitor says about its own power (VCP 0xD6).
    public enum PowerReading: Equatable, Sendable {
        case on, off, unreadable

        /// 1 is on; 2 to 5 are standby, suspend and the two kinds of off.
        public init(vcp value: UInt16?) {
            switch value.map({ $0 & 0xFF }) {
            case 1: self = .on
            case 2, 3, 4, 5: self = .off
            default: self = .unreadable
            }
        }
    }

    private enum State {
        case here
        case away(since: TimeInterval)
        case back(after: TimeInterval)
    }

    /// A monitor back sooner than this that will not say is taken to be in standby. Counted from
    /// when it last left, not from the cut: one that keeps dropping off and returning is still
    /// the same dark monitor.
    public static let quickReturn: TimeInterval = 30

    private var states: [String: State] = [:]

    public init() {}

    public func contains(_ key: String) -> Bool { states[key] != nil }

    public mutating func powerWasCut(_ key: String) { states[key] = .here }
    public mutating func powerIsOn(_ key: String) { states[key] = nil }
    public mutating func removeAll() { states.removeAll() }

    /// Note who is online, and return the monitors that came back and have to be asked.
    ///
    /// One still counted as dark after answering is returned again next time, so a monitor
    /// switched on by its button is noticed without restarting the app.
    ///
    /// `now` is time awake (`ProcessInfo.systemUptime`): a night asleep is not a monitor that
    /// stayed away for hours.
    public mutating func saw(online: Set<String>, now: TimeInterval) -> Set<String> {
        var toAsk: Set<String> = []
        for (key, state) in states {
            switch (state, online.contains(key)) {
            case (.here, true), (.away, false): break
            case (.here, false), (.back, false): states[key] = .away(since: now)
            case (.away(let since), true):
                states[key] = .back(after: now - since)
                toAsk.insert(key)
            case (.back, true): toAsk.insert(key)
            }
        }
        return toAsk
    }

    /// What the monitor answered. Ignored unless it came back: an answer that arrives after it
    /// left again, or after its power was cut again, is about something that is over.
    public mutating func answered(_ key: String, _ reading: PowerReading) {
        guard case .back(let after) = states[key] else { return }
        switch reading {
        case .on: states[key] = nil
        // It has said it is dark, so silence later on is no reason to think otherwise, however
        // long it had been away.
        case .off: states[key] = .back(after: 0)
        case .unreadable: if after > Self.quickReturn { states[key] = nil }
        }
    }
}
