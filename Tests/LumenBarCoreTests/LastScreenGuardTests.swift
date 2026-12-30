import CoreGraphics
import Foundation
import Testing
@testable import LumenBarCore

@Suite("With no picture left, everything this app switched off comes back")
struct LastScreenGuardTests {
    private func display(mirror: Bool = false, dark: Bool = false, physical: Bool = true,
                         source: CGDirectDisplayID = 0) -> PowerEngine.RemainingDisplay {
        .init(isMirror: mirror, isDark: dark, isPhysical: physical, name: "x", mirrorSource: source)
    }
    private func record(_ key: String, _ id: CGDirectDisplayID, _ reason: OffRecord.Reason = .manual,
                        slot: Int = 0, leftOnlyVirtual: Bool? = nil) -> OffRecord {
        OffRecord(key: key, displayID: id, name: key, reason: reason, slot: slot,
                  keyWasShared: false, leftOnlyVirtual: leftOnlyVirtual)
    }

    @Test("The external display leaves, whoever switched the built-in panel off",
          arguments: [OffRecord.Reason.manual, .automatic, .commandLine])
    func unplugged(_ reason: OffRecord.Reason) {
        let off = [record("builtin", 1, reason)]
        #expect(LastScreenGuard.recordsToRestore(online: [], off: off) == off)
    }

    @Test func nothingHappensWhileAnotherScreenIsLit() {
        #expect(LastScreenGuard.recordsToRestore(online: [display()], off: [record("builtin", 1)]).isEmpty)
    }

    @Test func nothingHappensWithNothingSwitchedOff() {
        #expect(LastScreenGuard.recordsToRestore(online: [], off: []).isEmpty)
    }

    @Test func whatIsLeftMustReallyGiveAPicture() {
        let off = [record("builtin", 1)]
        #expect(LastScreenGuard.recordsToRestore(online: [display(dark: true)], off: off) == off)
        #expect(LastScreenGuard.recordsToRestore(online: [display(physical: false)], off: off) == off)
    }

    @Test func aLitMonitorMirroringAVirtualDisplayIsAPicture() {
        // A monitor mirroring an iMac's virtual display or an AirPlay screen: nothing to bring back.
        let off = [record("builtin", 1)]
        let online = [display(physical: false), display(mirror: true, source: 20)]
        #expect(LastScreenGuard.recordsToRestore(online: online, off: off).isEmpty)
    }

    @Test func aVirtualDisplayChosenAsThePictureIsRespectedWhileItIsThere() {
        let off = [record("builtin", 1, leftOnlyVirtual: true)]
        #expect(LastScreenGuard.recordsToRestore(online: [display(physical: false)], off: off).isEmpty)
        #expect(LastScreenGuard.recordsToRestore(online: [], off: off) == off)
    }

    @Test func theBuiltInPanelComesBackFirst() {
        let off = [record("a", 5, slot: 0), record("builtin", 1, slot: 2), record("b", 6, slot: 1)]
        #expect(LastScreenGuard.recordsToRestore(online: [], off: off).map(\.key) == ["builtin", "a", "b"])
    }

    @Test func aRecordFromAnOlderVersionStillLoads() throws {
        let old = #"[{"key":"builtin","displayID":1,"name":"x","reason":"manual","slot":0,"keyWasShared":false,"date":0}]"#
        let records = try JSONDecoder().decode([OffRecord].self, from: Data(old.utf8))
        #expect(records.first?.leftOnlyVirtual == nil)
        #expect(LastScreenGuard.recordsToRestore(online: [], off: records).count == 1)
    }
}

@Suite("Trying again never becomes a loop")
struct RestoreBackoffTests {
    @Test func gapsGrowAndThenHold() {
        var backoff = RestoreBackoff()
        #expect((0 ..< 7).map { _ in backoff.nextDelay(online: []) } == [0, 1, 2, 4, 8, 30, 30])
    }

    @Test func aDisplayArrivingOrLeavingStartsOver() {
        var backoff = RestoreBackoff()
        _ = backoff.nextDelay(online: [2]); _ = backoff.nextDelay(online: [2])
        #expect(backoff.isWaiting(online: [2]))
        #expect(!backoff.isWaiting(online: []))
        #expect(backoff.nextDelay(online: []) == 0)
    }
}

@Suite("The automatic rule acts when an external display arrives, not after every refresh")
struct AutoCollapseRuleTests {
    private func ask(_ rule: inout AutoCollapseRule, on: Bool, builtIn: Bool, external: Bool) -> Bool {
        rule.shouldCollapse(isOn: on, builtInIsOnline: builtIn, hasExternalPicture: external)
    }

    @Test func collapsesWhenAnExternalPictureIsThere() {
        var rule = AutoCollapseRule()
        #expect(ask(&rule, on: true, builtIn: true, external: true))
        #expect(!ask(&rule, on: true, builtIn: true, external: false))
        #expect(!ask(&rule, on: false, builtIn: true, external: true))
        #expect(!ask(&rule, on: true, builtIn: false, external: true))
    }

    @Test func turningItBackOnByHandCountsUntilTheMonitorIsReconnected() {
        var rule = AutoCollapseRule()
        rule.turnedBackOnByHand()
        #expect(!ask(&rule, on: true, builtIn: true, external: true))
        #expect(!ask(&rule, on: true, builtIn: true, external: true))
        #expect(!ask(&rule, on: true, builtIn: true, external: false))
        #expect(ask(&rule, on: true, builtIn: true, external: true))
    }

    @Test func switchingTheRuleOffAndOnStartsOver() {
        var rule = AutoCollapseRule()
        rule.turnedBackOnByHand()
        _ = ask(&rule, on: false, builtIn: true, external: true)
        #expect(ask(&rule, on: true, builtIn: true, external: true))
    }
}
