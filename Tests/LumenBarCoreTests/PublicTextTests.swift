import Testing
@testable import LumenBarCore

/// What "Copy" in About puts on the clipboard ends up in public issues.
struct PublicTextTests {
    @Test func takesOutSerialsAndTheHomeFolder() {
        let text = """
        Identity  vendor 0x610 · product 0xae2a · serial 987654
        Persistent key  1552-44586-987654
        restore check: records=[16652-2-445566]
        saved to /Users/someone/Desktop/a.png
        """
        let clean = PublicText.scrub(text, serials: [987654], home: "/Users/someone")
        #expect(!clean.contains("987654"))
        #expect(!clean.contains("445566"))
        #expect(!clean.contains("someone"))
        #expect(clean.contains("1552-44586-…"))
        #expect(clean.contains("0xae2a"))
        #expect(clean.contains("~/Desktop/a.png"))
    }

    @Test func leavesOrdinaryNumbersAlone() {
        let text = "12-31 21:44:05.813 mode 2560x1440 at 60 Hz, DDC 1"
        #expect(PublicText.scrub(text, serials: [0, 1, 60], home: "/") == text)
    }
}
