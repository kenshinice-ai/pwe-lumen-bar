import CoreGraphics
import CoreAudio
import Testing
@testable import LumenBarCore

@Suite("A display keeps its speakers whatever it is called")
struct AudioPairingTests {
    private func display(_ name: String, system: String, serial: UInt32 = 0) -> DisplayInfo {
        DisplayInfo(id: 2, name: name, systemName: system, isBuiltin: false, isMain: false, vendor: 1, model: 1,
                    serial: serial, unitNumber: 0, bounds: .zero, rotation: .zero, backingScale: 1,
                    currentMode: nil, mirrorSource: 0)
    }
    private let devices = [
        AudioEngine.Device(id: 10, name: "AirPods Pro", uid: "a", transport: kAudioDeviceTransportTypeBluetooth),
        AudioEngine.Device(id: 11, name: "Studio Display", uid: "b", transport: kAudioDeviceTransportTypeUSB),
    ]

    @Test func aRenamedDisplayStillFindsThem() {
        let found = AudioEngine.shared.device(for: display("左侧 4K", system: "Studio Display"), in: devices)
        #expect(found?.id == 11)
    }

    @Test func aNicknameDoesNotCatchSomebodyElses() {
        // "Air" used to match "AirPods Pro", and the slider moved the earphones.
        let found = AudioEngine.shared.device(for: display("Air", system: "Studio Display"), in: devices)
        #expect(found?.id == 11)
    }

    @Test func theSerialInTheUIDDecidesBetweenTwins() {
        #expect(AudioEngine.pick(serial: 123456, position: 0, uids: ["x:999", "x:123456"]) == 1)
        #expect(AudioEngine.pick(serial: 0xABCDEF, position: 0, uids: ["x", "y:abcdef:z"]) == 1)
    }

    @Test func withoutOneTwinsGetDifferentDevices() {
        #expect(AudioEngine.pick(serial: 0, position: 0, uids: ["a", "b"]) == 0)
        #expect(AudioEngine.pick(serial: 0, position: 1, uids: ["a", "b"]) == 1)
        #expect(AudioEngine.pick(serial: 0, position: 5, uids: ["a", "b"]) == 1)
    }
}
