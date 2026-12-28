import Foundation
import Testing
@testable import LumenBarCore

@Suite("Reverting always means the look from before the first unconfirmed change")
struct UnconfirmedChangeTests {
    private var change = UnconfirmedChange<String>()

    @Test mutating func oneChangeRevertsToWhereItStarted() {
        _ = change.begin(key: "tv", current: "A", target: "B")
        let back = change.revert()
        #expect(back?.original == "A")
        #expect(change.entry == nil)
    }

    @Test mutating func pickingAgainKeepsTheFirstLookAsTheWayBack() {
        // The bug: B then C within 15 seconds reverted to B, which nobody had confirmed.
        let b = change.begin(key: "tv", current: "A", target: "B")
        let c = change.begin(key: "tv", current: "B", target: "C")
        #expect(!change.isCurrent(b.number))
        #expect(change.isCurrent(c.number))
        #expect(c.original == "A")
        let back = change.revert()
        #expect(back?.original == "A")
    }

    @Test mutating func aSecondPickBeforeTheFirstLandedStillKnowsTheWayBack() {
        _ = change.begin(key: "tv", current: "A", target: "B")
        let c = change.begin(key: "tv", current: "A", target: "C")
        #expect(c.original == "A" && c.latest == "C")
    }

    @Test mutating func keepingStoresTheLatestPick() {
        _ = change.begin(key: "tv", current: "A", target: "B")
        _ = change.begin(key: "tv", current: "B", target: "C")
        let kept = change.keep { $0.latest == "C" }
        #expect(kept?.latest == "C")
        #expect(change.entry == nil)
    }

    @Test mutating func keepingSomethingThatIsNotOnScreenStoresNothing() {
        _ = change.begin(key: "tv", current: "A", target: "C")
        let kept = change.keep { _ in false }
        #expect(kept == nil)
        #expect(change.entry == nil)
    }

    @Test mutating func aRefusedSecondPickLeavesTheFirstUnconfirmed() {
        _ = change.begin(key: "tv", current: "A", target: "B")
        let c = change.begin(key: "tv", current: "B", target: "C")
        let open = change.refused(c.number, stillShowing: "B")
        #expect(open?.latest == "B")
        #expect(open?.original == "A")
    }

    @Test mutating func aRefusedFirstPickLeavesNothingOpen() {
        let b = change.begin(key: "tv", current: "A", target: "B")
        let open = change.refused(b.number, stillShowing: "A")
        #expect(open == nil)
        #expect(change.entry == nil)
    }

    @Test mutating func anOlderPickFinishingLateChangesNothing() {
        let b = change.begin(key: "tv", current: "A", target: "B")
        _ = change.begin(key: "tv", current: "A", target: "C")
        let open = change.refused(b.number, stillShowing: "A")
        #expect(open == nil)
        #expect(change.entry?.latest == "C")
    }

    @Test mutating func afterAnAnswerTheNextChangeStartsFresh() {
        _ = change.begin(key: "tv", current: "A", target: "B")
        _ = change.keep { _ in true }
        let next = change.begin(key: "monitor", current: "X", target: "Y")
        #expect(next.original == "X")
    }
}

@Suite("Confirming goes by what was changed")
struct ScreenLookTests {
    private func mode(_ id: String) -> DisplayMode {
        DisplayMode(id: id, cgsNumber: nil, cgMode: nil, width: 1, height: 1, pixelWidth: 1, pixelHeight: 1,
                    refreshRate: 60, ioFlags: 1, dpi: nil, usableForDesktop: true)
    }

    @Test func turningIsConfirmedEvenIfTheModeWasRenumbered() {
        var change = UnconfirmedChange<ScreenLook>()
        let entry = change.begin(key: "tv", current: .init(mode: mode("1"), rotation: .zero),
                                 target: .init(mode: mode("1"), rotation: .ninety))
        #expect(ScreenLook(mode: mode("9"), rotation: .ninety).confirms(entry))
        #expect(!ScreenLook(mode: mode("1"), rotation: .zero).confirms(entry))
    }

    @Test func aResolutionIsConfirmedOnlyByThatResolution() {
        var change = UnconfirmedChange<ScreenLook>()
        let entry = change.begin(key: "tv", current: .init(mode: mode("1"), rotation: .zero),
                                 target: .init(mode: mode("2"), rotation: .zero))
        #expect(ScreenLook(mode: mode("2"), rotation: .zero).confirms(entry))
        #expect(!ScreenLook(mode: mode("1"), rotation: .zero).confirms(entry))
    }
}
