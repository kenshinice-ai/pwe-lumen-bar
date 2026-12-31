import CoreGraphics
import Foundation
import Testing
@testable import LumenBarCore

@Suite("A monitor's channel is the one that answers with its name")
struct DDCPairingTests {
    private func who(_ model: UInt32, _ serial: UInt32) -> DDCPairing.Identity { .init(vendor: 0x41CF, model: model, serial: serial) }

    @Test func crossedOrderIsSortedOut() {
        let pairs = DDCPairing.pair(displays: [(5, who(1, 77)), (6, who(1, 88))], ports: [who(1, 88), who(1, 77)])
        #expect(pairs[5] == .init(channel: 1, basis: .identity))
        #expect(pairs[6] == .init(channel: 0, basis: .identity))
    }

    @Test func theOneThatIsSwitchedOffKeepsItsChannel() {
        // The first monitor is off, its channel still answers. Counting gave it to the second one.
        let pairs = DDCPairing.pair(displays: [(6, who(2, 88))], ports: [who(1, 77), who(2, 88)])
        #expect(pairs[6]?.channel == 1)
        let stranger = DDCPairing.pair(displays: [(6, who(3, 9))], ports: [who(1, 77)], someAreOff: true)
        #expect(stranger[6] == nil)
    }

    @Test func aDockWithItsOwnEDIDStillWorks() {
        let pairs = DDCPairing.pair(displays: [(6, who(3, 9))], ports: [who(1, 77)])
        #expect(pairs[6] == .init(channel: 0, basis: .position))
    }

    @Test func aModelMatchIsEnoughWhenSerialsDiffer() {
        // Some monitors put a different serial in the EDID text and in the number.
        let pairs = DDCPairing.pair(displays: [(5, who(1, 0)), (6, who(2, 4))], ports: [who(2, 0), who(1, 0)])
        #expect(pairs[5] == .init(channel: 1, basis: .model))
        #expect(pairs[6] == .init(channel: 0, basis: .model))
    }

    @Test func twinsGetOneChannelEach() {
        let pairs = DDCPairing.pair(displays: [(5, who(1, 0)), (6, who(1, 0))], ports: [who(1, 0), who(1, 0)])
        #expect(Set(pairs.values.map(\.channel)) == [0, 1])
    }

    @Test func withoutAnyEDIDItCountsAsBefore() {
        let pairs = DDCPairing.pair(displays: [(5, who(1, 1)), (6, who(2, 2))], ports: [nil, nil])
        #expect(pairs[5] == .init(channel: 0, basis: .position))
        #expect(pairs[6] == .init(channel: 1, basis: .position))
    }

    @Test func theVendorNumberIsTheOneCoreGraphicsUses() throws {
        var block = [UInt8](repeating: 0, count: 128)
        block.replaceSubrange(0 ..< 20, with: [0x00, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x00,
                                               0x06, 0x10, 0x3A, 0xAE, 0x15, 0xCD, 0x5B, 0x07, 1, 34, 1, 4])
        let edid = try #require(EDIDSummary(block: Data(block)))
        #expect(edid.manufacturer == "APP")
        #expect(edid.vendorNumber == 1552)
        #expect(edid.productCode == 44602)
        #expect(edid.serial == 123_456_789)
    }

    @Test func puttingTheBuiltInPanelAwayStrandsNoChannel() {
        func off(_ key: String) -> OffRecord {
            OffRecord(key: key, displayID: 1, name: key, reason: .automatic, slot: 0, keyWasShared: false)
        }
        #expect(!DDCPairing.aChannelMayBeStranded([]))
        #expect(!DDCPairing.aChannelMayBeStranded([off("builtin")]))
        #expect(DDCPairing.aChannelMayBeStranded([off("builtin"), off("4268-1-2")]))
    }
}
