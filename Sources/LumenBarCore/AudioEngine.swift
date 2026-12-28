import CoreAudio
import Foundation

/// Per-display volume.
///
/// A monitor's speakers reach macOS one of two ways: as a CoreAudio output
/// device carried over HDMI/DisplayPort (the common case, and the one where
/// volume changes are exact), or only through DDC VCP 0x62. PWE Lumen Bar prefers
/// CoreAudio and falls back to DDC.
public final class AudioEngine {
    public static let shared = AudioEngine()

    public struct Device: Equatable {
        public let id: AudioDeviceID
        public let name: String
        public let uid: String
        public let transport: UInt32
        public var isBuiltin: Bool { transport == kAudioDeviceTransportTypeBuiltIn }
        public var isDisplayAttached: Bool {
            transport == kAudioDeviceTransportTypeHDMI || transport == kAudioDeviceTransportTypeDisplayPort
        }
        public var isBluetooth: Bool {
            transport == kAudioDeviceTransportTypeBluetooth
                || transport == kAudioDeviceTransportTypeBluetoothLE
        }
        public var isAirPlay: Bool { transport == kAudioDeviceTransportTypeAirPlay }
        /// Aggregate and multi-output devices, loopback drivers, virtual mixers.
        public var isVirtual: Bool {
            transport == kAudioDeviceTransportTypeVirtual
                || transport == kAudioDeviceTransportTypeAggregate
        }

        /// How to describe this output to the user in one word.
        public var kindLabel: String {
            if isAirPlay { return "AirPlay" }
            if isBluetooth { return L10n.t("蓝牙", "Bluetooth") }
            if isBuiltin { return L10n.t("内建扬声器", "Built-in speakers") }
            if isVirtual { return L10n.t("虚拟设备", "Virtual device") }
            if isDisplayAttached { return L10n.t("显示器", "Display") }
            return L10n.t("外部设备", "External device")
        }
    }

    /// Where the sound is going right now, seen from one display.
    ///
    /// The volume keys must follow this, not the pointer: turning a monitor's
    /// speakers up while the audio is coming out of AirPods moves a slider
    /// nobody can hear.
    public enum OutputRouting: Equatable {
        /// The system output *is* this display's own audio endpoint.
        case thisDisplay(Device)
        /// Something else is playing — built-in speakers, Bluetooth, AirPlay, a DAC.
        case elsewhere(Device)
        case unknown
    }

    // 'vmvc' — the virtual main volume, the same scalar the volume keys move.
    private let virtualMainVolume: AudioObjectPropertySelector = 0x766D_7663
    private let muteSelector: AudioObjectPropertySelector = kAudioDevicePropertyMute
    private let volumeScalar: AudioObjectPropertySelector = kAudioDevicePropertyVolumeScalar

    private init() {}

    // MARK: - Enumeration

    public func outputDevices() -> [Device] {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject),
                                             &address, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject),
                                         &address, 0, nil, &size, &ids) == noErr else { return [] }

        return ids.compactMap { id in
            guard hasOutputStreams(id) else { return nil }
            return Device(id: id,
                          name: stringProperty(id, kAudioObjectPropertyName) ?? L10n.t("未知设备", "Unknown device"),
                          uid: stringProperty(id, kAudioDevicePropertyDeviceUID) ?? "",
                          transport: numericProperty(id, kAudioDevicePropertyTransportType) ?? 0)
        }
    }

    private func hasOutputStreams(_ id: AudioDeviceID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreamConfiguration,
            mScope: kAudioObjectPropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size) == noErr, size > 0 else { return false }
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: 16)
        defer { buffer.deallocate() }
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, buffer) == noErr else { return false }
        let list = buffer.assumingMemoryBound(to: AudioBufferList.self)
        return UnsafeMutableAudioBufferListPointer(list).contains { $0.mNumberChannels > 0 }
    }

    private func stringProperty(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var address = AudioObjectPropertyAddress(mSelector: selector,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var size = UInt32(MemoryLayout<CFString?>.size)
        var value: CFString?
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value as String?
    }

    private func numericProperty(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) -> UInt32? {
        var address = AudioObjectPropertyAddress(mSelector: selector,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var size = UInt32(MemoryLayout<UInt32>.size)
        var value: UInt32 = 0
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value
    }

    // MARK: - Display pairing

    /// Best-effort match from a display to the audio device it carries.
    ///
    /// Transport is a weak signal and must not gate the name match: an Apple
    /// Studio Display carries its audio over USB, not over the video link, so
    /// requiring HDMI/DisplayPort here used to reject a device literally named
    /// after the monitor.
    public func device(for display: DisplayInfo) -> Device? {
        device(for: display, in: outputDevices())
    }

    /// Enumerating CoreAudio is not free, and a key press wants to pair every
    /// display at once — so the device list can be passed in.
    public func device(for display: DisplayInfo, in devices: [Device]) -> Device? {
        if display.isBuiltin {
            return devices.first { $0.isBuiltin }
        }

        // The built-in speakers must never be offered as an external display's
        // output, whatever the name similarity.
        let candidates = devices.filter { !$0.isBuiltin }

        // By the system's name: a display its owner renamed is still called what it was here.
        let exact = candidates.filter { $0.name.caseInsensitiveCompare(display.systemName) == .orderedSame }
        if exact.count > 1 {
            let twins = DisplayRegistry.shared.onlineDisplays().filter {
                !$0.isBuiltin && $0.systemName.caseInsensitiveCompare(display.systemName) == .orderedSame
            }
            let index = Self.pick(serial: display.serial, position: twins.firstIndex { $0.id == display.id } ?? 0,
                                  uids: exact.map(\.uid))
            return exact[index]
        }
        if let only = exact.first { return only }

        if let byName = candidates.first(where: {
            $0.name.localizedCaseInsensitiveContains(display.systemName)
                || display.systemName.localizedCaseInsensitiveContains($0.name)
        }) { return byName }

        // Last resort: a lone device on the video link itself.
        let onVideoLink = candidates.filter(\.isDisplayAttached)
        return onVideoLink.count == 1 ? onVideoLink[0] : nil
    }

    /// Which of several devices with the same name belongs to a display: the one whose UID holds
    /// the display's serial, or else the one in the same position. Position is a guess, but it
    /// gives two monitors two different devices, where taking the first gave both the same one.
    static func pick(serial: UInt32, position: Int, uids: [String]) -> Int {
        if serial > 9999 {
            let forms = [String(serial), String(serial, radix: 16)]
            let hits = uids.indices.filter { index in
                forms.contains { uids[index].range(of: $0, options: .caseInsensitive) != nil }
            }
            if hits.count == 1 { return hits[0] }
        }
        return min(position, uids.count - 1)
    }

    // MARK: - The device that is actually playing

    /// The system's current output device — what the volume keys move natively.
    public func defaultOutputDevice() -> Device? {
        defaultOutputDevice(in: outputDevices())
    }

    public func defaultOutputDevice(in devices: [Device]) -> Device? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var id: AudioDeviceID = 0
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject),
                                         &address, 0, nil, &size, &id) == noErr, id != 0 else { return nil }
        return devices.first { $0.id == id }
    }

    /// Is this display's own audio endpoint the one the system is playing through?
    public func routing(for display: DisplayInfo) -> OutputRouting {
        routing(for: display, in: outputDevices())
    }

    public func routing(for display: DisplayInfo, in devices: [Device]) -> OutputRouting {
        guard let current = defaultOutputDevice(in: devices) else { return .unknown }
        // The built-in speakers belong to the Mac, not to its panel. Treating
        // them as the built-in display's output would hand PWE Lumen Bar every volume
        // key on a laptop with nothing plugged in — macOS already does that
        // job perfectly, HUD and feedback click included.
        if display.isBuiltin { return .elsewhere(current) }
        if let paired = device(for: display, in: devices), paired.id == current.id {
            return .thisDisplay(paired)
        }
        return .elsewhere(current)
    }

    /// The external display whose speakers are the current system output, if any.
    ///
    /// This is the whole test for whether PWE Lumen Bar may take the volume keys over:
    /// when it returns nil the sound is coming from somewhere PWE Lumen Bar has no
    /// business touching — AirPods, an AirPlay speaker, a USB DAC, the Mac's
    /// own speakers — and the keys belong to macOS.
    public func displayOwningOutput(among displays: [DisplayInfo]) -> (display: DisplayInfo, device: Device)? {
        let devices = outputDevices()
        guard let current = defaultOutputDevice(in: devices) else { return nil }
        for display in displays where !display.isBuiltin {
            if let paired = device(for: display, in: devices), paired.id == current.id {
                return (display, current)
            }
        }
        return nil
    }

    /// Fires when the user switches output — plugging in AirPods, picking an
    /// AirPlay speaker in Control Centre — so the menu can stop claiming a
    /// monitor's slider is what you are hearing.
    public static let defaultOutputDidChange = Notification.Name("PWELumenBarDefaultOutputDidChange")

    private var outputListener: AudioObjectPropertyListenerBlock?

    public func startWatchingDefaultOutput() {
        guard outputListener == nil else { return }
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        let listener: AudioObjectPropertyListenerBlock = { _, _ in
            NotificationCenter.default.post(name: AudioEngine.defaultOutputDidChange, object: nil)
        }
        guard AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject),
                                                  &address, DispatchQueue.main, listener) == noErr else {
            Log.debug("audio: could not observe the default output device")
            return
        }
        outputListener = listener
    }

    public func channel(for display: DisplayInfo) -> VolumeChannel {
        // Having a device is not enough — a DisplayPort audio endpoint often
        // exposes no volume at all, in which case DDC is the real channel.
        if let device = device(for: display), volume(of: device) != nil { return .coreAudio }
        if let ddc = DDCRegistry.shared.service(for: display), ddc.read(.volume) != nil { return .ddc }
        return .none
    }

    // MARK: - Volume

    public func volume(of display: DisplayInfo) -> Double? {
        if let device = device(for: display), let level = volume(of: device) { return level }
        return DDCRegistry.shared.service(for: display)?.read(.volume)?.percent
    }

    public func volume(of device: Device) -> Double? {
        var address = AudioObjectPropertyAddress(mSelector: virtualMainVolume,
                                                 mScope: kAudioObjectPropertyScopeOutput,
                                                 mElement: kAudioObjectPropertyElementMain)
        var size = UInt32(MemoryLayout<Float32>.size)
        var value: Float32 = 0
        if AudioObjectHasProperty(device.id, &address),
           AudioObjectGetPropertyData(device.id, &address, 0, nil, &size, &value) == noErr {
            return Double(value)
        }
        // Devices without a main volume still expose per-channel scalars.
        address.mSelector = volumeScalar
        for element in UInt32(1) ... UInt32(2) {
            address.mElement = element
            size = UInt32(MemoryLayout<Float32>.size)
            if AudioObjectHasProperty(device.id, &address),
               AudioObjectGetPropertyData(device.id, &address, 0, nil, &size, &value) == noErr {
                return Double(value)
            }
        }
        return nil
    }

    @discardableResult
    public func setVolume(_ level: Double, for display: DisplayInfo) -> Bool {
        let clamped = min(max(level, 0), 1)
        if let device = device(for: display), volume(of: device) != nil,
           setVolume(clamped, for: device) { return true }
        guard let ddc = DDCRegistry.shared.service(for: display) else { return false }
        let maximum = ddc.read(.volume)?.maximum ?? 100
        return ddc.write(.volume, value: UInt16((clamped * Double(maximum)).rounded()))
    }

    @discardableResult
    public func setVolume(_ level: Double, for device: Device) -> Bool {
        var value = Float32(min(max(level, 0), 1))
        var address = AudioObjectPropertyAddress(mSelector: virtualMainVolume,
                                                 mScope: kAudioObjectPropertyScopeOutput,
                                                 mElement: kAudioObjectPropertyElementMain)
        let size = UInt32(MemoryLayout<Float32>.size)
        if AudioObjectHasProperty(device.id, &address),
           AudioObjectSetPropertyData(device.id, &address, 0, nil, size, &value) == noErr {
            return true
        }
        address.mSelector = volumeScalar
        var wrote = false
        for element in UInt32(1) ... UInt32(2) {
            address.mElement = element
            if AudioObjectHasProperty(device.id, &address),
               AudioObjectSetPropertyData(device.id, &address, 0, nil, size, &value) == noErr {
                wrote = true
            }
        }
        return wrote
    }

    // MARK: - Mute

    /// How a display can be made silent, best first.
    ///
    /// A DisplayPort endpoint is often a device with no mute and no volume at all, and that is the
    /// very case where this app takes the volume keys over. Having found a device must therefore
    /// not end the search.
    public enum MuteRoute: Equatable, Sendable {
        /// The audio device's own mute.
        case device
        /// The monitor's mute, VCP 0x8D.
        case monitor
        /// No mute anywhere: the volume goes to zero and the old value is remembered.
        case volumeToZero
        case none

        public static func choose(deviceHasMute: Bool, monitorHasMute: Bool, hasVolume: Bool) -> MuteRoute {
            if deviceHasMute { return .device }
            if monitorHasMute { return .monitor }
            return hasVolume ? .volumeToZero : .none
        }
    }

    public func muteRoute(for display: DisplayInfo) -> MuteRoute {
        let device = device(for: display)
        if let device, canMute(device) { return .device }
        return .choose(deviceHasMute: false,
                       monitorHasMute: DDCRegistry.shared.supports(.mute, on: display),
                       hasVolume: volume(of: display) != nil)
    }

    private func muteAddress() -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: muteSelector,
                                   mScope: kAudioObjectPropertyScopeOutput,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    private func canMute(_ device: Device) -> Bool {
        var address = muteAddress()
        var settable: DarwinBoolean = false
        return AudioObjectHasProperty(device.id, &address)
            && AudioObjectIsPropertySettable(device.id, &address, &settable) == noErr
            && settable == true
    }

    /// Volumes to go back to, for displays muted by turning the volume down. In the shared
    /// settings, so quitting while muted does not lose them and `pwelumenctl` sees the same thing.
    private static let mutedVolumesKey = "mutedVolumes"
    private var mutedVolumes: [String: Double] {
        get { Defaults.shared.dictionary(forKey: Self.mutedVolumesKey) as? [String: Double] ?? [:] }
        set { Defaults.shared.set(newValue, forKey: Self.mutedVolumesKey) }
    }

    /// The volume unmuting would go back to, when mute is done by turning the volume down.
    public func rememberedVolume(of display: DisplayInfo) -> Double? {
        mutedVolumes[display.persistentKey]
    }

    /// The volume is being set by hand, which ends a mute the way it does on macOS.
    public func endMuteForNewVolume(on display: DisplayInfo) {
        switch muteRoute(for: display) {
        case .device, .monitor: setMuted(false, for: display)
        case .volumeToZero: mutedVolumes[display.persistentKey] = nil
        case .none: break
        }
    }

    public func isMuted(_ display: DisplayInfo) -> Bool? {
        switch muteRoute(for: display) {
        case .device:
            guard let device = device(for: display) else { return nil }
            var address = muteAddress()
            var size = UInt32(MemoryLayout<UInt32>.size)
            var value: UInt32 = 0
            guard AudioObjectGetPropertyData(device.id, &address, 0, nil, &size, &value) == noErr else { return nil }
            return value == 1
        case .monitor:
            return DDCRegistry.shared.service(for: display)?.read(.mute).map { $0.current == 1 }
        case .volumeToZero:
            // Turned up on the monitor itself since: no longer muted.
            return rememberedVolume(of: display) != nil && (volume(of: display) ?? 0) < 0.005
        case .none:
            return nil
        }
    }

    @discardableResult
    public func setMuted(_ muted: Bool, for display: DisplayInfo) -> Bool {
        switch muteRoute(for: display) {
        case .device:
            guard let device = device(for: display) else { return false }
            var value: UInt32 = muted ? 1 : 0
            var address = muteAddress()
            return AudioObjectSetPropertyData(device.id, &address, 0, nil,
                                              UInt32(MemoryLayout<UInt32>.size), &value) == noErr
        case .monitor:
            // DDC audio mute: 1 mutes, 2 restores.
            return DDCRegistry.shared.service(for: display)?.write(.mute, value: muted ? 1 : 2) ?? false
        case .volumeToZero:
            let key = display.persistentKey
            if muted {
                guard let current = volume(of: display), setVolume(0, for: display) else { return false }
                if current > 0 { mutedVolumes[key] = current }
                return true
            }
            guard let old = mutedVolumes[key], setVolume(old, for: display) else { return false }
            mutedVolumes[key] = nil
            return true
        case .none:
            return false
        }
    }
}
