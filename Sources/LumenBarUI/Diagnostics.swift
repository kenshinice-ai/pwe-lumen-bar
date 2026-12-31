import AppKit
import LumenBarCore

/// What a bug report needs, as one piece of text on the clipboard. Nothing is sent.
enum Diagnostics {
    static let logLines = 60

    /// Gathers off the main thread, since asking a monitor takes a moment, then copies.
    @MainActor static func copy(done: @escaping @MainActor () -> Void) {
        let version = Brand.version
        Task {
            let text = await Task.detached { text(version: version) }.value
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            done()
        }
    }

    static func text(version: String) -> String {
        var lines = ["PWE Lumen Bar \(version) · macOS \(Platform.osVersionString) (\(Platform.buildVersion)) · \(Platform.chipName)", ""]
        for check in Platform.compatibilityReport() {
            lines.append("\(check.ok ? "ok " : "NO ") \(check.name): \(check.detail)")
        }
        for display in DisplayRegistry.shared.onlineDisplays() {
            lines.append("")
            lines.append(DetailsEngine.details(for: display).plainText())
        }
        if let log = try? String(contentsOf: Log.fileURL, encoding: .utf8) {
            lines += ["", "log, last \(logLines) lines"]
            lines += log.split(separator: "\n").suffix(logLines).map(String.init)
        }
        return lines.joined(separator: "\n")
    }
}
