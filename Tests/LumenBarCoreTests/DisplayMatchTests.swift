import CoreGraphics
import Testing
@testable import LumenBarCore

@Suite("Acting on a display means that display, never its twin")
struct DisplayMatchTests {
    private typealias Shown = (id: CGDirectDisplayID, key: String)

    private func find(_ id: CGDirectDisplayID, _ key: String, among online: [Shown]) -> String {
        switch DisplayMatch<Shown>.find(id: id, key: key, among: online, id: { $0.id }, key: { $0.key }) {
        case .found(let display): return "found \(display.id)"
        case .gone: return "gone"
        case .ambiguous: return "ambiguous"
        }
    }

    @Test func theRightOneOfTwoTwins() {
        // The bug: pressing Turn off on the right-hand one switched off the left-hand one.
        #expect(find(6, "DEL-1-0", among: [(5, "DEL-1-0"), (6, "DEL-1-0")]) == "found 6")
    }

    @Test func aNewIDIsFollowedByIdentity() {
        #expect(find(5, "DEL-1-7", among: [(1, "builtin"), (9, "DEL-1-7")]) == "found 9")
    }

    @Test func twinsWithNewIDsAreNotGuessed() {
        #expect(find(5, "DEL-1-0", among: [(8, "DEL-1-0"), (9, "DEL-1-0")]) == "ambiguous")
    }

    @Test func anIDReusedBySomethingElseDoesNotCount() {
        #expect(find(5, "DEL-1-7", among: [(5, "builtin")]) == "gone")
    }
}
