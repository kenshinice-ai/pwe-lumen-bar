import CoreGraphics
import Testing
@testable import LumenBarCore

@Suite("A preset gives each display its own saved state")
struct PresetPairingTests {
    private func display(_ id: CGDirectDisplayID, serial: UInt32) -> DisplayInfo {
        DisplayInfo(id: id, name: "\(id)", isBuiltin: false, isMain: false, vendor: 1, model: 1, serial: serial,
                    unitNumber: 0, bounds: .zero, rotation: .zero, backingScale: 1, currentMode: nil, mirrorSource: 0)
    }
    private func saved(_ key: String, _ name: String) -> DisplaySnapshot {
        DisplaySnapshot(persistentKey: key, displayName: name)
    }

    @Test func byIdentity() {
        let pairs = PresetStore.pairs([saved("1-1-7", "b"), saved("1-1-5", "a")], [display(2, serial: 5), display(3, serial: 7)])
        #expect(pairs.map(\.1.id) == [3, 2])
    }

    @Test func twinsGetOneEach() {
        let pairs = PresetStore.pairs([saved("1-1-0", "a"), saved("1-1-0", "b")], [display(2, serial: 0), display(3, serial: 0)])
        #expect(pairs.map(\.0.displayName) == ["a", "b"])
        #expect(pairs.map(\.1.id) == [2, 3])
    }

    @Test func whatIsNotAttachedIsSkipped() {
        #expect(PresetStore.pairs([saved("1-1-9", "x")], [display(2, serial: 5)]).isEmpty)
    }
}
