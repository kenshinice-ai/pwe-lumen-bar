import Foundation
import Testing
@testable import LumenBarCore

@Suite("A monitor whose power was cut counts as dark until it is known to be lit")
struct DarkMonitorsTests {
    private let monitor = "philips"

    /// Cut at 100, gone at 101, back after `away` seconds.
    private func back(after away: TimeInterval) -> DarkMonitors {
        var dark = DarkMonitors()
        dark.powerWasCut(monitor)
        #expect(dark.saw(online: ["builtin"], now: 101).isEmpty)
        #expect(dark.contains(monitor), "leaving alone clears nothing")
        #expect(dark.saw(online: ["builtin", monitor], now: 101 + away) == [monitor])
        return dark
    }

    @Test func backInSecondsWithoutAnAnswerIsStillDark() {
        var dark = back(after: 5)
        #expect(dark.contains(monitor), "dark while the question is open")
        dark.answered(monitor, .unreadable)
        #expect(dark.contains(monitor))
    }

    @Test func backAfterTheLimitWithoutAnAnswerIsLit() {
        var dark = back(after: DarkMonitors.quickReturn + 1)
        dark.answered(monitor, .unreadable)
        #expect(!dark.contains(monitor))
    }

    @Test func sayingOnIsLitAtOnce() {
        var dark = back(after: 2)
        dark.answered(monitor, .on)
        #expect(!dark.contains(monitor))
    }

    @Test func sayingStandbyIsDarkHoweverLongItWasAway() {
        var dark = back(after: 600)
        dark.answered(monitor, .off)
        #expect(dark.contains(monitor))
    }

    @Test func onceItHasSaidStandbySilenceDoesNotClearIt() {
        var dark = back(after: 600)
        dark.answered(monitor, .off)
        _ = dark.saw(online: [monitor], now: 720)
        dark.answered(monitor, .unreadable)
        #expect(dark.contains(monitor))
    }

    @Test func itIsAskedAgainSoTheButtonIsNoticed() {
        var dark = back(after: 5)
        dark.answered(monitor, .unreadable)
        #expect(dark.saw(online: [monitor], now: 200) == [monitor])
        dark.answered(monitor, .on)
        #expect(!dark.contains(monitor))
    }

    @Test func droppingOffAndReturningOverAndOverStaysDark() {
        var dark = back(after: 5)
        dark.answered(monitor, .unreadable)
        // A minute after the cut, but only five seconds after it last left.
        _ = dark.saw(online: [], now: 160)
        _ = dark.saw(online: [monitor], now: 165)
        dark.answered(monitor, .unreadable)
        #expect(dark.contains(monitor))
    }

    @Test func aMonitorThatNeverLeftIsNotAsked() {
        var dark = DarkMonitors()
        dark.powerWasCut(monitor)
        #expect(dark.saw(online: [monitor], now: 500).isEmpty)
        dark.answered(monitor, .on)
        #expect(dark.contains(monitor), "an answer nobody asked for changes nothing")
    }

    @Test func anAnswerFromBeforeASecondCutIsIgnored() {
        var dark = back(after: 5)
        dark.powerWasCut(monitor)
        dark.answered(monitor, .on)
        #expect(dark.contains(monitor))
    }

    @Test func turningItOnFromHereClearsIt() {
        var dark = back(after: 5)
        dark.powerIsOn(monitor)
        #expect(!dark.contains(monitor))
    }

    @Test func whatThePowerReadingMeans() {
        typealias Reading = DarkMonitors.PowerReading
        #expect(Reading(vcp: 1) == .on)
        for value: UInt16 in 2 ... 5 { #expect(Reading(vcp: value) == .off) }
        #expect(Reading(vcp: 0) == .unreadable)
        #expect(Reading(vcp: nil) == .unreadable)
    }
}
