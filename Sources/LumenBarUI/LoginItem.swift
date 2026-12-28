import Foundation
import ServiceManagement

/// Launch at login, via the modern per-app registration.
enum LoginItem {
    enum State {
        case off, on
        /// Registered, but switched off in System Settings. Only the switch there can turn it on:
        /// registering again fails.
        case needsApproval
    }

    static var state: State {
        switch SMAppService.mainApp.status {
        case .enabled: return .on
        case .requiresApproval: return .needsApproval
        default: return .off
        }
    }

    /// What the switch shows: whether it was asked for. `state` says whether it works.
    static var isEnabled: Bool { state != .off }

    static func setEnabled(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            // Registration fails for a bundle running outside /Applications;
            // not worth an alert, but worth a trace.
            LumenBarLog.loginItemFailure(error)
        }
    }

    static func openSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
