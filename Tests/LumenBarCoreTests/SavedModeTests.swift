import Foundation
import Testing
@testable import LumenBarCore

@Suite("A saved resolution is a size and a rate, not a number")
struct SavedModeTests {
    private func mode(_ id: String, _ width: Int, _ height: Int, scale: Int = 2, hz: Double = 60, usable: Bool = true) -> DisplayMode {
        DisplayMode(id: id, cgsNumber: nil, cgMode: nil, width: width, height: height, pixelWidth: width * scale,
                    pixelHeight: height * scale, refreshRate: hz, ioFlags: 1, dpi: nil, usableForDesktop: usable)
    }

    @Test func aReorderedTableStillGivesTheSameResolution() {
        let saved = mode("cgs:61", 2560, 1440)
        let after = [mode("cgs:61", 1920, 1080), mode("cgs:64", 2560, 1440)]
        #expect(SavedMode.find(id: saved.id, signature: saved.signature, in: after)?.id == "cgs:64")
    }

    @Test func whatIsNoLongerOfferedIsNotReplacedByANearMiss() {
        let after = [mode("cgs:61", 1920, 1080), mode("cgs:2", 2560, 1440, hz: 30)]
        #expect(SavedMode.find(id: "cgs:61", signature: "2560x1440/5120x2880@60", in: after) == nil)
    }

    @Test func theNumberChoosesBetweenEquals() {
        let after = [mode("cgs:1", 1920, 1080, usable: false), mode("cgs:2", 1920, 1080), mode("cgs:3", 1920, 1080)]
        let signature = after[0].signature
        #expect(SavedMode.find(id: "cgs:3", signature: signature, in: after)?.id == "cgs:3")
        #expect(SavedMode.find(id: "cgs:9", signature: signature, in: after)?.id == "cgs:2")
    }

    @Test func aRecordFromAnOlderVersionGoesByNumber() {
        let modes = [mode("cgs:1", 1920, 1080)]
        #expect(SavedMode.find(id: "cgs:1", signature: nil, in: modes)?.id == "cgs:1")
        #expect(SavedMode.find(id: "cgs:7", signature: nil, in: modes) == nil)
        #expect(SavedMode.matches(modes[0], id: "cgs:1", signature: nil))
    }

    @Test func olderSettingsStillLoad() throws {
        let old = #"{"modeID":"cgs:3","rotation":0,"updatedAt":0}"#
        let preferences = try JSONDecoder().decode(DisplayPreferences.self, from: Data(old.utf8))
        #expect(preferences.modeID == "cgs:3" && preferences.modeSignature == nil)
    }
}
