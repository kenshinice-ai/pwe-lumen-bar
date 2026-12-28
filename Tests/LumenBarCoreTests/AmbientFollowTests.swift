import Testing
@testable import LumenBarCore

@Suite("Following the built-in panel")
struct AmbientFollowTests {
    private func moves(_ readings: [Double]) -> Int {
        var follow = AmbientFollow()
        return readings.filter { follow.shouldMove(for: $0) }.count
    }

    @Test func theFirstReadingIsWhereItStarts() { #expect(moves([0.7]) == 0) }
    @Test func aRealChangeMovesIt() { #expect(moves([0.7, 0.5]) == 1) }
    @Test func noiseDoesNot() { #expect(moves([0.7, 0.705, 0.698, 0.7]) == 0) }
    @Test func aSlowSunsetDoes() {
        #expect(moves((0 ... 100).map { 0.8 - Double($0) * 0.004 }) > 30)
    }

    @Test func theRatioIsKept() {
        let ratio = AmbientFollow.ratio(of: 0.4, to: 0.8)
        #expect(ratio == 0.5)
        #expect(AmbientFollow.target(builtIn: 0.6, ratio: ratio ?? 0) == 0.3)
        #expect(AmbientFollow.target(builtIn: 0.9, ratio: 1.5) == 1)
        #expect(AmbientFollow.ratio(of: 0.4, to: 0) == nil && AmbientFollow.ratio(of: 0.4, to: nil) == nil)
    }
}
