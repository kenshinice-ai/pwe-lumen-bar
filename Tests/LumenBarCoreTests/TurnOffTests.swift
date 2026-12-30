import CoreGraphics
import Foundation
import Testing
@testable import LumenBarCore

// MARK: - What is left on screen

@Suite("A display may be switched off only if a lit one remains")
struct RemainingDisplayTests {
    private func display(_ name: String, mirror: Bool = false, dark: Bool = false,
                         physical: Bool = true, source: CGDirectDisplayID = 0) -> PowerEngine.RemainingDisplay {
        .init(isMirror: mirror, isDark: dark, isPhysical: physical, name: name, mirrorSource: source)
    }

    @Test func anotherLitDisplayAllowsIt() {
        #expect(PowerEngine.assessRemaining([display("Studio Display")]) == .lit)
    }

    @Test func nothingLeftRefuses() {
        #expect(PowerEngine.assessRemaining([]) == .none)
    }

    @Test func aLitMirrorOfSomethingElseCounts() {
        // A monitor mirroring an iMac's virtual display or AirPlay shows the desktop.
        #expect(PowerEngine.assessRemaining([display("TV", mirror: true, source: 9)], leaving: 1) == .lit)
        #expect(PowerEngine.assessRemaining([display("TV", mirror: true, source: 9)]) == .lit)
    }

    @Test func aMirrorOfTheDisplayGoingOffDoesNot() {
        // Whether it stays lit when its source leaves has not been checked on a Mac.
        #expect(PowerEngine.assessRemaining([display("TV", mirror: true, source: 1)], leaving: 1) == .none)
    }

    @Test func aDarkMirrorDoesNot() {
        #expect(PowerEngine.assessRemaining([display("TV", mirror: true, dark: true, source: 9)], leaving: 1) != .lit)
    }

    @Test func aDarkDisplayIsNamed() {
        // Online but with its backlight cut over DDC: present, and showing nothing.
        #expect(PowerEngine.assessRemaining([display("Philips", dark: true)]) == .onlyDark(name: "Philips"))
    }

    @Test func onlyAVirtualDisplayLeftIsNamed() {
        #expect(PowerEngine.assessRemaining([display("iPad", physical: false)]) == .onlyVirtual(name: "iPad"))
    }

    @Test func aVirtualDisplayBesideARealOneIsFine() {
        let remaining = [display("iPad", physical: false), display("Studio Display")]
        #expect(PowerEngine.assessRemaining(remaining) == .lit)
    }

    @Test func aDarkMonitorIsNamedBeforeAVirtualDisplay() {
        let remaining = [display("iPad", physical: false), display("Philips", dark: true)]
        #expect(PowerEngine.assessRemaining(remaining) == .onlyDark(name: "Philips"))
    }

    @Test func oneLitAmongDarkIsEnough() {
        let remaining = [display("Philips", dark: true), display("Studio Display")]
        #expect(PowerEngine.assessRemaining(remaining) == .lit)
    }
}

@Suite("Only a lit, physical screen gives a picture")
struct GivesPictureTests {
    private func display(mirror: Bool = false, dark: Bool = false, physical: Bool = true,
                         source: CGDirectDisplayID = 0) -> PowerEngine.RemainingDisplay {
        .init(isMirror: mirror, isDark: dark, isPhysical: physical, name: "x", mirrorSource: source)
    }

    @Test func aWiredScreenDoes() { #expect(display().givesPicture) }
    @Test func aLitMirrorDoes() { #expect(display(mirror: true, source: 9).givesPicture) }
    @Test func butNotOnceItsSourceIsGoing() {
        #expect(!display(mirror: true, source: 1).givesPicture(without: 1))
        #expect(display(mirror: true, source: 9).givesPicture(without: 1))
        #expect(display().givesPicture(without: 1))
    }
    @Test func aDarkOneDoesNot() { #expect(!display(dark: true).givesPicture) }
    @Test func aVirtualOneDoesNot() { #expect(!display(physical: false).givesPicture) }

    @Test func whichConnectionsArePhysical() {
        #expect(ConnectionType.builtIn.isPhysical)
        #expect(ConnectionType.wired(transport: 3).isPhysical)
        #expect(ConnectionType.unknown.isPhysical)
        #expect(!ConnectionType.airPlay.isPhysical)
        #expect(!ConnectionType.virtualDevice.isPhysical)
    }
}

// MARK: - Whether a record still describes a display that is off

@Suite("Off records retire only when their display is certainly back")
struct OffRecordReconcileTests {
    private func record(_ key: String, _ id: CGDirectDisplayID, shared: Bool = false) -> OffRecord {
        OffRecord(key: key, displayID: id, name: key, reason: .manual, slot: 0, keyWasShared: shared)
    }

    @Test func stillOffWhileNeitherIDNorIdentityIsActive() {
        let split = OffDisplayStore.reconcile([record("builtin", 1)], activeIDs: [3, 5], activeKeys: ["a", "b"])
        #expect(split.stillOff.count == 1)
        #expect(split.stale.isEmpty)
    }

    @Test func retiredWhenItsIDIsActiveAgain() {
        let split = OffDisplayStore.reconcile([record("builtin", 1)], activeIDs: [1, 3], activeKeys: ["builtin", "a"])
        #expect(split.stillOff.isEmpty)
    }

    @Test func retiredWhenAReplugBringsItBackUnderANewID() {
        let split = OffDisplayStore.reconcile([record("610-44602-123", 5)], activeIDs: [3, 7],
                                              activeKeys: ["a", "610-44602-123"])
        #expect(split.stillOff.isEmpty)
    }

    @Test func aSharedIdentityCannotRetireIt() {
        // Two identical monitors with no serial: the active one carrying the same
        // identity may be the *other* one. Dropping this record would lose the only
        // way back to the display that is actually off.
        let split = OffDisplayStore.reconcile([record("DEL-1234-0", 5, shared: true)], activeIDs: [3, 6],
                                              activeKeys: ["a", "DEL-1234-0"])
        #expect(split.stillOff.count == 1)
    }

    @Test func recordsSurviveARoundTripThroughStorage() throws {
        let original = [record("builtin", 1), record("DEL-1234-0", 5, shared: true)]
        let decoded = try JSONDecoder().decode([OffRecord].self, from: JSONEncoder().encode(original))
        #expect(decoded == original)
    }
}


// MARK: - Asleep, or simply no display

@Suite("The screens are asleep only when the system says so about a display that is there")
struct SleepCheckTests {
    @Test func noDisplayOnlineIsNotSleep() {
        // macOS 27.3.1 answers -1 with nothing online: the built-in off, the last monitor unplugged.
        #expect(!PowerEngine.isAsleep(raw: -1, onlineCount: 0))
        #expect(!PowerEngine.isAsleep(raw: 1, onlineCount: 0))
    }

    @Test func onlyOneMeansAsleep() {
        #expect(PowerEngine.isAsleep(raw: 1, onlineCount: 1))
        #expect(!PowerEngine.isAsleep(raw: 0, onlineCount: 2))
        #expect(!PowerEngine.isAsleep(raw: -1, onlineCount: 1))
    }
}

// MARK: - A monitor whose power was cut, and that came back

@Suite("A monitor that left the online list is no longer marked dark")
struct ForgetDarkenedTests {
    @Test func onlyMonitorsStillOnlineKeepTheMark() {
        let kept = PowerEngine.keepDarkened(["philips", "dell"], online: ["dell", "builtin"])
        #expect(kept == ["dell"])
    }

    @Test func nothingOnlineForgetsEverything() {
        #expect(PowerEngine.keepDarkened(["philips"], online: []).isEmpty)
    }
}
