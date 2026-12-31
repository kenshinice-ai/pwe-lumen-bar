import AppKit
import LumenBarCore
import SwiftUI

/// Renders the welcome window to a PNG, in both appearances.
///
/// This is the brand check. The wing is drawn from imported geometry through a
/// coordinate system that flips between AppKit and SwiftUI, and the accent has
/// to swap between amber and deep amber with the appearance — both are the kind
/// of thing that looks fine in code and wrong on screen, and neither shows up in
/// a build log. Rendering the real view is the only way to see it.
///
/// It is deliberately only this window. `ImageRenderer` cannot draw AppKit-backed
/// controls — sliders, pickers and menus come out as placeholder tiles — so the
/// panel and the settings window have to be captured from the running app.
///
/// Re-tested on macOS 26.6 (2026-09-12), because the main surface having no check at all is
/// worth ten minutes to recheck: still placeholder tiles. The panel's header and empty state
/// do render, but a shot that draws a third of the panel and leaves the display list blank is
/// worse than no shot — it looks like the bug it is not.
@MainActor
public enum Shots {

    public static func renderWelcome(to url: URL, dark: Bool = false, scale: CGFloat = 2) throws {
        let controller = DisplayController(previewCards: PreviewData.sampleCards())
        // Both halves are needed. The environment is what SwiftUI's own views
        // read; `NSAppearance.current` is what a dynamic `NSColor` — which is how
        // Brand.accent keeps amber off a paper ground — resolves against.
        NSAppearance.current = NSAppearance(named: dark ? .darkAqua : .aqua)
        // The window supplies its own ground; a rendered view has none, and white
        // text on nothing is not a screenshot.
        let renderer = ImageRenderer(content: WelcomeView(controller: controller, onDismiss: {})
                                        .background(Color(nsColor: .windowBackgroundColor))
                                        .environment(\.colorScheme, dark ? .dark : .light))
        renderer.scale = scale
        guard let image = renderer.cgImage,
              let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
        else { throw CocoaError(.fileWriteUnknown) }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try png.write(to: url)
    }
}

// MARK: - Surfaces made of AppKit controls

extension Shots {
    /// What `render` can draw.
    public enum Surface: String, CaseIterable, Sendable {
        case panel, panelBusy = "panel-busy"
        case settingsGeneral = "settings-general", settingsDisplays = "settings-displays"
        case settingsKeyboard = "settings-keyboard", settingsAbout = "settings-about"
        /// The whole window, title bar included, after going from the first pane to the last two.
        case settingsWindow = "settings-window"
        case welcome, confirm, osd, osdMessage = "osd-message"
    }

    /// Render a surface to a PNG with its real controls, from staged displays.
    ///
    /// `ImageRenderer` cannot draw sliders, pickers and menus. A view hosted in a window can draw
    /// itself into a bitmap, controls included, and needs no Screen Recording permission. The
    /// window is placed where no screen is.
    ///
    /// Nothing here reaches a display or writes a setting: the controller holds staged cards and
    /// the language is the transient override.
    public static func render(_ surface: Surface, to url: URL, dark: Bool, language: Language) throws {
        L10n.transientOverride = language
        let controller = DisplayController(previewCards: PreviewData.sampleCards())
        let view: AnyView
        switch surface {
        case .panel:
            view = AnyView(MenuRootView().environmentObject(controller))
        case .panelBusy:
            let busy = DisplayController(previewCards: PreviewData.busyCards(), off: PreviewData.offRecords(),
                                         status: L10n.t("已把 2 块屏对齐到 Philips 27B1U3900 的 55%", "Matched 2 displays to the Philips 27B1U3900's 55%"))
            view = AnyView(MenuRootView().environmentObject(busy))
        case .settingsGeneral: view = AnyView(SettingsPane.general.view(controller))
        case .settingsDisplays: view = AnyView(SettingsPane.displays.view(controller))
        case .settingsKeyboard: view = AnyView(SettingsPane.keyboard.view(controller))
        case .settingsAbout: view = AnyView(SettingsPane.about.view(controller))
        case .settingsWindow: return try renderSettingsWindow(controller, to: url, dark: dark)
        case .welcome: view = AnyView(WelcomeView(controller: controller, onDismiss: {}))
        case .confirm: view = ConfirmRevertPanel.preview()
        case .osd: view = OSDWindow.preview(message: false)
        case .osdMessage: view = OSDWindow.preview(message: true)
        }
        let ground = Color(nsColor: .windowBackgroundColor)
        let host = NSHostingView(rootView: view.background(ground))
        let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: 400, height: 400),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = host
        window.orderBack(nil)
        defer { window.orderOut(nil) }
        // Twice: a view that measures itself settles on the second pass.
        for _ in 0 ..< 2 {
            RunLoop.main.run(until: Date().addingTimeInterval(0.35))
            window.setContentSize(host.fittingSize)
        }
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds)
        else { throw CocoaError(.fileWriteUnknown) }
        host.cacheDisplay(in: host.bounds, to: bitmap)
        try write(bitmap, to: url)
    }

    private static func renderSettingsWindow(_ controller: DisplayController, to url: URL, dark: Bool) throws {
        let settings = SettingsWindow.staged(controller, pane: .general)
        let window = settings.window
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
        window.orderBack(nil)
        defer { window.orderOut(nil) }
        for pane in [SettingsPane.keyboard, .displays] {
            RunLoop.main.run(until: Date().addingTimeInterval(0.4))
            settings.select(pane)
        }
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        guard let frame = window.contentView?.superview,
              let bitmap = frame.bitmapImageRepForCachingDisplay(in: frame.bounds) else { throw CocoaError(.fileWriteUnknown) }
        frame.cacheDisplay(in: frame.bounds, to: bitmap)
        try write(bitmap, to: url)
    }

    private static func write(_ bitmap: NSBitmapImageRep, to url: URL) throws {
        guard let png = bitmap.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try png.write(to: url)
    }
}
