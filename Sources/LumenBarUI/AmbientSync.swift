import AppKit
import Foundation
import LumenBarCore

/// Makes external displays follow the built-in panel's brightness.
///
/// A MacBook's built-in display has an ambient light sensor and macOS keeps it
/// adjusted; an external monitor has neither, and stays at whatever it was set
/// to when the room was a different brightness. This watches the built-in value
/// and moves the others with it, keeping the ratio each display had when the
/// user turned the feature on — so a deliberately dimmer second screen stays
/// proportionally dimmer.
@MainActor
final class AmbientSync {
    private static let interval: TimeInterval = 5

    private var timer: Timer?
    private var follow = AmbientFollow()
    private var hasFollowers = false
    private var screensAsleep = false
    private let onAdjust: (DisplayInfo, Double) -> Void
    /// A display that was set to follow while the built-in panel was off has no ratio yet.
    private let onNeedsRatio: (DisplayInfo, Double) -> Void

    init(onAdjust: @escaping (DisplayInfo, Double) -> Void,
         onNeedsRatio: @escaping (DisplayInfo, Double) -> Void) {
        self.onAdjust = onAdjust
        self.onNeedsRatio = onNeedsRatio
        let center = NSWorkspace.shared.notificationCenter
        for (name, asleep) in [(NSWorkspace.screensDidSleepNotification, true),
                               (NSWorkspace.screensDidWakeNotification, false)] {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.screensChanged(asleep: asleep) }
            }
        }
    }

    deinit { timer?.invalidate() }

    /// Runs only while at least one display is set to follow.
    func update(hasFollowers: Bool) {
        self.hasFollowers = hasFollowers
        startOrStop()
    }

    private func screensChanged(asleep: Bool) {
        screensAsleep = asleep
        startOrStop()
    }

    private func startOrStop() {
        let shouldRun = hasFollowers && !screensAsleep
        if shouldRun, timer == nil {
            let timer = Timer.scheduledTimer(withTimeInterval: Self.interval, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.tick() }
            }
            // Nobody notices a second. The Mac gets to wake once for several things.
            timer.tolerance = 1
            self.timer = timer
            tick()
        } else if !shouldRun, timer != nil {
            timer?.invalidate()
            timer = nil
        }
    }

    private func tick() {
        guard let builtIn = BrightnessEngine.shared.builtInBrightness(), follow.shouldMove(for: builtIn) else { return }
        for display in DisplayRegistry.shared.onlineDisplays() where !display.isBuiltin {
            guard let preferences = DisplaySettingsStore.shared.preferences(for: display.persistentKey),
                  preferences.followsBuiltIn == true else { continue }
            if let ratio = preferences.followRatio {
                onAdjust(display, AmbientFollow.target(builtIn: builtIn, ratio: ratio))
            } else {
                onNeedsRatio(display, builtIn)
            }
        }
    }
}
