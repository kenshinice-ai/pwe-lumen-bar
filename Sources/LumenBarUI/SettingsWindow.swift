import AppKit
import Combine
import LumenBarCore
import SwiftUI

/// The settings window: a toolbar of panes, and a window that takes the height of the one shown,
/// the way the system's own app settings do.
@MainActor
final class SettingsWindow: NSObject, NSWindowDelegate {
    private static var current: SettingsWindow?
    /// Which pane was open last, for as long as the app runs.
    private static var lastPane = 0

    static func show(_ controller: DisplayController, pane: SettingsPane? = nil) {
        let instance = current ?? SettingsWindow(controller)
        current = instance
        if let pane { instance.select(pane) }
        instance.window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// For `Shots`: the window itself, built but not shown.
    static func staged(_ controller: DisplayController, pane: SettingsPane) -> SettingsWindow {
        let settings = SettingsWindow(controller)
        settings.select(pane)
        return settings
    }

    func select(_ pane: SettingsPane) {
        tabs.selectedTabViewItemIndex = SettingsPane.allCases.firstIndex(of: pane) ?? 0
    }

    let window: NSWindow
    private let tabs = SettingsTabs()
    private let controller: DisplayController
    private var language: AnyCancellable?

    init(_ controller: DisplayController) {
        self.controller = controller
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 400),
                          styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        super.init()
        tabs.tabStyle = .toolbar
        for pane in SettingsPane.allCases {
            let host = NSHostingController(rootView: AnyView(pane.view(controller)))
            host.sizingOptions = [.preferredContentSize]
            let item = NSTabViewItem(viewController: host)
            item.image = NSImage(systemSymbolName: pane.symbol, accessibilityDescription: nil)
            tabs.addTabViewItem(item)
        }
        label()
        window.contentViewController = tabs
        window.toolbarStyle = .preference
        window.isReleasedWhenClosed = false
        window.delegate = self
        tabs.selectedTabViewItemIndex = Self.lastPane
        window.center()
        // Every label is resolved when it is drawn, so a new language needs them drawn again.
        language = controller.$languageRevision.dropFirst().receive(on: RunLoop.main).sink { [weak self] _ in
            self?.label(redraw: true)
        }
    }

    private func label(redraw: Bool = false) {
        for (item, pane) in zip(tabs.tabViewItems, SettingsPane.allCases) {
            item.label = pane.title
            if redraw, let host = item.viewController as? NSHostingController<AnyView> {
                host.rootView = AnyView(pane.view(controller).id(controller.languageRevision))
            }
        }
        window.title = tabs.tabViewItems.indices.contains(tabs.selectedTabViewItemIndex)
            ? SettingsPane.allCases[tabs.selectedTabViewItemIndex].title : ""
    }

    func windowWillClose(_ notification: Notification) {
        Self.lastPane = tabs.selectedTabViewItemIndex
        Self.current = nil
    }
}

/// Keeps the window's title and height with the pane.
private final class SettingsTabs: NSTabViewController {
    private var size: NSKeyValueObservation?

    override func tabView(_ tabView: NSTabView, didSelect tabViewItem: NSTabViewItem?) {
        super.tabView(tabView, didSelect: tabViewItem)
        guard let host = tabViewItem?.viewController else { return }
        view.window?.title = tabViewItem?.label ?? ""
        // A pane grows while it is open: a warning appears, the explanation is unfolded.
        size = host.observe(\.preferredContentSize, options: [.initial, .new]) { [weak self] host, _ in
            MainActor.assumeIsolated { self?.fit(host.preferredContentSize) }
        }
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        guard tabViewItems.indices.contains(selectedTabViewItemIndex),
              let host = tabViewItems[selectedTabViewItemIndex].viewController else { return }
        fit(host.preferredContentSize)
    }

    /// The title bar stays where it is; the bottom edge moves.
    private func fit(_ content: NSSize) {
        guard let window = view.window, content.height > 1 else { return }
        let old = window.frame
        var frame = window.frameRect(forContentRect: NSRect(origin: .zero, size: content))
        frame.origin = NSPoint(x: old.midX - frame.width / 2, y: old.maxY - frame.height)
        if let visible = (window.screen ?? NSScreen.main)?.visibleFrame {
            frame.origin.y = max(frame.origin.y, visible.minY)
        }
        guard frame != old else { return }
        window.setFrame(frame, display: true)
    }
}
