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
}
