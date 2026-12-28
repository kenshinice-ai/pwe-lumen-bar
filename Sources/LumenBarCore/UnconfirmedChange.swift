import Foundation

/// Resolution and orientation together: the two things a wrong choice can make unreadable.
public struct ScreenLook: Equatable {
    public var mode: DisplayMode?
    public var rotation: Rotation

    public init(mode: DisplayMode?, rotation: Rotation) {
        self.mode = mode
        self.rotation = rotation
    }

    public init(_ info: DisplayInfo) {
        self.init(mode: info.currentMode, rotation: info.rotation)
    }

    /// Whether this is what was asked about, going only by the parts that were changed. macOS may
    /// renumber the mode when a display turns, and that is not somebody changing it back.
    public func confirms(_ entry: UnconfirmedChange<ScreenLook>.Entry) -> Bool {
        (entry.latest.rotation == entry.original.rotation || rotation == entry.latest.rotation)
            && (entry.latest.mode == entry.original.mode || mode == entry.latest.mode)
    }

    /// Orientation first: a mode belongs to the orientation it was picked in. The mode is touched
    /// only when it was different to begin with, not because turning renumbered it.
    ///
    /// Returns whether both steps were accepted. A step that already holds is skipped.
    @discardableResult
    public func apply(to info: DisplayInfo) -> Bool {
        let wantsMode = ModeEngine.currentMode(for: info.id) != mode
        var ok = true
        if info.rotation != rotation { ok = RotationEngine.rotate(info, to: rotation) }
        if wantsMode, let mode, ModeEngine.currentMode(for: info.id) != mode {
            ok = ModeEngine.apply(mode, to: info.id) && ok
        }
        return ok
    }
}

/// The one change that is waiting for somebody to say they can still see.
///
/// A display has exactly one look to go back to: the one it had before the first change nobody
/// confirmed. Picking again while the question is open changes what is being asked about, never
/// what "revert" means. Going back to the previous pick instead would leave a look on screen that
/// was never confirmed, with nothing asking about it any more.
///
/// Pure values, so the order of events is tested without a display.
public struct UnconfirmedChange<Look: Equatable> {
    public struct Entry {
        public let key: String
        public let original: Look
        public fileprivate(set) var latest: Look
        /// Distinguishes this pick from an earlier one still being applied.
        public fileprivate(set) var number: Int
    }

    public private(set) var entry: Entry?
    private var count = 0

    public init() {}

    /// A new pick. `current` is what the display shows now; it only becomes the look to go back
    /// to when nothing is pending for this display. A change pending on another display has to be
    /// settled first, which is the caller's job because it takes hardware.
    public mutating func begin(key: String, current: Look, target: Look) -> Entry {
        precondition(entry == nil || entry?.key == key, "settle the other display first")
        count += 1
        let entry = Entry(key: key, original: self.entry?.original ?? current, latest: target, number: count)
        self.entry = entry
        return entry
    }

    /// Whether this pick is still the one being asked about.
    public func isCurrent(_ number: Int) -> Bool { entry?.number == number }

    /// The display refused the pick. What was on screen before it is still there, and is still
    /// unconfirmed if it was; returns that entry so the question can be asked again.
    public mutating func refused(_ number: Int, stillShowing look: Look) -> Entry? {
        guard entry?.number == number else { return nil }
        guard look != entry?.original else { entry = nil; return nil }
        entry?.latest = look
        return entry
    }

    /// "Keep" was pressed. Returns the entry only when the display really shows what was asked
    /// about, because that is what gets stored and enforced from then on.
    public mutating func keep(ifShown isShown: (Entry) -> Bool) -> Entry? {
        defer { entry = nil }
        guard let entry, isShown(entry) else { return nil }
        return entry
    }

    /// Nobody answered, or something else came up: hand back the look to return to.
    public mutating func revert() -> Entry? {
        defer { entry = nil }
        return entry
    }
}
