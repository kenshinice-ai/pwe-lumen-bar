import CoreGraphics
import Foundation

/// One display's state inside a preset.
public struct DisplaySnapshot: Codable, Equatable {
    public var persistentKey: String
    public var displayName: String
    public var brightness: Double?
    public var contrast: Double?
    public var warmth: Double?
    public var volume: Double?
    public var modeID: String?
    /// What the mode is; `modeID` is only its number. Nil in presets from before 1.3.0.
    public var modeSignature: String?
    public var rotation: Int?
    public var colorProfilePath: String?
    public var originX: Double?
    public var originY: Double?
}

/// A named arrangement of every attached display.
public struct Preset: Codable, Identifiable, Equatable {
    public var id: UUID
    public var name: String
    public var displays: [DisplaySnapshot]
    public var createdAt: Date

    public init(id: UUID = UUID(), name: String, displays: [DisplaySnapshot], createdAt: Date = Date()) {
        self.id = id
        self.name = name
        self.displays = displays
        self.createdAt = createdAt
    }
}

/// Saving and restoring whole-desk states.
///
/// Every individual control already exists; a preset is what turns "adjust six
/// things across two screens" into one click. Order of application matters and
/// is fixed here: orientation and resolution first because they change a display's
/// size, then positions against those new sizes, then everything cosmetic.
public final class PresetStore {
    public static let shared = PresetStore()

    private static let storageKey = "presets"
    private let lock = NSLock()

    private init() {}

    /// Read through, so a preset saved in the menu is immediately visible to
    /// `pwelumenctl` and the other way round.
    private var storage: [Preset] {
        get {
            guard let data = Defaults.shared.data(forKey: Self.storageKey),
                  let decoded = try? JSONDecoder().decode([Preset].self, from: data)
            else { return [] }
            return decoded
        }
        set {
            guard let data = try? JSONEncoder().encode(newValue) else { return }
            Defaults.shared.set(data, forKey: Self.storageKey)
        }
    }

    public var presets: [Preset] {
        lock.lock(); defer { lock.unlock() }
        return storage.sorted { $0.createdAt < $1.createdAt }
    }

    public func preset(named name: String) -> Preset? {
        presets.first { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }
    }

    // MARK: - Capture

    /// Snapshot everything currently on the desk.
    public func capture(name: String) -> Preset {
        let snapshots = DisplayRegistry.shared.onlineDisplays().map { display in
            DisplaySnapshot(
                persistentKey: display.persistentKey,
                displayName: display.name,
                brightness: BrightnessEngine.shared.brightness(of: display),
                contrast: BrightnessEngine.shared.contrast(of: display),
                warmth: BrightnessEngine.shared.warmth(of: display),
                volume: AudioEngine.shared.volume(of: display),
                modeID: display.currentMode?.id,
                modeSignature: display.currentMode?.signature,
                rotation: display.rotation.rawValue,
                colorProfilePath: ColorEngine.currentProfileURL(for: display.id)?.path,
                originX: Double(display.bounds.origin.x),
                originY: Double(display.bounds.origin.y)
            )
        }
        let preset = Preset(name: name, displays: snapshots)
        lock.lock()
        // Replacing a same-named preset is what people expect from "save".
        storage.removeAll { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }
        storage.append(preset)
        lock.unlock()
        Log.info("captured preset '\(name)' with \(snapshots.count) display(s)")
        return preset
    }

    public func delete(_ id: UUID) {
        lock.lock()
        storage.removeAll { $0.id == id }
        lock.unlock()
    }

    public func rename(_ id: UUID, to name: String) {
        lock.lock()
        if let index = storage.firstIndex(where: { $0.id == id }) {
            storage[index].name = name
            }
        lock.unlock()
    }

    // MARK: - Apply

    public struct Outcome: Sendable {
        /// Names of the displays that were matched and restored.
        public var applied: [String] = []
        /// Of those, the ones that no longer offer the saved resolution. The rest was applied.
        public var missingMode: [String] = []
    }

    /// Each saved display with the one online now. Two identical monitors share an identity and are
    /// taken in order, so each gets one of the two saved states instead of both going to the first.
    static func pairs(_ snapshots: [DisplaySnapshot],
                      _ online: [DisplayInfo]) -> [(DisplaySnapshot, DisplayInfo)] {
        var left = online
        return snapshots.compactMap { snapshot in
            guard let index = left.firstIndex(where: { $0.persistentKey == snapshot.persistentKey }) else { return nil }
            return (snapshot, left.remove(at: index))
        }
    }

    /// Displays in the preset that are not currently attached are skipped silently —
    /// a "laptop only" preset should still work while docked.
    @discardableResult
    public func apply(_ preset: Preset) -> Outcome {
        let online = DisplayRegistry.shared.onlineDisplays()
        var outcome = Outcome()

        // 1. Orientation and resolution: they change a display's size, so they go first.
        for (snapshot, display) in Self.pairs(preset.displays, online) {
            outcome.applied.append(display.name)
            var look = ScreenLook(display)
            if let rotation = snapshot.rotation.flatMap(Rotation.init(rawValue:)), rotation != look.rotation,
               RotationEngine.isSupported(for: display) {
                look.rotation = rotation
            }
            if snapshot.modeID != nil || snapshot.modeSignature != nil,
               !SavedMode.matches(display.currentMode, id: snapshot.modeID, signature: snapshot.modeSignature) {
                if let mode = SavedMode.find(id: snapshot.modeID, signature: snapshot.modeSignature,
                                             in: ModeEngine.allModes(for: display.id)) {
                    look.mode = mode
                } else {
                    outcome.missingMode.append(display.name)
                }
            }
            if look != ScreenLook(display) { look.apply(to: display) }
        }

        // 2. Positions, against the sizes that just came out of it. A portrait display is as wide
        //    as it used to be tall, so placing before turning put it in the wrong spot.
        let current = Self.pairs(preset.displays, DisplayRegistry.shared.onlineDisplays())
        var origins: [CGDirectDisplayID: CGPoint] = [:]
        for (snapshot, display) in current {
            guard let x = snapshot.originX, let y = snapshot.originY else { continue }
            origins[display.id] = CGPoint(x: x, y: y)
        }
        if !origins.isEmpty { ArrangementEngine.applyOrigins(origins) }

        // 3. Everything that does not move geometry around.
        for (snapshot, display) in current {
            if let brightness = snapshot.brightness {
                _ = BrightnessEngine.shared.setBrightness(brightness, for: display)
            }
            if let contrast = snapshot.contrast {
                _ = BrightnessEngine.shared.setContrast(contrast, for: display)
            }
            if let warmth = snapshot.warmth {
                _ = BrightnessEngine.shared.setWarmth(warmth, for: display)
            }
            if let volume = snapshot.volume {
                _ = AudioEngine.shared.setVolume(volume, for: display)
            }
            if let path = snapshot.colorProfilePath {
                let url = URL(fileURLWithPath: path)
                if FileManager.default.fileExists(atPath: path) {
                    _ = ColorEngine.apply(ColorProfile(id: path,
                                                       name: url.lastPathComponent,
                                                       url: url),
                                          to: display.id)
                }
            }
        }
        Log.info("applied preset '\(preset.name)' to \(outcome.applied.count) display(s)")
        return outcome
    }
}
