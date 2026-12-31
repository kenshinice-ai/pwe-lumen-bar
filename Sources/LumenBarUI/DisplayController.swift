import AppKit
import Combine
import CoreGraphics
import Foundation
import LumenBarCore
import SwiftUI

/// Everything the UI knows about one display.
public struct DisplayCard: Identifiable {
    public var info: DisplayInfo
    public var id: CGDirectDisplayID { info.id }

    var brightness: Double = 1
    var brightnessChannel: BrightnessChannel = .none
    var softwareDim: Double = 1
    var warmth: Double = 0

    var volume: Double = 0
    var volumeChannel: VolumeChannel = .none
    var isMuted = false
    var audioDeviceName: String?
    /// True when this display's own speakers are the system's current output.
    /// When it is false the slider still works, but nothing audible comes out
    /// of this display — the sound is going to `systemOutputName` instead.
    var isActiveOutput = false
    /// What is actually playing right now: "AirPods Pro", "MacBook Pro 扬声器"…
    var systemOutputName: String?
    var systemOutputKind: String?

    var currentMode: DisplayMode?
    var recommendedModes: [DisplayMode] = []
    var allModes: [DisplayMode] = []
    var refreshOptions: [DisplayMode] = []

    var colorProfileName: String?
    var contrast: Double?
    var inputSourceRaw: UInt16?
    var ddcCapabilities: DDCCapabilities?
    var hidpiModes: [DisplayMode] = []
    var rotationSupported = false
    var hasDDC = false
    var followsBuiltIn = false
    var isAsleep = false
    var isProtected = false
    var hasHiDPIOverride = false
    /// The channel in use, and whether the person chose it.
    var ddcChannel: Int?
    var ddcChannelIsManual = false
    var ddcChannelCount = 0
    var isLoaded = false

    var canControlBrightness: Bool { brightnessChannel != .none }
    var canControlVolume: Bool { volumeChannel != .none }
}

@MainActor
public final class DisplayController: ObservableObject {
    @Published public private(set) var cards: [DisplayCard] = []
    /// The update check. Owned here because the settings window and the menu are rebuilt freely
    /// and neither should be the thing that remembers whether an answer arrived.
    @Published var status: String?
    /// Installed ICC profiles are system-wide, so they are enumerated once
    /// rather than per display card.
    @Published private(set) var colorProfiles: [ColorProfile] = []
    @Published private(set) var presets: [Preset] = PresetStore.shared.presets
    @Published private(set) var languageRevision = 0
    @Published private(set) var shortcutsEnabled = HotKeyCenter.isEnabledInDefaults
    @Published private(set) var mediaKeysEnabled = MediaKeyTap.isEnabledInDefaults
    /// Set by the status item. A popover sits at a higher window level than an
    /// ordinary window, so anything PWE Lumen Bar opens has to close it first or it
    /// opens underneath and looks like nothing happened.
    var dismissPopover: (() -> Void)?
    var isPanelOpen: () -> Bool = { false }

    /// Say how something went, where the person is looking: the panel's status line, and on screen
    /// too when the panel is closed. Shortcuts and URLs act without it.
    private func say(_ text: String, worked: Bool = false) {
        status = text
        guard !isPanelOpen() else { return }
        OSDWindow.shared.showMessage(text, symbol: worked ? "checkmark.circle.fill" : "exclamationmark.triangle.fill",
                                     on: cardUnderCursor()?.id ?? CGMainDisplayID())
    }

    /// The same, for a result that belongs on one display's card or row.
    private func say(_ text: String, onCard key: String) {
        notes[key] = text
        guard !isPanelOpen() else { return }
        OSDWindow.shared.showMessage(text, on: cardUnderCursor()?.id ?? CGMainDisplayID())
    }
    @Published private(set) var rememberEnabled = DisplaySettingsStore.shared.isEnabled
    @Published private(set) var autoDisconnectBuiltIn =
        Defaults.shared.bool(forKey: "autoDisconnectBuiltIn")
    /// Routes the keyboard's own brightness and volume keys to the display the
    /// pointer is on. Keys aimed at the built-in panel are declined so macOS
    /// keeps handling them natively.
    private lazy var mediaKeys = MediaKeyTap { [weak self] key, isRepeat in
        guard let self else { return false }
        let step = isRepeat ? HotKeyCenter.step / 2 : HotKeyCenter.step
        switch key {
        // Brightness belongs to the display the eyes are on.
        case .brightnessUp, .brightnessDown:
            guard let card = self.cardUnderCursor(), !card.info.isBuiltin else { return false }
            self.nudgeBrightness(by: key == .brightnessUp ? step : -step)
            return true
        // Volume belongs to whatever is playing, wherever the pointer happens
        // to be. See `takeOverVolumeKey`.
        case .volumeUp, .volumeDown, .mute:
            return self.takeOverVolumeKey(key, step: step)
        }
    }

    /// Route a volume key, or decline it.
    ///
    /// The volume keys are the one place where "the display under the pointer"
    /// is the wrong answer: volume is a property of the *output device*, not of
    /// a panel. If the sound is coming out of AirPods, an AirPlay speaker, a
    /// USB DAC or the Mac's own speakers, moving a monitor's volume would be a
    /// slider the user cannot hear — an OSD that lies. So PWE Lumen Bar takes the key
    /// only when the current system output is an external display's own
    /// speakers, and hands it back to macOS otherwise, which moves the right
    /// device and shows its native HUD.
    ///
    /// The case this wins is real: a DisplayPort audio endpoint often exposes
    /// no volume control at all (the Philips 27B1U3900 here does not), so the
    /// system keys do nothing while DDC works fine.
    private func takeOverVolumeKey(_ key: MediaKeyTap.Key, step: Double) -> Bool {
        guard let owner = AudioEngine.shared.displayOwningOutput(among: cards.map(\.info)),
              let card = cards.first(where: { $0.id == owner.display.id }),
              card.canControlVolume
        else { return false }

        // The HUD goes where the eyes are, but it is captioned with the display
        // whose speakers actually moved, so the two can never be confused.
        let hudDisplay = cardUnderCursor()?.id ?? card.id
        switch key {
        case .mute:
            toggleMute(card, caption: card.info.name, hud: hudDisplay)
        default:
            let value = min(max(card.volume + (key == .volumeUp ? step : -step), 0), 1)
            setVolume(value, for: card)
            OSDWindow.shared.show(value: value, symbol: "speaker.wave.2.fill",
                                  caption: card.info.name, on: hudDisplay)
            playVolumeFeedback()
        }
        return true
    }

    /// macOS clicks on every volume key press when "Play feedback when volume
    /// is changed" is on. Consuming the key silences that click, so PWE Lumen Bar plays
    /// the same system sound itself — it goes to the output device being
    /// changed, which is the one we just established is playing.
    private func playVolumeFeedback() {
        guard Defaults.system.object(forKey: "com.apple.sound.beep.feedback") == nil
                || Defaults.system.bool(forKey: "com.apple.sound.beep.feedback") else { return }
        Self.feedbackSound?.stop()
        Self.feedbackSound?.play()
    }

    private static let feedbackSound: NSSound? = {
        let path = "/System/Library/Components/CoreAudio.component/Contents/SharedSupport/SystemSounds/system/Media Keys.aif"
        return FileManager.default.fileExists(atPath: path) ? NSSound(contentsOfFile: path, byReference: true) : nil
    }()

    private lazy var ambientSync = AmbientSync(onAdjust: { [weak self] display, value in
        guard let self else { return }
        HardwareQueue.shared.coalesce(key: "ambient-\(display.id)", value: value) { latest in
            if BrightnessEngine.shared.setBrightness(latest, for: display) {
                DisplaySettingsStore.shared.update(display.persistentKey) { $0.brightness = latest }
            }
        }
        self.update(display.id) { $0.brightness = value }
    }, onNeedsRatio: { display, builtIn in
        HardwareQueue.shared.run {
            guard let value = BrightnessEngine.shared.brightness(of: display),
                  let ratio = AmbientFollow.ratio(of: value, to: builtIn) else { return }
            DisplaySettingsStore.shared.writeAlways(display.persistentKey) { $0.followRatio = ratio }
        }
    })
    @Published private(set) var isRefreshing = false

    /// Displays PWE Lumen Bar has switched off. A display taken off the desktop
    /// vanishes from the online list, so without these records there would be
    /// nothing left to switch it back on with — and they are persisted, because
    /// the window server keeps the display off even after this process is gone.
    @Published private(set) var offRecords: [OffRecord] = []
    /// Displays with a turn-off in flight: the card says so at once, and a second
    /// press cannot queue a second disconnect behind the first.
    @Published private(set) var turningOff: Set<String> = []
    /// A result that belongs to one display, shown on that display's card or row
    /// rather than in the status line at the foot of the panel.
    @Published private(set) var notes: [String: String] = [:]
    /// Offered once, on the row of a built-in panel someone switched off by hand
    /// while an external display was connected — the moment the automatic rule is
    /// most obviously what they wanted.
    @Published private(set) var offersAutoCollapse = false
    /// After the automatic rule is switched on: it only works while the app runs.
    @Published private(set) var offersLoginItem = false
    /// Changed here and in System Settings, so it is read again whenever the app comes forward.
    @Published private(set) var loginItem = LoginItem.state
    private static let autoCollapseOfferedKey = "autoCollapseOffered"

    private var cancellables = Set<AnyCancellable>()
    /// Identities seen in a previous refresh — anything else just arrived.
    /// Nil until the first look, which is how starting up differs from plugging something in.
    private var seenKeys: Set<String>?
    /// Guards against a restore triggering a reconfiguration that restores again.
    private var restoringKeys: Set<String> = []
    /// Displays with a PWE Lumen Bar-initiated change waiting on its confirmation.
    /// Protection must not fight a change the user just asked for: the
    /// reconfiguration notification arrives long before they answer the dialog.
    private var awaitingConfirmation: Set<String> = []

    /// Renders a fixed set of cards and talks to no hardware — used by the
    /// screenshot renderer to show layouts the attached hardware cannot produce.
    public init(previewCards: [DisplayCard], off: [OffRecord] = [], status: String? = nil,
                notes: [String: String] = [:]) {
        self.cards = previewCards
        self.offRecords = off
        self.status = status
        self.notes = notes
        // A picture of the app, not of the settings of whoever draws it.
        brightnessLinked = false
        rememberEnabled = true
        autoDisconnectBuiltIn = false
        mediaKeysEnabled = false
        shortcutsEnabled = true
        loginItem = .off
        presets = []
    }

    /// Wire the global shortcuts to act on whichever display the pointer is on.
    func applyShortcutSetting(_ enabled: Bool) {
        shortcutsEnabled = enabled
        HotKeyCenter.shared.setEnabled(enabled) { [weak self] action in
            guard let self else { return }
            switch action {
            case .brightnessUp: self.nudgeBrightness(by: HotKeyCenter.step)
            case .brightnessDown: self.nudgeBrightness(by: -HotKeyCenter.step)
            case .volumeUp: self.nudgeVolume(by: HotKeyCenter.step)
            case .volumeDown: self.nudgeVolume(by: -HotKeyCenter.step)
            case .muteToggle: self.toggleMuteUnderCursor()
            case .capture: self.captureUnderCursor()
            case .sleepDisplay: self.sleepUnderCursor()
            }
        }
    }

    public init() {
        DisplayRegistry.shared.startWatching()
        NotificationCenter.default.publisher(for: DisplayRegistry.didChange)
            .debounce(for: .milliseconds(400), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.handleReconfiguration() }
            .store(in: &cancellables)
        // Opening the lid with the monitor unplugged is the moment there may be nothing to look at.
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            NSWorkspace.shared.notificationCenter.publisher(for: name)
                .receive(on: RunLoop.main)
                .sink { [weak self] _ in self?.displaysWoke() }
                .store(in: &cancellables)
        }
        NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.appBecameActive() }
            .store(in: &cancellables)
        // Switching to AirPods mid-session must not leave the menu claiming a
        // monitor's slider is what you are hearing.
        AudioEngine.shared.startWatchingDefaultOutput()
        NotificationCenter.default.publisher(for: AudioEngine.defaultOutputDidChange)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refreshAudioRouting() }
            .store(in: &cancellables)
        refresh()
        keepAPicture()
        colorProfiles = ColorEngine.installedDisplayProfiles()
        if HotKeyCenter.isEnabledInDefaults { applyShortcutSetting(true) }
        // Without this the Settings toggle reads ON after a relaunch while no
        // tap is installed, so the keys quietly do nothing until it is
        // switched off and on again.
        if MediaKeyTap.isEnabledInDefaults { applyMediaKeySetting(true) }
    }

    // MARK: - Loading

    /// The refresh button: ask every display again what it can do, then read it.
    ///
    /// Switching DDC/CI on in a monitor's own menu causes no reconfiguration, so what was learned
    /// before has to be dropped by hand. Opening the panel does not do this: probing takes a
    /// second or more per monitor.
    func redetect() {
        DDCRegistry.shared.invalidate()
        BrightnessEngine.shared.invalidate()
        RotationEngine.invalidateSupportCache()
        refresh()
    }

    public func refresh() {
        let displays = DisplayRegistry.shared.onlineDisplays()
        let backAfterCut = PowerEngine.noteOnline(Set(displays.map(\.persistentKey)))
        offRecords = OffDisplayStore.shared.reconcile(active: displays)
        // Show the skeleton at once — DDC reads can take a moment and the menu
        // should never feel like it is hanging.
        let known = Dictionary(uniqueKeysWithValues: cards.map { ($0.id, $0) })
        cards = displays.map { info in
            guard var existing = known[info.id] else { return DisplayCard(info: info) }
            existing.info = info
            return existing
        }

        // One reading at a time. Two side by side could finish in the wrong order, and they would
        // queue for the same I2C bus anyway. Whoever asked meanwhile gets one more at the end.
        guard !isRefreshing else {
            refreshAgain = true
            return
        }
        isRefreshing = true
        let start = Date()
        Task.detached(priority: .userInitiated) {
            // Before the cards and the auto-collapse rule, which both go by the answer.
            for display in displays where backAfterCut.contains(display.persistentKey) {
                PowerEngine.askWhetherDark(display)
            }
            let loaded = displays.map { Self.load($0) }
            await MainActor.run {
                self.isRefreshing = false
                self.show(loaded, readFrom: start)
                if let waiting = self.waitingForReading {
                    self.waitingForReading = nil
                    waiting.forEach { $0() }
                }
                if self.refreshAgain {
                    // The displays may have changed since this one began. What follows belongs
                    // to the newest list, so it is left to that reading.
                    self.refreshAgain = false
                    self.refresh()
                    return
                }
                self.restoreNewArrivals(among: displays)
                self.applyAutoDisconnect(among: displays)
                self.refreshAmbientSync()
            }
        }
    }

    private var refreshAgain = false

    /// Work waiting for the first reading of the displays. Nil once that has happened.
    private var waitingForReading: [() -> Void]? = []

    func afterFirstReading(_ work: @escaping () -> Void) {
        if waitingForReading == nil { work() } else { waitingForReading?.append(work) }
    }

    /// The controls a person moves, which a reading must not move back.
    private enum Control: Hashable { case brightness, contrast, warmth, softwareDim, volume, mute }
    private struct Touch: Hashable { let key: String; let control: Control }
    private var touches = TouchLog<Touch>()

    private func touch(_ control: Control, on card: DisplayCard) {
        touches.touch(Touch(key: card.info.persistentKey, control: control))
    }

    /// Put a finished reading on screen, except for what was moved since it began and for displays
    /// that have come or gone meanwhile; the reading after this one covers those.
    private func show(_ loaded: [DisplayCard], readFrom start: Date) {
        let byID = Dictionary(uniqueKeysWithValues: loaded.map { ($0.id, $0) })
        cards = cards.map { shown in
            guard var card = byID[shown.id], card.info.persistentKey == shown.info.persistentKey else { return shown }
            let log = touches, key = card.info.persistentKey
            func moved(_ control: Control) -> Bool {
                log.isNewer(Touch(key: key, control: control), thanReadingFrom: start)
            }
            if moved(.brightness) { card.brightness = shown.brightness }
            if moved(.contrast) { card.contrast = shown.contrast }
            if moved(.warmth) { card.warmth = shown.warmth }
            if moved(.softwareDim) { card.softwareDim = shown.softwareDim }
            if moved(.volume) { card.volume = shown.volume }
            if moved(.volume) || moved(.mute) { card.isMuted = shown.isMuted }
            return card
        }
    }

    private nonisolated static func load(_ info: DisplayInfo) -> DisplayCard {
        var card = DisplayCard(info: info)
        let brightness = BrightnessEngine.shared
        card.brightnessChannel = brightness.channel(for: info)
        card.brightness = brightness.brightness(of: info) ?? 1
        card.softwareDim = brightness.softwareDim(of: info)
        card.warmth = brightness.warmth(of: info)

        let audio = AudioEngine.shared
        card.volumeChannel = audio.channel(for: info)
        card.volume = audio.volume(of: info) ?? 0
        card.isMuted = audio.isMuted(info) ?? false
        // Muted by turning the volume down: show where it will come back to.
        if card.isMuted, let remembered = audio.rememberedVolume(of: info) { card.volume = remembered }
        let audioDevices = audio.outputDevices()
        card.audioDeviceName = audio.device(for: info, in: audioDevices)?.name
        switch audio.routing(for: info, in: audioDevices) {
        case .thisDisplay:
            card.isActiveOutput = true
            card.systemOutputName = card.audioDeviceName
            card.systemOutputKind = nil
        case .elsewhere(let device):
            card.isActiveOutput = false
            card.systemOutputName = device.name
            card.systemOutputKind = device.kindLabel
        case .unknown:
            card.isActiveOutput = false
            card.systemOutputName = nil
            card.systemOutputKind = nil
        }

        card.colorProfileName = ColorEngine.currentProfileName(for: info.id)
        card.currentMode = ModeEngine.currentMode(for: info.id)
        card.allModes = ModeEngine.allModes(for: info.id)
        card.recommendedModes = ModeEngine.recommendedModes(for: info.id, includeLowRes: true)
        // The short list is HiDPI only — everything else lives under "all modes",
        // because a 1x mode on a Retina panel is almost never what someone wants.
        card.hidpiModes = ModeEngine.curatedModes(for: info.id)
        if let current = card.currentMode {
            let rates = ModeEngine.refreshRates(for: info.id, matching: current)
            card.refreshOptions = rates.count > 1 ? rates : []
        }
        card.rotationSupported = RotationEngine.isSupported(for: info)
        card.isAsleep = PowerEngine.isDarkenedByDDC(info.persistentKey)
        card.isProtected = DisplaySettingsStore.shared.isProtected(info.persistentKey)
        card.hasHiDPIOverride = !info.isBuiltin && HiDPIOverride.isInstalled(for: info)
        // "Has DDC" must mean the display answers, not that a service exists.
        card.hasDDC = DDCRegistry.shared.isResponsive(info)
        if card.hasDDC {
            // All DDC round trips, so only ask displays that answered.
            card.ddcCapabilities = DDCRegistry.shared.capabilities(for: info)
            let capabilities = card.ddcCapabilities
            if capabilities?.supports(.contrast) ?? true {
                card.contrast = BrightnessEngine.shared.contrast(of: info)
            }
            if capabilities?.supports(.inputSource) ?? true {
                card.inputSourceRaw = InputEngine.currentRawValue(for: info)
            }
        }
        if !info.isBuiltin {
            card.followsBuiltIn =
                DisplaySettingsStore.shared.preferences(for: info.persistentKey)?.followsBuiltIn == true
            card.ddcChannelCount = DDCRegistry.shared.availableChannelCount()
            card.ddcChannelIsManual = DDCRegistry.shared.channel(forKey: info.persistentKey) != nil
            card.ddcChannel = DDCRegistry.shared.pair(for: info)?.channel
        }
        card.isLoaded = true
        return card
    }

    /// Put remembered settings back on displays that were not here a moment ago.
    ///
    /// Undocking and redocking a laptop reassigns display IDs and often resets
    /// an external monitor to its default mode; this is what makes the desk
    /// look the same afterwards.
    private func restoreNewArrivals(among displays: [DisplayInfo]) {
        guard DisplaySettingsStore.shared.isEnabled else {
            seenKeys = Set(displays.map(\.persistentKey))
            return
        }
        // Two identical monitors that report no serial share an identity. Settings
        // restored by identity could land on the wrong one, so neither gets any.
        let counts = Dictionary(displays.map { ($0.persistentKey, 1) }, uniquingKeysWith: +)
        let isLaunch = seenKeys == nil
        let seen = seenKeys ?? []
        let arrivals = displays.filter {
            !seen.contains($0.persistentKey) && !restoringKeys.contains($0.persistentKey)
                && counts[$0.persistentKey] == 1
        }
        seenKeys = Set(displays.map(\.persistentKey))
        guard !arrivals.isEmpty else { return }

        for display in arrivals { restoringKeys.insert(display.persistentKey) }
        HardwareQueue.shared.run {
            var summary: [String: [String]] = [:]
            for display in arrivals {
                let restored = DisplaySettingsStore.shared.restore(to: display, withVolume: !isLaunch)
                if !restored.isEmpty { summary[display.name] = restored }
            }
            DispatchQueue.main.async {
                for display in arrivals { self.restoringKeys.remove(display.persistentKey) }
                guard !summary.isEmpty else { return }
                let parts = summary.map { "\($0.key): \($0.value.joined(separator: L10n.t("、", ", ")))" }
                self.status = L10n.t("已恢复 \(parts.joined(separator: "；"))",
                                     "Restored \(parts.joined(separator: "; "))")
                self.refresh()
            }
        }
    }

    /// Undo outside changes to any display the user has locked.
    private func enforceProtection() {
        let displays = DisplayRegistry.shared.onlineDisplays()
            .filter { !awaitingConfirmation.contains($0.persistentKey) }
        guard displays.contains(where: { DisplaySettingsStore.shared.isProtected($0.persistentKey) })
        else { return }
        HardwareQueue.shared.run {
            var corrected: [String] = []
            for display in displays {
                let items = DisplaySettingsStore.shared.enforceProtection(on: display)
                if !items.isEmpty { corrected.append(display.name) }
            }
            guard !corrected.isEmpty else { return }
            DispatchQueue.main.async {
                self.status = L10n.t("已还原被改动的配置：\(corrected.joined(separator: "、"))",
                                     "Reverted an outside change on \(corrected.joined(separator: ", "))")
            }
        }
    }

    func setRememberEnabled(_ enabled: Bool) {
        DisplaySettingsStore.shared.isEnabled = enabled
        rememberEnabled = enabled
        guard enabled else { return }
        // Capture what is on screen right now as the baseline to restore to.
        for card in cards { recordAll(card) }
    }

    private func recordAll(_ card: DisplayCard) {
        DisplaySettingsStore.shared.update(card.info.persistentKey) { preferences in
            if card.canControlBrightness { preferences.brightness = card.brightness }
            if let contrast = card.contrast { preferences.contrast = contrast }
            if card.canControlVolume { preferences.volume = card.volume }
            preferences.setMode(card.currentMode)
            preferences.rotation = card.info.rotation.rawValue
        }
    }

    // MARK: - Never leave the Mac without a picture

    private var backoff = RestoreBackoff()
    private var nextRestore: DispatchWorkItem?
    private var isRestoring = false
    /// Right after waking, a monitor can take a moment to come back online. Acting inside that
    /// moment would light a panel its owner had switched off for good reason.
    private var settlingUntil = Date.distantPast
    private static let settleAfterWake: TimeInterval = 2

    private var screensWereAsleep = false

    private func displaysWoke() {
        screensWereAsleep = false
        settlingUntil = Date().addingTimeInterval(Self.settleAfterWake)
        backoff.reset()
        keepAPicture()
    }

    /// If no lit, physical screen is left, bring back the ones this app switched off — whoever
    /// switched them off. Cheap when there is nothing to do, so it is called on every
    /// reconfiguration, on wake and at launch.
    private func keepAPicture() {
        guard !isRestoring else { return }
        let displays = DisplayRegistry.shared.onlineDisplays()
        guard !displaysToRestore(among: displays).isEmpty else {
            nextRestore?.cancel()
            nextRestore = nil
            backoff.reset()
            return
        }
        let online = Set(displays.map(\.id))
        // A try is already waiting and nothing has changed: let it come round.
        if nextRestore != nil, backoff.isWaiting(online: online) { return }
        nextRestore?.cancel()
        let delay = max(backoff.nextDelay(online: online), settlingUntil.timeIntervalSinceNow, 0.01)
        let work = DispatchWorkItem { [weak self] in self?.restoreNow() }
        nextRestore = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func displaysToRestore(among displays: [DisplayInfo]) -> [OffRecord] {
        LastScreenGuard.recordsToRestore(online: displays.map { PowerEngine.remaining($0) },
                                         off: OffDisplayStore.shared.reconcile(active: displays))
    }

    private func restoreNow() {
        nextRestore = nil
        // Asked again: the monitor may have come back while this was waiting.
        let records = displaysToRestore(among: DisplayRegistry.shared.onlineDisplays())
        guard !records.isEmpty else { return keepAPicture() }
        // A display cannot come back while the screens are asleep. The first try after that waits
        // like one asked for by the wake notification, in case this timer beat it. What the check
        // saw goes in the log: on a real Mac the system may keep a placeholder display listed at
        // that moment, and then this rule would need changing.
        let sleep = PowerEngine.sleepCheck()
        Log.info("restore check: asleep=\(sleep.isAsleep) raw=\(sleep.raw) main=\(sleep.mainID) "
                 + "online=\(sleep.online) records=\(records.map(\.name))")
        guard !sleep.isAsleep else {
            screensWereAsleep = true
            return keepAPicture()
        }
        guard !screensWereAsleep else { return displaysWoke() }
        isRestoring = true
        Log.info("no lit display left, bringing back \(records.map(\.name).joined(separator: ", "))")
        HardwareQueue.shared.run {
            let back = records.filter { PowerEngine.turnBackOn($0) }
            DispatchQueue.main.async {
                self.isRestoring = false
                for record in back {
                    OffDisplayStore.shared.remove(record)
                    self.offRecords.removeAll { $0.id == record.id }
                    self.notes[record.key] = nil
                }
                if !back.isEmpty {
                    let names = back.map(\.name).joined(separator: L10n.t("、", ", "))
                    self.status = L10n.t("没有别的屏亮着了，已点亮 \(names)",
                                         "No other display was lit, so \(names) was turned back on")
                    if back.contains(where: { $0.key == "builtin" }) { self.offersAutoCollapse = false }
                    self.refresh()
                }
                self.keepAPicture()
            }
        }
    }

    private var autoCollapse = AutoCollapseRule()
    /// The line saying the rule is paused, kept so that only that line is cleared when it ends.
    private var pausedNote: String?

    /// Clamshell-style behaviour without the clamshell: when an external display shows up, take
    /// the built-in panel off the desktop. Opt-in. Bringing it back when the last external one
    /// leaves is `keepAPicture`'s job, for this rule and for everything else.
    private func applyAutoDisconnect(among displays: [DisplayInfo]) {
        // "An external display" here means one that gives a picture. This rule has no 15-second
        // confirmation behind it, so a virtual or AirPlay display must not set it off.
        let builtIn = displays.first(where: \.isBuiltin)
        // A monitor mirroring the built-in panel does not count: the panel is what it shows.
        let hasExternalPicture = displays.contains {
            !$0.isBuiltin && PowerEngine.remaining($0).givesPicture(without: builtIn?.id)
        }
        let collapse = autoCollapse.shouldCollapse(isOn: autoDisconnectBuiltIn,
                                                   builtInIsOnline: builtIn != nil,
                                                   hasExternalPicture: hasExternalPicture)
        if !autoCollapse.isPaused, let pausedNote, notes["builtin"] == pausedNote {
            notes["builtin"] = nil
            self.pausedNote = nil
        }
        let autoRecord = offRecords.first { $0.reason == .automatic }

        if collapse, let builtIn, autoRecord == nil {
            let slot = cards.firstIndex { $0.id == builtIn.id } ?? 0
            if case .ok = PowerEngine.setEnabled(false, display: builtIn) {
                record(builtIn, reason: .automatic, slot: slot, among: displays)
                status = L10n.t("检测到外接屏，已收起内建屏",
                                "External display detected — the built-in panel was put away")
            }
        }
    }

    func setAutoDisconnectBuiltIn(_ enabled: Bool) {
        Defaults.shared.set(enabled, forKey: "autoDisconnectBuiltIn")
        autoDisconnectBuiltIn = enabled
        offersAutoCollapse = false
        if enabled {
            // A built-in panel already switched off by hand is exactly what the
            // rule would have done; from now on the rule owns it, so unplugging
            // the external display brings it back.
            for var record in offRecords where record.key == "builtin" && record.reason == .manual {
                record.reason = .automatic
                OffDisplayStore.shared.add(record)
            }
            // The rule acts only while the app runs, so it is only as good as
            // the app being there after a restart.
            offersLoginItem = !LoginItem.isEnabled
        } else {
            offersLoginItem = false
            for record in offRecords where record.reason == .automatic { turnOn(record) }
        }
        refresh()
    }

    private var lastOnline: Set<CGDirectDisplayID> = []

    private func handleReconfiguration() {
        payOwedReverts()
        enforceProtection()
        DDCRegistry.shared.invalidate()
        BrightnessEngine.shared.invalidate()
        let online = Set(DisplayRegistry.shared.onlineDisplays().map(\.id))
        if online != lastOnline { didNotComeBack = [] }
        lastOnline = online
        // Gamma tables are wiped by any mode change; put software dimming back.
        HardwareQueue.shared.run { BrightnessEngine.shared.reapplySoftwareDimming() }
        keepAPicture()
        refresh()
    }

    /// `live`, with the reason said on the status line when there is no display to act on.
    private func liveOrExplain(_ card: DisplayCard) -> DisplayInfo? {
        switch live(card) {
        case .found(let info): return info
        case .gone: say(Self.goneMessage)
        case .ambiguous: say(Self.ambiguousMessage)
        }
        return nil
    }

    private static var goneMessage: String {
        L10n.t("这块屏已经不在线了", "That display is no longer attached")
    }

    private static var ambiguousMessage: String {
        L10n.t("有两块一样的屏，分不清是哪一块。点「重新检测」再试一次。",
               "Two identical displays are connected and this one cannot be told apart. Re-detect displays, then try again.")
    }

    /// Re-resolve a card against the live registry before acting on it.
    ///
    /// A card holds the `DisplayInfo` captured when the menu was drawn, and
    /// CoreGraphics reassigns display IDs on any reconfiguration — mirroring,
    /// a mode change, a reconnect. Acting on the stale ID quietly does nothing,
    /// which is exactly how a rotation issued moments after un-mirroring
    /// vanished without an error. Identity survives; the ID does not.
    ///
    /// Two identical monitors that report no serial share an identity. Then only the ID can tell
    /// them apart, and when that has changed too the answer is "cannot tell", not the first one.
    private func live(_ card: DisplayCard) -> DisplayMatch<DisplayInfo> {
        DisplayRegistry.shared.match(card.info)
    }

    private func update(_ id: CGDirectDisplayID, _ mutate: (inout DisplayCard) -> Void) {
        guard let index = cards.firstIndex(where: { $0.id == id }) else { return }
        mutate(&cards[index])
    }

    // MARK: - Brightness

    func setBrightness(_ value: Double, for card: DisplayCard) {
        touch(.brightness, on: card)
        update(card.id) { $0.brightness = value }
        propagateLinkedBrightness(from: card, movedTo: value)
        let info = card.info
        HardwareQueue.shared.coalesce(key: "brightness-\(card.id)", value: value) { latest in
            let ok = BrightnessEngine.shared.setBrightness(latest, for: info)
            if ok { Self.remember(latest, for: [info]) }
            self.reportIfFailed(ok, info, L10n.t("亮度", "Brightness"))
        }
    }

    /// A brightness somebody chose, already on the hardware. A display that follows the built-in
    /// panel goes on following from there; keeping the old ratio put it back at the next change of
    /// light. Off the main thread.
    private nonisolated static func remember(_ value: Double, for displays: [DisplayInfo]) {
        let settings = DisplaySettingsStore.shared
        let builtIn = BrightnessEngine.shared.builtInBrightness()
        for info in displays {
            settings.update(info.persistentKey) { $0.brightness = value }
            if settings.preferences(for: info.persistentKey)?.followsBuiltIn == true,
               let ratio = AmbientFollow.ratio(of: value, to: builtIn) {
                settings.writeAlways(info.persistentKey) { $0.followRatio = ratio }
            }
        }
    }

    /// A control that moves in the UI and not on the hardware is worse than one
    /// that refuses: the user blames the display. Failures come back with the
    /// slider restored to what the hardware actually reports.
    private nonisolated func reportIfFailed(_ ok: Bool, _ info: DisplayInfo, _ what: String) {
        guard !ok else { return }
        DispatchQueue.main.async {
            self.say(L10n.t("\(info.name) 不接受\(what)调节",
                            "\(info.name) did not accept the \(what.lowercased()) change"))
            // What was asked for did not happen, so the reading wins from here.
            self.touches = TouchLog()
            self.refresh()
        }
    }

    func setSoftwareDim(_ value: Double, for card: DisplayCard) {
        touch(.softwareDim, on: card)
        update(card.id) { $0.softwareDim = value }
        let info = card.info
        HardwareQueue.shared.coalesce(key: "dim-\(card.id)", value: value) { latest in
            BrightnessEngine.shared.setSoftwareDim(latest, for: info)
        }
    }

    func setContrast(_ value: Double, for card: DisplayCard) {
        touch(.contrast, on: card)
        update(card.id) { $0.contrast = value }
        let info = card.info
        HardwareQueue.shared.coalesce(key: "contrast-\(card.id)", value: value) { latest in
            let ok = BrightnessEngine.shared.setContrast(latest, for: info)
            if ok { DisplaySettingsStore.shared.update(info.persistentKey) { $0.contrast = latest } }
            self.reportIfFailed(ok, info, L10n.t("对比度", "Contrast"))
        }
    }

    /// Move every display that has a working brightness channel at once.
    func setBrightnessForAll(_ value: Double) {
        let targets = cards.filter(\.canControlBrightness)
        for card in targets {
            touch(.brightness, on: card)
            update(card.id) { $0.brightness = value }
        }
        let infos = targets.map(\.info)
        HardwareQueue.shared.coalesce(key: "brightness-all", value: value) { latest in
            Self.remember(latest, for: infos.filter { BrightnessEngine.shared.setBrightness(latest, for: $0) })
        }
    }

    // MARK: - Linked brightness

    /// Move every display together, keeping the differences between them.
    ///
    /// Two panels at the same percentage rarely match by eye, so people settle
    /// on a set of values that look right together and then want the *whole
    /// set* to go up or down. Linking captures the ratios at the moment it is
    /// switched on and preserves them from then on — unlike "match all", which
    /// flattens every display to one number.
    @Published private(set) var brightnessLinked = Defaults.shared.bool(forKey: "brightnessLinked")

    /// Each display's brightness as a multiple of the reference display's.
    private var linkRatios: [String: Double] = [:]

    func setBrightnessLinked(_ linked: Bool) {
        brightnessLinked = linked
        Defaults.shared.set(linked, forKey: "brightnessLinked")
        guard linked else { linkRatios.removeAll(); return }
        captureLinkRatios()
        status = linkRatios.count > 1
            ? L10n.t("已按当前比例联动 \(linkRatios.count) 块屏",
                     "\(linkRatios.count) displays linked at their current ratios")
            : nil
    }

    private func captureLinkRatios() {
        linkRatios.removeAll()
        let controllable = cards.filter(\.canControlBrightness)
        guard let reference = controllable.first(where: { $0.info.isMain }) ?? controllable.first,
              reference.brightness > 0.01 else { return }
        for card in controllable {
            linkRatios[card.info.persistentKey] = card.brightness / reference.brightness
        }
    }

    /// Apply a change made on one display to the rest of the linked set.
    private func propagateLinkedBrightness(from card: DisplayCard, movedTo value: Double) {
        guard brightnessLinked else { return }
        if linkRatios.isEmpty { captureLinkRatios() }
        guard let ownRatio = linkRatios[card.info.persistentKey], ownRatio > 0.01 else { return }

        // What the reference display would have to be for this one to sit here.
        let referenceValue = value / ownRatio
        for other in cards where other.id != card.id && other.canControlBrightness {
            guard let ratio = linkRatios[other.info.persistentKey] else { continue }
            let target = min(max(referenceValue * ratio, 0), 1)
            touch(.brightness, on: other)
            update(other.id) { $0.brightness = target }
            let info = other.info
            HardwareQueue.shared.coalesce(key: "brightness-\(other.id)", value: target) { latest in
                // Not `remember`: linking keeps every ratio as it is, and this runs before the
                // built-in panel itself has moved. A ratio taken now came out too small, and a
                // display that also follows the panel was then dimmed a second time.
                if BrightnessEngine.shared.setBrightness(latest, for: info) {
                    DisplaySettingsStore.shared.update(info.persistentKey) { $0.brightness = latest }
                }
            }
        }
    }

    /// Bring every other display to this one's brightness.
    ///
    /// Two panels at "the same" percentage rarely look the same, so people pick
    /// a reference screen by eye and match the rest to it. That is the gesture
    /// this button is: not an average, but "make them all look like this one".
    func matchBrightnessToAll(from card: DisplayCard) {
        guard let reference = liveOrExplain(card) else { return }
        // Ask the hardware for the reference value rather than trusting the
        // card: an action fired from a URL can arrive before the first refresh
        // has finished reading the displays, and a stale 100% would drag every
        // screen to full brightness.
        HardwareQueue.shared.run {
            let brightness = BrightnessEngine.shared
            let value = brightness.brightness(of: reference)
            let targets = DisplayRegistry.shared.onlineDisplays()
                .filter { $0.id != reference.id && brightness.channel(for: $0) != .none }
            var failed: [DisplayInfo] = []
            if let value {
                for info in targets {
                    if !brightness.setBrightness(value, for: info) { failed.append(info) }
                }
                Self.remember(value, for: targets.filter { info in !failed.contains { $0.id == info.id } })
            }
            DispatchQueue.main.async {
                guard let value else {
                    return self.say(L10n.t("读不到这块屏的亮度", "Cannot read that display's brightness"))
                }
                guard !targets.isEmpty else {
                    return self.say(L10n.t("没有其他可调节亮度的屏幕", "No other display has a brightness control"))
                }
                for info in targets { self.update(info.id) { $0.brightness = value } }
                self.status = L10n.t("已把 \(targets.count - failed.count) 块屏对齐到 \(reference.name) 的 \(Int(value * 100))%",
                                     "Matched \(targets.count - failed.count) display(s) to \(reference.name) at \(Int(value * 100))%")
                for info in failed { self.reportIfFailed(false, info, L10n.t("亮度", "Brightness")) }
                self.refresh()
            }
        }
    }

    /// The average of what the sliders currently show — the master slider's
    /// resting position when displays disagree.
    var averageBrightness: Double {
        let values = cards.filter(\.canControlBrightness).map(\.brightness)
        guard !values.isEmpty else { return 0 }
        return values.reduce(0, +) / Double(values.count)
    }

    /// Switching a monitor to another input takes it away from this Mac, and
    /// the only way back is the monitor's own buttons — the same trap as
    /// cutting its power. Worth one confirmation.
    func selectInput(rawValue: UInt16, for card: DisplayCard) {
        let info = card.info
        guard Prompt.confirm(
            title: L10n.t("把 \(info.name) 切到 \(InputEngine.label(forRawValue: rawValue))？",
                          "Switch \(info.name) to \(InputEngine.label(forRawValue: rawValue))?"),
            message: L10n.t("这块屏会离开这台 Mac，显示另一路输入。切回来只能用显示器自己的按键。",
                            "The display will leave this Mac and show the other input. Only the monitor's own buttons can bring it back."))
        else { return }
        HardwareQueue.shared.run {
            let ok = InputEngine.select(rawValue: rawValue, for: info)
            DispatchQueue.main.async {
                if ok {
                    self.update(info.id) { $0.inputSourceRaw = rawValue }
                } else {
                    self.say(L10n.t("切换输入源失败", "Could not switch input source"))
                }
            }
        }
    }

    /// The display the pointer is on — how one global shortcut serves every
    /// screen without asking which one it meant.
    func cardUnderCursor() -> DisplayCard? {
        let point = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(point) })
                ?? NSScreen.main,
              let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
        else { return cards.first }
        let id = CGDirectDisplayID(number.uint32Value)
        return cards.first { $0.id == id } ?? cards.first
    }

    func nudgeBrightness(by delta: Double) {
        guard let card = cardUnderCursor(), card.canControlBrightness else { return }
        let value = min(max(card.brightness + delta, 0), 1)
        setBrightness(value, for: card)
        OSDWindow.shared.show(value: value, symbol: "sun.max.fill",
                              caption: card.info.name, on: card.id)
    }

    func nudgeVolume(by delta: Double) {
        guard let card = cardUnderCursor(), card.canControlVolume else { return }
        let value = min(max(card.volume + delta, 0), 1)
        setVolume(value, for: card)
        OSDWindow.shared.show(value: value, symbol: "speaker.wave.2.fill",
                              caption: volumeCaption(for: card), on: card.id)
    }

    func toggleMuteUnderCursor() {
        guard let card = cardUnderCursor(), card.canControlVolume else { return }
        toggleMute(card, caption: volumeCaption(for: card), hud: card.id)
    }

    /// PWE Lumen Bar's own shortcuts stay per-display on purpose — that is what a
    /// binding called "volume up on the display under the pointer" means, and
    /// pre-setting a monitor's speakers before switching to them is a real
    /// thing to want. But the HUD must not imply you will hear it: when the
    /// sound is going somewhere else, the caption says so.
    private func volumeCaption(for card: DisplayCard) -> String {
        guard !card.isActiveOutput, let output = card.systemOutputName else { return card.info.name }
        return card.info.name + "\n" + L10n.t("↳ 声音在 \(output)", "↳ sound is on \(output)")
    }

    /// Per-display colour temperature. macOS's own Night Shift is global; an
    /// external panel is usually colder than the built-in one and wants its own
    /// correction.
    func setWarmth(_ value: Double, for card: DisplayCard) {
        touch(.warmth, on: card)
        update(card.id) { $0.warmth = value }
        let info = card.info
        HardwareQueue.shared.coalesce(key: "warmth-\(card.id)", value: value) { latest in
            let ok = BrightnessEngine.shared.setWarmth(latest, for: info)
            if ok { DisplaySettingsStore.shared.update(info.persistentKey) { $0.warmth = latest } }
            self.reportIfFailed(ok, info, L10n.t("色温", "Warmth"))
        }
    }

    // MARK: - Volume

    /// Re-read which device is playing, without touching the hardware.
    ///
    /// A full `refresh()` would re-run every DDC probe; the output device
    /// changing says nothing about the displays themselves.
    private func refreshAudioRouting() {
        let audio = AudioEngine.shared
        let devices = audio.outputDevices()
        for index in cards.indices {
            let info = cards[index].info
            switch audio.routing(for: info, in: devices) {
            case .thisDisplay:
                cards[index].isActiveOutput = true
                cards[index].systemOutputName = cards[index].audioDeviceName
                cards[index].systemOutputKind = nil
            case .elsewhere(let device):
                cards[index].isActiveOutput = false
                cards[index].systemOutputName = device.name
                cards[index].systemOutputKind = device.kindLabel
            case .unknown:
                cards[index].isActiveOutput = false
                cards[index].systemOutputName = nil
                cards[index].systemOutputKind = nil
            }
        }
    }

    func setVolume(_ value: Double, for card: DisplayCard) {
        touch(.volume, on: card)
        update(card.id) { $0.volume = value; $0.isMuted = false }
        let info = card.info
        if card.isMuted {
            HardwareQueue.shared.run { AudioEngine.shared.endMuteForNewVolume(on: info) }
        }
        HardwareQueue.shared.coalesce(key: "volume-\(card.id)", value: value) { latest in
            let ok = AudioEngine.shared.setVolume(latest, for: info)
            if ok { DisplaySettingsStore.shared.update(info.persistentKey) { $0.volume = latest } }
            self.reportIfFailed(ok, info, L10n.t("音量", "Volume"))
        }
    }

    /// Mute or unmute. With `hud`, the result is drawn there once it has happened: a HUD that
    /// says "muted" over sound that carries on is worse than none.
    func toggleMute(_ card: DisplayCard, caption: String? = nil, hud: CGDirectDisplayID? = nil) {
        let muted = !card.isMuted
        touch(.mute, on: card)
        update(card.id) { $0.isMuted = muted }
        let info = card.info
        HardwareQueue.shared.run {
            let ok = AudioEngine.shared.setMuted(muted, for: info)
            self.reportIfFailed(ok, info, L10n.t("静音", "Mute"))
            guard let hud else { return }
            DispatchQueue.main.async {
                if ok {
                    OSDWindow.shared.show(value: muted ? 0 : card.volume, symbol: "speaker.wave.2.fill",
                                          caption: caption ?? info.name, muted: muted, on: hud)
                } else {
                    OSDWindow.shared.showMessage(L10n.t("\(info.name) 不能静音", "\(info.name) cannot be muted"),
                                                 on: hud)
                }
            }
        }
    }

    // MARK: - Resolution and orientation

    /// The change nobody has confirmed yet, and what to go back to.
    private var unconfirmed = UnconfirmedChange<ScreenLook>()
    /// Reverts that could not run because the display was gone. A monitor showing nothing is a
    /// monitor somebody unplugs, and it comes back in the same unreadable mode.
    private var owedReverts: [String: (display: DisplayInfo, look: ScreenLook)] = [:]
    /// The display the open question is about.
    private var unconfirmedDisplay: DisplayInfo?

    /// Identity, plus the ID when a twin is online, so one twin's change is not taken for the other's.
    private func changeKey(_ info: DisplayInfo) -> String {
        let twins = DisplayRegistry.shared.onlineDisplays().filter { $0.persistentKey == info.persistentKey }
        return twins.count > 1 ? "\(info.persistentKey)#\(info.id)" : info.persistentKey
    }

    func applyMode(_ mode: DisplayMode, for card: DisplayCard) {
        change(card, failure: L10n.t("切换失败：\(mode.pointsLabel)", "Could not switch to \(mode.pointsLabel)")) {
            $0.mode = mode
        }
    }

    func rotate(_ card: DisplayCard, to rotation: Rotation) {
        change(card, failure: L10n.t("\(card.info.name) 不接受旋转请求",
                                     "\(card.info.name) refuses rotation requests")) {
            $0.rotation = rotation
        }
    }

    /// Change how a display looks, behind a confirmation that reverts itself.
    ///
    /// A mode that produces no picture would otherwise be unrecoverable from a
    /// menu bar app — the menu lives on the screen that just went dark.
    private func change(_ card: DisplayCard, failure: String, _ mutate: (inout ScreenLook) -> Void) {
        guard let info = liveOrExplain(card) else { return }
        let key = changeKey(info)
        if unconfirmed.entry?.key == key {
            // Asked about again below, with the newer pick. The look to go back to stays.
            ConfirmRevertPanel.withdraw()
        } else {
            settleUnanswered()
        }

        let current = ScreenLook(info)
        var target = unconfirmed.entry?.latest ?? current
        mutate(&target)
        guard target != current || unconfirmed.entry != nil else { return }
        let entry = unconfirmed.begin(key: key, current: current, target: target)
        unconfirmedDisplay = info
        // From here on, not from when the dialog opens: the reconfiguration notification can
        // arrive first, and protection would undo the change.
        awaitingConfirmation.insert(info.persistentKey)

        HardwareQueue.shared.run {
            let ok = target.apply(to: info)
            let showing = ScreenLook(DisplayRegistry.shared.display(like: info) ?? info)
            DispatchQueue.main.async {
                guard self.unconfirmed.isCurrent(entry.number) else { return }
                self.refresh()
                if !ok { self.say(failure) }
                let open = ok ? self.unconfirmed.entry : self.unconfirmed.refused(entry.number, stillShowing: showing)
                guard let open, open.latest != open.original else {
                    // Refused with nothing pending, or picked its way back to where it started.
                    _ = self.unconfirmed.revert()
                    self.awaitingConfirmation.remove(info.persistentKey)
                    return
                }
                self.askToKeep(open, on: info)
            }
        }
    }

    private func askToKeep(_ entry: UnconfirmedChange<ScreenLook>.Entry, on info: DisplayInfo) {
        let turned = entry.latest.rotation != entry.original.rotation
        let resized = entry.latest.mode != entry.original.mode
        let what = [resized ? entry.latest.mode?.describe() : nil,
                    turned ? entry.latest.rotation.label : nil].compactMap { $0 }.joined(separator: " · ")
        ConfirmRevertPanel.present(
            title: turned && !resized ? L10n.t("保留这个方向？", "Keep this orientation?")
                                      : L10n.t("保留这个分辨率？", "Keep this resolution?"),
            message: L10n.t("\(info.name) 已切换到 \(what)", "\(info.name) switched to \(what)"),
            onKeep: { self.keepUnconfirmed(on: info) },
            onRevert: { self.revertUnconfirmed() })
    }

    private func keepUnconfirmed(on info: DisplayInfo) {
        let key = info.persistentKey
        let showing = DisplayRegistry.shared.display(like: info).map(ScreenLook.init)
        awaitingConfirmation.remove(key)
        guard let kept = unconfirmed.keep(ifShown: { showing?.confirms($0) == true }) else {
            // Something else changed it meanwhile. Storing the pick would make a locked display
            // jump to it later.
            status = L10n.t("屏幕现在不是刚才选的样子，没有保存。", "The display no longer shows what you picked, so it was not saved.")
            refresh()
            return
        }
        status = nil
        // A locked display now holds what was just confirmed.
        DisplaySettingsStore.shared.writeAlways(key) {
            if kept.latest.mode != kept.original.mode { $0.setMode(kept.latest.mode) }
            if kept.latest.rotation != kept.original.rotation { $0.rotation = kept.latest.rotation.rawValue }
        }
    }

    private func revertUnconfirmed() {
        guard let entry = unconfirmed.revert(), let info = unconfirmedDisplay else { return }
        put(entry.original, backOn: info)
    }

    private func put(_ look: ScreenLook, backOn info: DisplayInfo) {
        let key = info.persistentKey
        HardwareQueue.shared.run {
            let current = DisplayRegistry.shared.display(like: info)
            if let current { look.apply(to: current) }
            DispatchQueue.main.async {
                self.owedReverts[key] = current == nil ? (info, look) : nil
                if self.unconfirmed.entry == nil || self.unconfirmedDisplay?.persistentKey != key {
                    self.awaitingConfirmation.remove(key)
                }
                self.refresh()
            }
        }
    }

    /// Quitting is not an answer. Changes are committed permanently, so one nobody confirmed would
    /// outlive the app with nothing left to take it back. Installing an update quits the app too.
    public func revertUnconfirmedForQuit() {
        ConfirmRevertPanel.withdraw()
        if let before = beforePreset {
            beforePreset = nil
            HardwareQueue.shared.runAndWait(timeout: 5) { Self.restoreLooks(before) }
        }
        guard let entry = unconfirmed.revert(), let info = unconfirmedDisplay else { return }
        HardwareQueue.shared.runAndWait(timeout: 5) {
            guard let current = DisplayRegistry.shared.display(like: info) else { return }
            entry.original.apply(to: current)
        }
    }

    /// Pay back a revert that found the display gone, now that it is here again.
    private func payOwedReverts() {
        for (key, owed) in owedReverts where DisplayRegistry.shared.display(like: owed.display) != nil {
            owedReverts[key] = nil
            awaitingConfirmation.insert(key)
            put(owed.look, backOn: owed.display)
        }
    }

    /// One question at a time. Before anything that would open another one, or reshuffle the
    /// displays, the open one is answered the safe way. Its revert is queued first, so it lands
    /// before whatever comes next instead of on top of it.
    private func settleUnanswered() {
        ConfirmRevertPanel.answer(keep: false)
        // A change still being applied has no dialog yet.
        revertUnconfirmed()
        revertPreset()
    }

    func showWelcome() {
        dismissPopover?()
        LumenBarWindow.show(id: "welcome",
                         title: L10n.t("欢迎使用 PWE Lumen Bar", "Welcome to PWE Lumen Bar"),
                         size: NSSize(width: 460, height: 540)) {
            WelcomeView(controller: self) {
                LumenBarWindow.close(id: "welcome")
            }
        }
    }

    public func showWelcomeIfFirstRun() {
        guard WelcomeView.shouldShow else { return }
        // Give the status item a moment to exist before a window steals focus.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            self.showWelcome()
            // Shown is seen. Closed with the red button, it used to come back at every launch.
            WelcomeView.markSeen()
        }
    }

    /// Opening the settings window from one place, so the menu and the URL
    /// scheme cannot drift apart.
    func openSettings() {
        dismissPopover?()
        SettingsWindow.show(self)
    }

    /// The details window. Opened at once and filled in when the display has answered: reading
    /// everything about a monitor takes seconds.
    func showDetails(_ card: DisplayCard) {
        dismissPopover?()
        LumenBarWindow.show(id: "details-\(card.id)", title: card.info.name) {
            DisplayDetailsLoader(info: card.info)
        }
    }

    // MARK: - Naming and protection

    /// Two identical monitors report identical names; this is the only way to
    /// tell them apart in the menu.
    func renameDisplay(_ card: DisplayCard) {
        let name: String?
        switch Prompt.displayName(current: card.info.name, systemName: card.info.systemName) {
        case .cancelled: return
        case .system: name = nil
        case .name(let chosen): name = chosen
        }
        DisplayNameStore.shared.setName(name, forKey: card.info.persistentKey)
        refresh()
    }

    func toggleProtection(_ card: DisplayCard) {
        let enabling = !card.isProtected
        DisplaySettingsStore.shared.setProtected(enabling, for: card.info)
        update(card.id) { $0.isProtected = enabling }
        status = enabling
            ? L10n.t("\(card.info.name) 的分辨率和方向已锁定",
                     "\(card.info.name)'s resolution and orientation are locked")
            : nil
    }

    // MARK: - Forced HiDPI

    /// Install a display override so a monitor that advertises no HiDPI modes
    /// gets them. Needs admin rights and a restart, so both are stated plainly
    /// before anything is written.
    func forceHiDPI(_ card: DisplayCard) {
        guard let plan = HiDPIOverride.plan(for: card.info) else {
            status = L10n.t("无法为这块屏生成覆盖文件", "Could not build an override for this display")
            return
        }
        let sizes = plan.logicalSizes
            .map { "\(Int($0.width))×\(Int($0.height))" }
            .joined(separator: ", ")

        guard Prompt.confirm(
            title: L10n.t("为 \(plan.displayName) 强制开启 HiDPI？", "Force HiDPI on \(plan.displayName)?"),
            message: L10n.t("""
                将写入系统显示器覆盖文件，加入这些 HiDPI 档位：
                \(sizes)

                • 需要管理员密码（由 macOS 自己弹窗，PWE Lumen Bar 不接触密码）
                • 重启后才会生效
                • 写入位置：\(plan.installPath)
                • 之后可以在同一个菜单里移除
                """, """
                This writes a system display override adding these HiDPI sizes:
                \(sizes)

                • Needs an administrator password — macOS asks for it directly, PWE Lumen Bar never sees it
                • Takes effect only after a restart
                • Written to: \(plan.installPath)
                • Removable from the same menu afterwards
                """))
        else { return }

        HardwareQueue.shared.run {
            let result = HiDPIOverride.install(plan)
            DispatchQueue.main.async {
                switch result {
                case .installed:
                    self.status = L10n.t("已写入，重启后生效", "Written — restart to take effect")
                case .cancelled:
                    self.status = nil
                case .failed(let reason):
                    self.status = L10n.t("写入失败：\(reason)", "Could not write it: \(reason)")
                }
                self.refresh()
            }
        }
    }

    func removeHiDPIOverride(_ card: DisplayCard) {
        guard let plan = HiDPIOverride.plan(for: card.info) else { return }
        removeHiDPI { HiDPIOverride.remove(plan) }
    }

    /// Overrides on disk, whether or not their monitors are attached. Read when Settings opens.
    @Published private(set) var hidpiOverrides: [HiDPIOverride.Installed] = []

    func refreshHiDPIOverrides() {
        hidpiOverrides = HiDPIOverride.installed()
    }

    func removeHiDPIOverride(_ override: HiDPIOverride.Installed) {
        removeHiDPI { HiDPIOverride.remove(override) }
    }

    private func removeHiDPI(_ remove: @escaping @Sendable () -> HiDPIOverride.InstallResult) {
        HardwareQueue.shared.run {
            let result = remove()
            DispatchQueue.main.async {
                switch result {
                case .installed:
                    self.status = L10n.t("已移除，重启后恢复", "Removed — restart to take effect")
                case .cancelled:
                    self.status = nil
                case .failed(let reason):
                    self.status = L10n.t("移除失败：\(reason)", "Could not remove it: \(reason)")
                }
                self.refreshHiDPIOverrides()
                self.refresh()
            }
        }
    }

    // MARK: - Per-display sleep

    /// Turn one display off. The route is chosen per display — DDC power for
    /// monitors that speak it, taken off the desktop for the ones that do not.
    /// Turn one display off, reversibly: it leaves the desktop, the monitor
    /// keeps its power, and a row takes its card's place in the panel.
    ///
    /// If it is the display the pointer is on, the person may be left looking
    /// at a screen that just went dark, so the result is offered for keeping on
    /// the display that remains — and reverts by itself if nobody answers.
    func turnOff(_ card: DisplayCard) {
        let info: DisplayInfo
        switch live(card) {
        case .found(let current): info = current
        case .gone: return say(Self.goneMessage, onCard: card.info.persistentKey)
        case .ambiguous: return say(Self.ambiguousMessage, onCard: card.info.persistentKey)
        }
        let key = info.persistentKey
        guard !turningOff.contains(key) else { return }
        let underPointer = cardUnderCursor()?.id == info.id
        let slot = cards.firstIndex { $0.id == info.id } ?? cards.count
        settleUnanswered()
        let displays = DisplayRegistry.shared.onlineDisplays()
        turningOff.insert(key)
        notes[key] = nil

        HardwareQueue.shared.run {
            let outcome = PowerEngine.sleepDisplay(info)
            DispatchQueue.main.async {
                self.turningOff.remove(key)
                guard case .slept = outcome else {
                    self.say(outcome.message, onCard: key)
                    return
                }
                let record = self.record(info, reason: .manual, slot: slot, among: displays)
                if info.isBuiltin, !self.autoDisconnectBuiltIn,
                   displays.contains(where: { !$0.isBuiltin }),
                   !Defaults.shared.bool(forKey: Self.autoCollapseOfferedKey) {
                    self.offersAutoCollapse = true
                }
                self.refresh()
                if underPointer { self.offerToKeep(record) }
            }
        }
    }

    /// The safety net for switching off the screen someone is looking at.
    /// Return is deliberately not "keep": a reflexive press on a screen you
    /// cannot see must not make the dark state stick.
    private func offerToKeep(_ record: OffRecord) {
        ConfirmRevertPanel.present(
            title: L10n.t("让 \(record.name) 保持熄灭？", "Keep \(record.name) off?"),
            message: L10n.t("你熄掉的是光标所在的那块屏。如果看不到这条提示也没关系 —— 不做任何操作，它会自己亮回来。",
                            "That was the display the pointer was on. If you cannot see this, do nothing — it comes back on by itself."),
            keepIsDefault: false,
            avoiding: record.displayID,
            onKeep: {},
            onRevert: { [weak self] in self?.turnOn(record) })
    }

    @discardableResult
    private func record(_ info: DisplayInfo, reason: OffRecord.Reason, slot: Int,
                        among displays: [DisplayInfo]) -> OffRecord {
        let record = OffDisplayStore.record(for: info, among: displays, reason: reason, slot: slot)
        OffDisplayStore.shared.add(record)
        offRecords.removeAll { $0.displayID == record.displayID }
        offRecords.append(record)
        return record
    }

    func turnOn(_ record: OffRecord) {
        guard !turningOff.contains(record.key) else { return }
        // Before the display comes back: the refresh that follows is what the rule reacts to.
        let pausesRule = autoDisconnectBuiltIn && record.key == "builtin"
        if pausesRule { autoCollapse.turnedBackOnByHand() }
        turningOff.insert(record.key)
        notes[record.key] = nil
        HardwareQueue.shared.run {
            let back = PowerEngine.turnBackOn(record)
            let asleep = PowerEngine.displaysAreAsleep
            DispatchQueue.main.async {
                self.turningOff.remove(record.key)
                if back {
                    OffDisplayStore.shared.remove(record)
                    self.offRecords.removeAll { $0.id == record.id }
                    if record.key == "builtin" { self.offersAutoCollapse = false }
                    if pausesRule {
                        let note = L10n.t("这次先不收起。拔掉外接屏再接上，会重新自动收起。",
                                          "Staying on for now. It is put away again the next time an external display connects.")
                        self.pausedNote = note
                        self.notes[record.key] = note
                    }
                } else {
                    if !asleep { self.didNotComeBack.insert(record.id) }
                    // Keep the record: it is still the only way back. Say why it
                    // did not work, on the row, where the button was pressed.
                    self.say(asleep
                             ? L10n.t("屏幕在睡眠时点不亮 —— 唤醒后再试一次。",
                                      "A display cannot come back while the screens are asleep — wake them and try again.")
                             : L10n.t("没能点亮。如果这块屏已经拔掉了，可以移除这一行 —— 重新接上时它会自己出现。",
                                      "It did not come back. If it has been unplugged, remove this row — it will appear by itself when reconnected."),
                             onCard: record.key)
                }
                self.refresh()
            }
        }
    }

    /// For a display that is gone — unplugged since it was switched off. Its
    /// record could otherwise never retire, because nothing will ever report
    /// its ID or identity as back.
    func forget(_ record: OffRecord) {
        OffDisplayStore.shared.remove(record)
        offRecords.removeAll { $0.id == record.id }
        notes[record.key] = nil
    }

    func turnOnAll() {
        for record in offRecords { turnOn(record) }
    }

    /// Put every display this app switched off back on the desktop — on quit,
    /// synchronously, because nothing will be left running to do it later.
    /// The same rule as the gamma tables: never leave a change behind with no
    /// app around to undo it.
    ///
    /// Only records whose display is seen to come back are cleared. One that
    /// does not — the screens asleep at logout, say — stays, and the next launch
    /// shows it as off with its row, instead of the display being off with no
    /// record anywhere.
    public func restoreDisplaysForQuit() {
        let records = OffDisplayStore.shared.records
        for record in records { _ = PowerEngine.setEnabled(true, id: record.displayID) }
        for record in records where PowerEngine.waitUntilOnline(record, timeout: 2) {
            OffDisplayStore.shared.remove(record)
        }
    }

    /// What Quit will do, said before it happens.
    var quitTitle: String {
        offRecords.isEmpty
            ? L10n.t("退出 PWE Lumen Bar", "Quit PWE Lumen Bar")
            : L10n.t("退出（熄掉的屏会重新亮起）", "Quit (switched-off displays come back on)")
    }

    func acceptAutoCollapse() {
        Defaults.shared.set(true, forKey: Self.autoCollapseOfferedKey)
        setAutoDisconnectBuiltIn(true)
    }

    func declineAutoCollapse() {
        Defaults.shared.set(true, forKey: Self.autoCollapseOfferedKey)
        offersAutoCollapse = false
    }

    func enableLoginItemFromOffer() {
        setLaunchesAtLogin(true)
        offersLoginItem = false
    }

    func dismissLoginItemOffer() {
        offersLoginItem = false
    }

    /// Everything this app deliberately does not do — three displays, mixed
    /// mirroring, arrangement by dragging — is one click away where macOS does it.
    func openDisplaySettings() {
        dismissPopover?()
        if let url = URL(string: "x-apple.systempreferences:com.apple.Displays-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    /// The display a mirror shows, by name, for the badge that says so.
    func mirrorSourceName(of card: DisplayCard) -> String? {
        guard card.info.isMirrored else { return nil }
        return cards.first { $0.id == card.info.mirrorSource }?.info.name
    }

    func toggleSleep(_ card: DisplayCard) {
        if card.isAsleep {
            // Backlight cut over DDC: the monitor is still on the desktop, so
            // bring the backlight back rather than re-enabling anything.
            let info = card.info
            HardwareQueue.shared.run {
                PowerEngine.setDDCPower(.on, display: info)
                DispatchQueue.main.async { self.refresh() }
            }
        } else {
            turnOff(card)
        }
    }

    /// Records that were tried and failed since the displays last changed. An unplugged monitor keeps
    /// its row, and would otherwise hold the shortcut for good.
    private var didNotComeBack: Set<String> = []

    /// One key, there and back: with a display switched off by hand, it lights the last of them
    /// again. The one under the pointer cannot be it, because a display that is off has no pointer.
    func sleepUnderCursor() {
        let card = cardUnderCursor()
        if let card, card.isAsleep { return toggleSleep(card) }
        // The built-in panel put away by the rule is where it was asked to be.
        let candidates = offRecords.filter { $0.reason != .automatic && !didNotComeBack.contains($0.id) }
        if let last = candidates.max(by: { $0.date < $1.date }) {
            settleUnanswered()
            return turnOn(last)
        }
        if let card { turnOff(card) }
    }

    // MARK: - Ambient follow

    /// Its light sensor is what followers go by, so with the panel off there is nothing to follow.
    var builtInIsLit: Bool { cards.contains { $0.info.isBuiltin } }

    /// Tie an external display's brightness to the built-in panel's, which
    /// macOS keeps adjusted from the ambient light sensor.
    func toggleFollowBuiltIn(_ card: DisplayCard) {
        let enabling = !card.followsBuiltIn
        let builtInValue = cards.first(where: { $0.info.isBuiltin })?.brightness

        // Capture the ratio as it stands, so a screen the user keeps dimmer
        // stays proportionally dimmer rather than snapping to match.
        let ratio = enabling ? AmbientFollow.ratio(of: card.brightness, to: builtInValue) : nil

        // Written unconditionally, but without switching on "remember every
        // display's settings" — that is a separate preference with its own
        // toggle, and turning it on behind the user's back is not this
        // feature's business.
        DisplaySettingsStore.shared.writeAlways(card.info.persistentKey) { preferences in
            preferences.followsBuiltIn = enabling
            // Nil with the panel off: it is taken when the panel is back.
            preferences.followRatio = ratio
        }
        update(card.id) { $0.followsBuiltIn = enabling }
        refreshAmbientSync()

        status = enabling
            ? builtInIsLit
                ? L10n.t("\(card.info.name) 将跟随内建屏亮度", "\(card.info.name) now follows the built-in display")
                : L10n.t("内建屏现在没亮着，等它亮了再跟随", "The built-in display is off. Following starts when it is back.")
            : nil
    }

    /// Switched on, but not working yet, and why. Drawn under the switch in Settings, where these
    /// keys are switched on. It goes away by itself once the permission is there.
    @Published private(set) var mediaKeysNote: String?

    func applyMediaKeySetting(_ enabled: Bool) {
        let ok = mediaKeys.setEnabled(enabled)
        mediaKeysEnabled = enabled
        guard enabled, !ok else {
            if let mediaKeysNote, status == mediaKeysNote { status = nil }
            mediaKeysNote = nil
            return
        }
        mediaKeysNote = MediaKeyTap.hasPermission
            ? L10n.t("系统没有让 PWE Lumen Bar 接管这些键。退出再打开一次试试。",
                     "macOS did not let PWE Lumen Bar take these keys. Quit it and open it again.")
            : L10n.t("还差「辅助功能」权限。在系统设置的「隐私与安全性 → 辅助功能」里打开 PWE Lumen Bar，回到这里就生效。",
                     "Still needs Accessibility permission. Turn PWE Lumen Bar on in System Settings, under Privacy & Security \u{2192} Accessibility. It starts working when you come back here.")
        // On the panel too: whoever is looking at it should not be left with keys that quietly
        // stopped working.
        status = mediaKeysNote
    }

    func openAccessibilitySettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
        else { return }
        NSWorkspace.shared.open(url)
    }

    func setLaunchesAtLogin(_ enabled: Bool) {
        LoginItem.setEnabled(enabled)
        loginItem = LoginItem.state
    }

    /// Permissions are given in System Settings, so the moment to look again is coming back.
    private func appBecameActive() {
        loginItem = LoginItem.state
        // Asked first: applying the setting without it would put the system's dialog up again.
        if mediaKeysNote != nil, MediaKeyTap.hasPermission { applyMediaKeySetting(true) }
    }

    private func refreshAmbientSync() {
        ambientSync.update(hasFollowers: cards.contains { $0.followsBuiltIn })
    }

    // MARK: - Presets

    func savePreset(named name: String) {
        // Reading every display's current state is a string of DDC round trips.
        HardwareQueue.shared.run {
            _ = PresetStore.shared.capture(name: name)
            DispatchQueue.main.async {
                self.presets = PresetStore.shared.presets
                self.status = L10n.t("已保存场景「\(name)」", "Saved preset \u{201C}\(name)\u{201D}")
            }
        }
    }

    func applyPreset(_ preset: Preset) {
        settleUnanswered()
        // Locks hold against changes from outside. This one was asked for here, so they stand
        // aside while it happens and hold the new state afterwards.
        let keys = Set(preset.displays.map(\.persistentKey))
        awaitingConfirmation.formUnion(keys)
        presetKeys = keys
        let before = DisplayRegistry.shared.onlineDisplays()
        presetRun += 1
        let run = presetRun
        beforePreset = before
        HardwareQueue.shared.run {
            let outcome = PresetStore.shared.apply(preset)
            let changed = before.filter { old in
                DisplayRegistry.shared.display(like: old).map { ScreenLook($0) != ScreenLook(old) } ?? false
            }
            DispatchQueue.main.async {
                // Taken back already, while it was still being applied.
                guard run == self.presetRun, self.beforePreset != nil else { return }
                self.say(Self.describe(outcome, of: preset), worked: !outcome.applied.isEmpty && outcome.missingMode.isEmpty)
                self.refresh()
                guard !changed.isEmpty else { return self.keepPreset() }
                let names = changed.map(\.name).joined(separator: L10n.t("、", ", "))
                ConfirmRevertPanel.present(
                    title: L10n.t("保留场景「\(preset.name)」？", "Keep the preset \u{201C}\(preset.name)\u{201D}?"),
                    message: L10n.t("它改了 \(names) 的分辨率或方向。", "It changed the resolution or orientation of \(names)."),
                    onKeep: { self.keepPreset() },
                    onRevert: { self.revertPreset() })
            }
        }
    }

    /// The displays as they were before a preset that nobody has confirmed yet.
    private var beforePreset: [DisplayInfo]?
    /// Every display the preset names, attached or not: their locks stand aside while it is being
    /// asked about, and all of them have to come back.
    private var presetKeys: Set<String> = []
    private var presetRun = 0

    private func keepPreset() {
        guard let before = beforePreset else { return }
        beforePreset = nil
        let settings = DisplaySettingsStore.shared
        for display in DisplayRegistry.shared.onlineDisplays() where settings.isProtected(display.persistentKey) {
            settings.setProtected(true, for: display)
        }
        awaitingConfirmation.subtract(presetKeys.union(before.map(\.persistentKey)))
    }

    /// Resolution, orientation and position go back. Brightness, colour and volume stay as the
    /// preset set them: they cannot leave anyone without a picture.
    private func revertPreset() {
        guard let before = beforePreset else { return }
        beforePreset = nil
        let keys = presetKeys
        HardwareQueue.shared.run {
            let gone = Self.restoreLooks(before)
            DispatchQueue.main.async {
                // Unplugged with the question open: put back when it returns, like any other change.
                for display in gone { self.owedReverts[display.persistentKey] = (display, ScreenLook(display)) }
                self.awaitingConfirmation.subtract(keys.union(before.map(\.persistentKey)))
                self.refresh()
            }
        }
    }

    /// Returns the displays that were not there to be put back.
    @discardableResult
    private nonisolated static func restoreLooks(_ before: [DisplayInfo]) -> [DisplayInfo] {
        var origins: [CGDirectDisplayID: CGPoint] = [:]
        var gone: [DisplayInfo] = []
        for old in before {
            guard let current = DisplayRegistry.shared.display(like: old) else { gone.append(old); continue }
            ScreenLook(old).apply(to: current)
            origins[current.id] = old.bounds.origin
        }
        if !origins.isEmpty { ArrangementEngine.applyOrigins(origins) }
        return gone
    }

    private static func describe(_ outcome: PresetStore.Outcome, of preset: Preset) -> String {
        guard !outcome.applied.isEmpty else {
            return L10n.t("场景「\(preset.name)」里的显示器都不在线",
                          "None of the displays in \u{201C}\(preset.name)\u{201D} are attached")
        }
        let done = L10n.t("已应用场景「\(preset.name)」到 \(outcome.applied.count) 块屏。",
                          "Applied \u{201C}\(preset.name)\u{201D} to \(outcome.applied.count) display(s).")
        guard !outcome.missingMode.isEmpty else { return done }
        let names = outcome.missingMode.joined(separator: L10n.t("、", ", "))
        return done + L10n.t("\(names) 现在没有当时的分辨率，没有切换。",
                             " \(names) no longer offers the saved resolution, so that was left alone.")
    }

    func deletePreset(_ preset: Preset) {
        PresetStore.shared.delete(preset.id)
        presets = PresetStore.shared.presets
    }

    // MARK: - Colour management

    func applyColorProfile(_ profile: ColorProfile, to card: DisplayCard) {
        let info = card.info
        HardwareQueue.shared.run {
            let ok = ColorEngine.apply(profile, to: info.id)
            DispatchQueue.main.async {
                self.status = ok
                    ? L10n.t("\(info.name) 已切换到 \(profile.name)",
                             "\(info.name) switched to \(profile.name)")
                    : L10n.t("颜色配置切换失败", "Could not switch the colour profile")
                self.refresh()
            }
        }
    }

    func resetColorProfile(_ card: DisplayCard) {
        let info = card.info
        HardwareQueue.shared.run {
            _ = ColorEngine.resetToFactory(displayID: info.id)
            DispatchQueue.main.async { self.refresh() }
        }
    }

    // MARK: - Arrangement

    func place(_ card: DisplayCard, _ edge: ArrangementEdge) {
        let online = DisplayRegistry.shared.onlineDisplays()
        guard let info = liveOrExplain(card) else { return }
        guard let anchor = online.first(where: { $0.isMain && $0.id != info.id })
                ?? online.first(where: { $0.id != info.id }) else {
            say(L10n.t("只有一块屏，无法排列", "Only one display — nothing to arrange against"))
            return
        }
        let ok = ArrangementEngine.place(info, edge, relativeTo: anchor)
        status = nil
        if !ok { say(L10n.t("排列失败", "Could not rearrange")) }
        refresh()
    }

    func tileHorizontally() {
        _ = ArrangementEngine.tileHorizontally(cards.map(\.info))
        refresh()
    }

    // MARK: - Screen capture

    /// Capture one display at its full framebuffer resolution.
    ///
    /// The first run raises the Screen Recording prompt; until it is granted
    /// the capture throws rather than silently producing a black image, which
    /// is what the deprecated CoreGraphics path used to do.
    func captureToFile(_ card: DisplayCard) {
        let info = card.info
        Task {
            do {
                let image = try await CaptureEngine.capture(info)
                let url = try await Task.detached { try CaptureEngine.save(image, display: info) }.value
                self.say(L10n.t("已保存到桌面：\(url.lastPathComponent)",
                                "Saved to the desktop: \(url.lastPathComponent)"), worked: true)
            } catch {
                self.say(error.localizedDescription)
            }
        }
    }

    func captureToClipboard(_ card: DisplayCard) {
        let info = card.info
        Task {
            do {
                let image = try await CaptureEngine.capture(info)
                let png = await Task.detached { CaptureEngine.pngData(from: image) }.value
                let ok = png.map { CaptureEngine.copyToPasteboard($0) } ?? false
                self.say(ok ? L10n.t("\(info.name) 已拷贝到剪贴板", "\(info.name) copied to the clipboard")
                            : L10n.t("拷贝失败", "Could not copy to the clipboard"), worked: ok)
            } catch {
                self.say(error.localizedDescription)
            }
        }
    }

    /// Every display, one file each — the case macOS handles but never labels.
    func captureAllToFiles() {
        let infos = cards.map(\.info)
        Task {
            var saved: [String] = []
            for info in infos {
                do {
                    let image = try await CaptureEngine.capture(info)
                    let url = try await Task.detached { try CaptureEngine.save(image, display: info) }.value
                    saved.append(url.lastPathComponent)
                } catch {
                    self.say(error.localizedDescription)
                    return
                }
            }
            self.say(L10n.t("已保存 \(saved.count) 张到桌面",
                            "Saved \(saved.count) screenshot(s) to the desktop"), worked: true)
        }
    }

    func captureUnderCursor() {
        guard let card = cardUnderCursor() else { return }
        captureToFile(card)
    }

    // MARK: - Power and arrangement

    func setAsMain(_ card: DisplayCard) {
        guard let info = liveOrExplain(card) else { return }
        HardwareQueue.shared.run {
            let ok = PowerEngine.setAsMain(info)
            DispatchQueue.main.async {
                self.status = nil
                if !ok { self.say(L10n.t("设为主屏失败", "Could not set the main display")) }
                self.refresh()
            }
        }
    }

    /// Cutting a monitor's power over DDC can take its I2C pipe down with it,
    /// leaving no way back except the monitor's own button — so this asks first.
    func turnOffBacklight(_ card: DisplayCard) {
        let info = card.info
        guard Prompt.confirm(
            title: L10n.t("给 \(info.name) 断电？", "Cut power to \(info.name)?"),
            message: L10n.t("只在你够得着这台显示器的电源键时断电。\n断电后，它可能从系统里消失，只能按它的电源键恢复。\n\n原因：有些显示器断电时，DDC 通道也一起消失，软件就发不出开机指令了。\n\n如果想随时点亮回来，就改用卡片上的「熄屏」。",
                            "Cut power only if you can reach this monitor's power button.\nThe monitor may then vanish from the Mac, and only its own power button brings it back.\n\nWhy: some monitors drop their DDC channel with the power, so no software can send the power-on.\n\nIf you want to turn it back on from here, use the card's Turn off button instead."),
            confirmLabel: L10n.t("断电", "Cut Power"))
        else { return }
        HardwareQueue.shared.run {
            let ok = PowerEngine.setDDCPower(.off, display: info)
            DispatchQueue.main.async {
                // It may have been the only lit one while others are switched off.
                self.keepAPicture()
                self.status = ok
                    ? L10n.t("已给 \(info.name) 断电。如果它没有回来，按它的电源键。",
                             "\(info.name) is powered off. If it does not come back, press its power button.")
                    : L10n.t("这台显示器不接受 DDC 断电",
                             "This monitor does not accept a DDC power cut")
            }
        }
    }

    func toggleMirror(_ card: DisplayCard) {
        guard let liveInfo = liveOrExplain(card) else { return }
        let target: CGDirectDisplayID? = liveInfo.isMirrored
            ? nil
            : cards.first { $0.info.isMain && $0.id != card.id }?.id
        guard card.info.isMirrored || target != nil else {
            say(L10n.t("没有可镜像的目标屏幕", "No display available to mirror to"))
            return
        }
        settleUnanswered()
        HardwareQueue.shared.run {
            PowerEngine.setMirror(liveInfo, to: target)
            DispatchQueue.main.async { self.refresh() }
        }
    }

    /// Switching language re-renders every label; the views observe this
    /// controller, so bumping a counter is what makes the change visible.
    func setLanguage(_ language: Language) {
        L10n.override = language
        languageRevision += 1
    }

    /// Re-pair a monitor with a different DDC channel.
    ///
    /// Channels are matched by asking each monitor who it is. Two identical ones without a serial
    /// give the same answer, and this is the correction for that. Nil goes back to automatic.
    func setDDCChannel(_ channel: Int?, for card: DisplayCard) {
        if let channel {
            DDCRegistry.shared.setChannel(channel, forKey: card.info.persistentKey)
        } else {
            DDCRegistry.shared.clearChannel(forKey: card.info.persistentKey)
        }
        BrightnessEngine.shared.invalidate()
        refresh()
    }

    func sleepAll() {
        PowerEngine.sleepAllDisplays()
    }
}
