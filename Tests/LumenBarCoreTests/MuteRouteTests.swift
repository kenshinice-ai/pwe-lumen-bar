import Testing
@testable import LumenBarCore

@Suite("Mute works where volume does")
struct MuteRouteTests {
    private func route(device: Bool, monitor: Bool, volume: Bool) -> AudioEngine.MuteRoute {
        .choose(deviceHasMute: device, monitorHasMute: monitor, hasVolume: volume)
    }

    @Test func theDeviceComesFirst() { #expect(route(device: true, monitor: true, volume: true) == .device) }

    @Test func aDeviceWithoutMuteFallsThroughToTheMonitor() {
        // DisplayPort audio: a device is there, and it has neither volume nor mute.
        #expect(route(device: false, monitor: true, volume: true) == .monitor)
    }

    @Test func aMonitorWithVolumeOnlyIsTurnedDown() {
        #expect(route(device: false, monitor: false, volume: true) == .volumeToZero)
    }

    @Test func nothingToMuteIsSaid() { #expect(route(device: false, monitor: false, volume: false) == .none) }
}
