import Foundation
import Testing
@testable import LumenBarCore

@Suite("A slow reading never undoes a newer move")
struct TouchLogTests {
    private let start = Date(timeIntervalSince1970: 1000)

    @Test func aMoveDuringTheReadingWins() {
        var log = TouchLog<String>()
        log.touch("brightness", at: start.addingTimeInterval(0.2))
        #expect(log.isNewer("brightness", thanReadingFrom: start))
        #expect(!log.isNewer("volume", thanReadingFrom: start))
    }

    @Test func aMoveJustBeforeItWinsBecauseTheWriteLags() {
        var log = TouchLog<String>(writeDelay: 0.6)
        log.touch("brightness", at: start.addingTimeInterval(-0.3))
        #expect(log.isNewer("brightness", thanReadingFrom: start))
    }

    @Test func anOldMoveDoesNotHideTheHardware() {
        var log = TouchLog<String>(writeDelay: 0.6)
        log.touch("brightness", at: start.addingTimeInterval(-5))
        #expect(!log.isNewer("brightness", thanReadingFrom: start))
    }
}
