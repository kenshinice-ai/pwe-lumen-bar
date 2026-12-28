import CoreGraphics
import Foundation
import Testing
@testable import LumenBarCore

@Suite("The HiDPI override file")
struct HiDPIOverrideTests {
    @Test func isNamedTheWayTheWindowServerLooksItUp() {
        #expect(HiDPIOverride.installPath(vendor: 0x1E6D, product: 0x5B11)
            == "/Library/Displays/Contents/Resources/Overrides/DisplayVendorID-1e6d/DisplayProductID-5b11")
    }

    @Test func oursAreFoundWithoutTheMonitorAndOthersAreLeftAlone() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path + "/"
        defer { try? FileManager.default.removeItem(atPath: folder) }
        func write(_ path: String, _ name: String) throws {
            let url = URL(fileURLWithPath: folder + path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try PropertyListSerialization.data(fromPropertyList: ["DisplayProductName": name], format: .xml, options: 0).write(to: url)
        }
        try write("DisplayVendorID-1e6d/DisplayProductID-5b11", "Desk (HiDPI)")
        try write("DisplayVendorID-610/DisplayProductID-a050", "Somebody else's")
        try write("DisplayVendorID-1e6d/DisplayProductID-1'; true '", "Odd (HiDPI)")
        #expect(HiDPIOverride.installed(in: folder) == [.init(vendor: 0x1E6D, product: 0x5B11, displayName: "Desk")])
        #expect(HiDPIOverride.installed(in: folder + "nothing/").isEmpty)
    }
}
