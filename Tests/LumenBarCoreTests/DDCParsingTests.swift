import Testing
@testable import LumenBarCore

@Suite("What a monitor's reply says")
struct DDCParsingTests {
    /// source, length, opcode, result, control, type, maximum ×2, current ×2, checksum
    private func reply(_ vcp: VCP, result: UInt8 = 0, maximum: UInt16 = 100, current: UInt16 = 42) -> [UInt8] {
        [0x6E, 0x88, 0x02, result, vcp.rawValue, 0x00, UInt8(maximum >> 8), UInt8(maximum & 0xFF),
         UInt8(current >> 8), UInt8(current & 0xFF), 0x00, 0x00]
    }

    @Test func aReplyIsReadWhereverItStarts() {
        let reading = DDCService.parse(reply(.brightness, maximum: 400, current: 300), expecting: .brightness)
        #expect(reading?.current == 300 && reading?.maximum == 400 && reading?.percent == 0.75)
        let shifted = Array(reply(.brightness).dropFirst()) + [0]
        #expect(DDCService.parse(shifted, expecting: .brightness)?.current == 42)
    }

    @Test func anAnswerToAnotherQuestionIsNotTaken() {
        #expect(DDCService.parse(reply(.contrast), expecting: .brightness) == nil)
    }

    @Test func unsupportedAndNonsenseAreNothing() {
        #expect(DDCService.parse(reply(.mute, result: 1), expecting: .mute) == nil)
        #expect(DDCService.parse([], expecting: .mute) == nil)
        #expect(DDCService.parse([0x02, 0x00, 0x10], expecting: .brightness) == nil)
        #expect(DDCService.parse([UInt8](repeating: 0, count: 12), expecting: .brightness) == nil)
    }

    @Test func aZeroRangeIsNotDividedBy() {
        #expect(DDCService.parse(reply(.volume, maximum: 0), expecting: .volume)?.percent == 0)
    }

    @Test func aCapabilityChunkMustAnswerTheOffsetAsked() {
        let chunk: [UInt8] = [0x6E, 0x85, 0xE3, 0x00, 0x20, 0x28, 0x70, 0x00]
        #expect(DDCService.parseCapabilityChunk(chunk, expecting: 0x20).map(Array.init) == [0x28, 0x70])
        #expect(DDCService.parseCapabilityChunk(chunk, expecting: 0x00) == nil)
        // A length running past the end is cut there, not read beyond it.
        #expect(DDCService.parseCapabilityChunk([0x6E, 0xA3, 0xE3, 0x00, 0x00, 0x28, 0x70], expecting: 0).map(Array.init) == [0x28, 0x70])
    }
}
