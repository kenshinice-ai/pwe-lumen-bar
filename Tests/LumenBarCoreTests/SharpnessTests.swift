import Testing
@testable import LumenBarCore

/// The card offers a sharper mode only when it changes nothing but the sharpness.
struct SharpnessTests {
    private func mode(_ id: String, _ width: Int, _ height: Int, scale: Int, hz: Double = 60) -> DisplayMode {
        DisplayMode(id: id, cgsNumber: nil, cgMode: nil, width: width, height: height, pixelWidth: width * scale,
                    pixelHeight: height * scale, refreshRate: hz, ioFlags: 0, dpi: nil, usableForDesktop: true)
    }

    @Test func offersTheSameSizeInHiDPI() {
        let soft = mode("soft", 2560, 1440, scale: 1)
        let sharp = mode("sharp", 2560, 1440, scale: 2)
        #expect(Sharpness.sharperAtTheSameSize(than: soft, among: [soft, sharp])?.id == "sharp")
    }

    @Test func offersNothingWhenAlreadySharp() {
        let sharp = mode("sharp", 2560, 1440, scale: 2)
        #expect(Sharpness.sharperAtTheSameSize(than: sharp, among: [sharp]) == nil)
        #expect(Sharpness.sharperAtTheSameSize(than: nil, among: [sharp]) == nil)
    }

    @Test func neverOffersADifferentSize() {
        let soft = mode("soft", 2560, 1440, scale: 1)
        #expect(Sharpness.sharperAtTheSameSize(than: soft, among: [soft, mode("other", 1920, 1080, scale: 2)]) == nil)
    }

    @Test func keepsTheRefreshRateWhenItCan() {
        let soft = mode("soft", 2560, 1440, scale: 1, hz: 120)
        let modes = [mode("60", 2560, 1440, scale: 2, hz: 60), mode("120", 2560, 1440, scale: 2, hz: 120)]
        #expect(Sharpness.sharperAtTheSameSize(than: soft, among: modes)?.id == "120")
        #expect(Sharpness.sharperAtTheSameSize(than: soft, among: [modes[0]])?.id == "60")
    }
}
