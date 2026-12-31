import Foundation
import LumenBarCore
#if LUMEN_SPARKLE
import Sparkle
#endif

/// Updates with Sparkle (from 1.2.2; `07 TOOLS/AUTO-UPDATE.md`).
///
/// Sparkle reads `SUFeedURL` and `SUPublicEDKey` from Info.plist (`scripts/build-app.sh`),
/// requires a signed feed, and installs only an archive whose EdDSA signature matches the key
/// and whose code signature has this app's team. What a check sends is in `UpdateFeed`.
///
/// Off until the reader turns it on, as the old reminder was: `SUEnableAutomaticChecks` is false
/// in Info.plist, so Sparkle never asks on its own, and the Settings switch is the only way in.
/// With checks on, a new version downloads by itself and installs when the app quits
/// (`SUAutomaticallyUpdate`). "Check now" is its own consent for one check.
///
/// A scheduled check never takes the focus: this is a menu bar app with nothing in front.
/// Sparkle's "gentle reminder" hands the found version to `pending`; the panel's ⋯ menu and
/// Settings show it, and choosing it opens Sparkle's window.
///
/// The app links Sparkle only when `scripts/build-app.sh` builds it (compile condition
/// LUMEN_SPARKLE, from `07 TOOLS/sparkle-deps.sh`). `swift test` and the screenshot tool build
/// without it, and there this type is a stub that never checks.
@MainActor
public final class Updater: NSObject, ObservableObject {
    public static let shared = Updater()

    /// A version a scheduled check found and the reader has not looked at yet.
    @Published public private(set) var pending: String?

    #if LUMEN_SPARKLE
    private var updater: SPUUpdater?
    #endif

    /// This build has the updater in it.
    public nonisolated static var isBuilt: Bool {
        #if LUMEN_SPARKLE
        return true
        #else
        return Shots.stagedVersion != nil
        #endif
    }

    /// Starts Sparkle once, after the interface exists, and moves over the 1.1–1.2.1 switch.
    public func start() {
        #if LUMEN_SPARKLE
        guard updater == nil else { return }
        let updater = SPUUpdater(hostBundle: .main, applicationBundle: .main,
                                 userDriver: SPUStandardUserDriver(hostBundle: .main, delegate: self),
                                 delegate: self)
        self.updater = updater
        do {
            try updater.start()
        } catch {
            Log.error("updates: did not start: \((error as NSError).domain) \((error as NSError).code)")
            return
        }
        // Someone who had the old switch on agreed to checks, not to installs: Sparkle's
        // window offers "automatically download and install" the next time there is a version.
        if let consent = UpdateFeed.Legacy.takeConsent() {
            updater.automaticallyChecksForUpdates = consent
            if consent { updater.automaticallyDownloadsUpdates = false }
            Log.info("updates: moved the old switch over, checks=\(consent)")
        }
        Log.info("updates: started, checks=\(updater.automaticallyChecksForUpdates)")
        #endif
    }

    /// The Settings switch. Sparkle keeps it in this app's own defaults.
    public var automaticallyChecks: Bool {
        get {
            #if LUMEN_SPARKLE
            return updater?.automaticallyChecksForUpdates ?? false
            #else
            return false
            #endif
        }
        set {
            #if LUMEN_SPARKLE
            objectWillChange.send()
            updater?.automaticallyChecksForUpdates = newValue
            // Turning checks on is agreeing to the switch's own words: download and install.
            if newValue { updater?.automaticallyDownloadsUpdates = true }
            Log.info("updates: checks=\(newValue)")
            #endif
        }
    }

    /// Sparkle can be asked right now.
    public var canCheck: Bool {
        #if LUMEN_SPARKLE
        return updater?.canCheckForUpdates ?? false
        #else
        return false
        #endif
    }

    /// "Check now", or the found version in the menu: Sparkle's window, now.
    public func checkNow() {
        #if LUMEN_SPARKLE
        Log.info("updates: check asked for")
        updater?.checkForUpdates()
        #endif
    }

    fileprivate func setPending(_ version: String?) {
        guard pending != version else { return }
        pending = version
    }
}

#if LUMEN_SPARKLE
extension Updater: SPUUpdaterDelegate {
    public nonisolated func feedURLString(for updater: SPUUpdater) -> String? {
        UpdateFeed.override()
    }

    public nonisolated func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        Log.info("updates: found \(item.displayVersionString) (\(item.versionString))")
    }

    public nonisolated func updaterDidNotFindUpdate(_ updater: SPUUpdater) {
        Log.info("updates: none newer")
    }

    public nonisolated func updater(_ updater: SPUUpdater, didAbortWithError error: Error) {
        // Offline, a proxy, a feed that is not signed: logged, never shown for a scheduled check.
        Log.info("updates: stopped: \((error as NSError).domain) \((error as NSError).code)")
    }
}

extension Updater: SPUStandardUserDriverDelegate {
    public nonisolated var supportsGentleScheduledUpdateReminders: Bool { true }

    public nonisolated func standardUserDriverShouldHandleShowingScheduledUpdate(
        _ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool) -> Bool {
        // Sparkle shows its window itself only when the reader is already looking at this app.
        immediateFocus
    }

    public nonisolated func standardUserDriverWillHandleShowingUpdate(
        _ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState) {
        guard !handleShowingUpdate, !state.userInitiated else { return }
        let version = update.displayVersionString
        Task { @MainActor in Updater.shared.setPending(version) }
    }

    public nonisolated func standardUserDriverDidReceiveUserAttention(forUpdate update: SUAppcastItem) {
        Task { @MainActor in Updater.shared.setPending(nil) }
    }

    public nonisolated func standardUserDriverWillFinishUpdateSession() {
        Task { @MainActor in Updater.shared.setPending(nil) }
    }
}
#endif
