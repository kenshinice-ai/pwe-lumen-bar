import CoreGraphics
import Foundation
import LumenBarCore

/// Staged displays for rendering the menu without the hardware attached.
///
/// The two-display case is the one worth looking at while designing the menu,
/// and it cannot be seen on a laptop with nothing plugged in.
public enum PreviewData {

    public static func sampleCards() -> [DisplayCard] { [builtInCard(), studioCard()] }

    /// An Apple display: no DDC, so no contrast row and no monitor power.
    static func studioCard() -> DisplayCard {
        let current = mode(2560, 1440, scale: 2, hz: 60, dpi: 109)
        var card = externalCard()
        card.info = DisplayInfo(id: 2, name: "Studio Display", isBuiltin: false, isMain: false,
                                vendor: 1552, model: 44586, serial: 1, unitNumber: 1,
                                bounds: CGRect(x: 1440, y: 0, width: 2560, height: 1440),
                                rotation: .zero, backingScale: 2, currentMode: current, mirrorSource: 0,
                                connection: .wired(transport: 8))
        card.brightnessChannel = .displayServices
        card.volumeChannel = .coreAudio
        card.audioDeviceName = "Studio Display Speakers"
        card.contrast = nil
        card.hasDDC = false
        card.refreshOptions = []
        return card
    }

    /// The panel at its busiest: a monitor in a soft mode, a television over AirPlay with nothing
    /// but software dimming, and the built-in panel switched off.
    public static func busyCards() -> [DisplayCard] {
        var soft = externalCard()
        let current = mode(2560, 1440, scale: 1, hz: 60, dpi: 109)
        soft.info = DisplayInfo(id: 2, name: "Philips 27B1U3900", isBuiltin: false, isMain: true,
                                vendor: 16652, model: 2, serial: 3, unitNumber: 1,
                                bounds: CGRect(x: 0, y: 0, width: 2560, height: 1440),
                                rotation: .zero, backingScale: 1, currentMode: current, mirrorSource: 0,
                                connection: .wired(transport: 8))
        soft.currentMode = current
        soft.allModes = [current, mode(2560, 1440, scale: 2, hz: 60, dpi: 109)]
        soft.refreshOptions = []
        soft.contrast = 0.5
        soft.isProtected = true
        soft.isActiveOutput = false
        soft.systemOutputName = "AirPods Pro"
        soft.systemOutputKind = L10n.t("蓝牙", "Bluetooth")
        var tv = externalCard()
        tv.info = DisplayInfo(id: 3, name: "Living Room TV", isBuiltin: false, isMain: false,
                              vendor: 1, model: 2, serial: 0, unitNumber: 2,
                              bounds: CGRect(x: 2560, y: 0, width: 1920, height: 1080),
                              rotation: .zero, backingScale: 1, currentMode: mode(1920, 1080, scale: 2, hz: 60, dpi: 40),
                              mirrorSource: 0, connection: .airPlay)
        tv.currentMode = tv.info.currentMode
        tv.brightnessChannel = .gamma
        tv.volumeChannel = .none
        tv.contrast = nil
        tv.rotationSupported = false
        tv.hasDDC = false
        tv.refreshOptions = []
        return [soft, tv]
    }

    public static func offRecords() -> [OffRecord] {
        [OffRecord(key: "builtin", displayID: 1, name: L10n.t("内建视网膜显示器", "Built-in Retina Display"),
                   reason: .automatic, slot: 1, keyWasShared: false)]
    }

    static func mode(_ width: Int, _ height: Int, scale: Int, hz: Double, dpi: Int) -> DisplayMode {
        DisplayMode(id: "preview:\(width)x\(height)@\(scale)",
                    cgsNumber: nil, cgMode: nil,
                    width: width, height: height,
                    pixelWidth: width * scale, pixelHeight: height * scale,
                    refreshRate: hz, ioFlags: 0x1, dpi: dpi, usableForDesktop: true)
    }

    static func builtInCard() -> DisplayCard {
        let current = mode(1440, 900, scale: 2, hz: 60, dpi: 255)
        var card = DisplayCard(info: DisplayInfo(
            id: 1, name: L10n.t("内建视网膜显示器", "Built-in Retina Display"), isBuiltin: true, isMain: true,
            vendor: 1552, model: 41033, serial: 0, unitNumber: 0,
            bounds: CGRect(x: 0, y: 0, width: 1440, height: 900),
            rotation: .zero, backingScale: 2, currentMode: current, mirrorSource: 0, connection: .builtIn))
        card.brightness = 0.89
        card.brightnessChannel = .displayServices
        card.volume = 0.61
        card.volumeChannel = .coreAudio
        card.audioDeviceName = "MacBook Pro Speakers"
        card.currentMode = current
        card.recommendedModes = [
            mode(1680, 1050, scale: 2, hz: 60, dpi: 298),
            current,
            mode(1280, 800, scale: 2, hz: 60, dpi: 227),
            mode(1024, 640, scale: 2, hz: 60, dpi: 182),
        ]
        card.allModes = card.recommendedModes
        card.rotationSupported = false
        card.isLoaded = true
        return card
    }

    static func externalCard() -> DisplayCard {
        let current = mode(2560, 1440, scale: 2, hz: 60, dpi: 109)
        var card = DisplayCard(info: DisplayInfo(
            id: 2, name: "Philips 27B1U3900", isBuiltin: false, isMain: false,
            vendor: 7789, model: 23456, serial: 12345, unitNumber: 1,
            bounds: CGRect(x: 1440, y: 0, width: 2560, height: 1440),
            rotation: .zero, backingScale: 2, currentMode: current, mirrorSource: 0,
            connection: .wired(transport: 8)))
        card.brightness = 0.55
        card.brightnessChannel = .ddc
        card.volume = 0.30
        card.volumeChannel = .ddc
        card.audioDeviceName = "Philips 27B1U3900"
        card.isActiveOutput = true
        card.contrast = 0.5
        card.currentMode = current
        card.recommendedModes = [
            mode(3840, 2160, scale: 1, hz: 60, dpi: 163),
            current,
            mode(1920, 1080, scale: 2, hz: 60, dpi: 82),
        ]
        card.allModes = card.recommendedModes
        card.refreshOptions = [current, mode(2560, 1440, scale: 2, hz: 50, dpi: 109)]
        card.rotationSupported = true
        card.hasDDC = true
        card.isLoaded = true
        return card
    }
}
