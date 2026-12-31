import CoreGraphics

/// Which I2C channel belongs to which display.
///
/// macOS ties neither to the other, so this used to count: the first external display got the first
/// channel. Counting goes wrong when something without a channel is in the list, an AirPlay or
/// virtual display, and when a monitor that was switched off still has its channel. The monitor
/// itself settles it: its EDID, read over a channel, carries the same numbers CoreGraphics
/// reports for the display.
public enum DDCPairing {
    public struct Identity: Equatable, Sendable {
        public let vendor: UInt32
        public let model: UInt32
        public let serial: UInt32
        public init(vendor: UInt32, model: UInt32, serial: UInt32) {
            self.vendor = vendor; self.model = model; self.serial = serial
        }
    }

    public enum Basis: String, Sendable {
        case identity = "EDID, serial included"
        case model = "EDID, model only"
        case position = "position, nothing matched"
        case manual = "chosen by hand"
    }

    public struct Pair: Equatable, Sendable {
        public let channel: Int
        public let basis: Basis
    }

    /// Whether a switched-off display may still own one of the channels. The built-in panel has
    /// none, so putting it away must not cost a monitor behind a dock its hardware brightness.
    public static func aChannelMayBeStranded(_ off: [OffRecord]) -> Bool {
        off.contains { $0.key != "builtin" }
    }

    /// `ports` holds what answered on each channel, nil where no EDID could be read.
    ///
    /// Docks and switches can hand out an EDID of their own, so when nothing matches, what is left
    /// is still paired by position. Not while `someAreOff`: then a channel naming a stranger is
    /// most likely the switched-off monitor's, and moving its brightness from another display's
    /// card is the mistake to avoid.
    public static func pair(displays: [(id: CGDirectDisplayID, identity: Identity)],
                            ports: [Identity?], someAreOff: Bool = false) -> [CGDirectDisplayID: Pair] {
        var result: [CGDirectDisplayID: Pair] = [:]
        var free = Set(ports.indices)

        func assign(_ basis: Basis, _ fits: (Identity, Identity?) -> Bool) {
            for display in displays where result[display.id] == nil {
                guard let channel = free.sorted().first(where: { fits(display.identity, ports[$0]) }) else { continue }
                result[display.id] = Pair(channel: channel, basis: basis)
                free.remove(channel)
            }
        }
        assign(.identity) { display, port in port == display && display.serial != 0 }
        assign(.model) { display, port in port.map { $0.vendor == display.vendor && $0.model == display.model } ?? false }
        assign(.position) { _, port in port == nil || !someAreOff }
        return result
    }
}
