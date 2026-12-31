import AppKit
import LumenBarCore

/// What a bug report needs, as one piece of text on the clipboard. Nothing is sent, and serial
/// numbers are taken out, because the place it is pasted is public.
enum Diagnostics {
    static let logLines = 60

    /// Gathers off the main thread, since asking a monitor takes a moment, then copies.
    @MainActor static func copy(done: @escaping @MainActor () -> Void) {
        let version = Brand.version
        Task {
            let report = await Task.detached { Diagnostics.text(version: version) }.value
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(report, forType: .string)
            done()
        }
    }

    static func text(version: String) -> String {
        var lines = ["PWE Lumen Bar \(version) · macOS \(Platform.osVersionString) (\(Platform.buildVersion)) · \(Platform.chipName)", ""]
        for check in Platform.compatibilityReport() {
            lines.append("\(check.ok ? "ok " : "NO ") \(check.name): \(check.detail)")
        }
        let displays = DisplayRegistry.shared.onlineDisplays()
        for display in displays {
            lines.append("")
            lines.append(DetailsEngine.details(for: display).plainText())
        }
        if let log = try? String(contentsOf: Log.fileURL, encoding: .utf8) {
            lines += ["", "log, last \(logLines) lines"]
            lines += log.split(separator: "\n").suffix(logLines).map(String.init)
        }
        return PublicText.scrub(lines.joined(separator: "\n"), serials: displays.map(\.serial), home: NSHomeDirectory())
    }
}
