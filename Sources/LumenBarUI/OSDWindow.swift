import AppKit
import LumenBarCore
import SwiftUI

/// The heads-up display shown while a level is being changed.
///
/// macOS shows its own HUD for the built-in panel, but nothing at all when an
/// external display's brightness moves over DDC — which makes a working control
/// feel broken. This fills that gap, and appears on the display being adjusted
/// rather than always on the main one.
@MainActor
final class OSDWindow {
    static let shared = OSDWindow()

    private var panel: NSPanel?
    private var hideWorkItem: DispatchWorkItem?
    private let model = Model()

    final class Model: ObservableObject {
        @Published var value: Double = 0
        @Published var symbol: String = "sun.max.fill"
        @Published var caption: String = ""
        @Published var muted = false
        /// Message mode drops the level bar and just says something.
        @Published var messageOnly = false
        /// Who is talking, shown above the message.
        @Published var source: String?
    }

    private init() {}

    /// `value` is 0…1; `caption` names the display so it is obvious which one moved.
    func show(value: Double, symbol: String, caption: String,
              muted: Bool = false, on displayID: CGDirectDisplayID) {
        model.value = min(max(value, 0), 1)
        model.symbol = symbol
        model.caption = caption
        model.muted = muted
        model.messageOnly = false
        model.source = nil

        let panel = existingPanel()
        position(panel, on: displayID)
        appear(panel)
        panel.orderFrontRegardless()

        hide(after: 1.4)
    }

    /// For anything that has to reach a user who is not looking at the menu —
    /// an automation failure, most of all.
    /// `source` names what produced the message. A warning that appears out of
    /// nowhere with no attribution just makes people wonder what is wrong with
    /// their Mac — the first person shown one asked exactly that.
    func showMessage(_ text: String, symbol: String = "exclamationmark.triangle.fill", source: String? = nil,
                     on displayID: CGDirectDisplayID) {
        model.messageOnly = true
        model.symbol = symbol
        model.caption = text
        model.source = source
        model.muted = false

        let panel = existingPanel()
        position(panel, on: displayID)
        appear(panel)
        panel.orderFrontRegardless()

        hide(after: 3)
    }

    /// At once, whatever a fade had got to.
    private func appear(_ panel: NSPanel) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0
            panel.animator().alphaValue = 1
        }
    }

    /// Fades, so it leaves without a blink at the edge of what somebody is reading. A new level
    /// arriving in the middle of the fade brings it back at once.
    private func hide(after delay: TimeInterval) {
        hideWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, let panel = self.panel else { return }
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.2
                panel.animator().alphaValue = 0
            }, completionHandler: {
                MainActor.assumeIsolated {
                    if self.hideWorkItem == nil { panel.orderOut(nil) }
                }
            })
            self.hideWorkItem = nil
        }
        hideWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func existingPanel() -> NSPanel {
        if let panel { return panel }
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 280, height: 60),
                            styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        // Above full-screen apps and menus, like the system's own HUD.
        panel.level = .screenSaver
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.contentViewController = NSHostingController(rootView: OSDView(model: model))
        self.panel = panel
        return panel
    }

    /// Under the menu bar at the right of the display being adjusted, where macOS puts its own.
    private func position(_ panel: NSPanel, on displayID: CGDirectDisplayID) {
        let screen = NSScreen.screens.first {
            ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?
                .uint32Value == displayID
        } ?? NSScreen.main
        guard let area = screen?.visibleFrame, let content = panel.contentView else { return }
        content.layoutSubtreeIfNeeded()
        let size = content.fittingSize
        panel.setFrame(NSRect(x: area.maxX - size.width - 12, y: area.maxY - size.height - 10,
                              width: size.width, height: size.height),
                       display: true)
    }
}

extension OSDWindow {
    /// For `Shots`.
    static func preview(message: Bool) -> AnyView {
        let model = Model()
        model.symbol = message ? "exclamationmark.triangle.fill" : "sun.max.fill"
        model.caption = message ? L10n.t("没有叫「书房」的场景", "There is no preset called “Study”") : "Philips 27B1U3900"
        model.value = 0.55
        model.messageOnly = message
        model.source = message ? "PWE Lumen Bar" : nil
        return AnyView(OSDView(model: model).padding(12))
    }
}

/// A small bar, not a square in the middle of the picture: somebody turning the brightness down is
/// looking at the screen, not at this.
private struct OSDView: View {
    @ObservedObject var model: OSDWindow.Model

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: model.muted ? "speaker.slash.fill" : model.symbol)
                .font(.system(size: 17, weight: .medium))
                .frame(width: 24)
            if model.messageOnly {
                VStack(alignment: .leading, spacing: 2) {
                    if let source = model.source {
                        Text(source)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    Text(model.caption)
                        .font(.callout)
                        .lineLimit(4)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                VStack(alignment: .leading, spacing: 7) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        // Two lines, because a volume level may need to name both the display it
                        // moved and the device you are actually hearing.
                        Text(model.caption)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        Text("\(Int((model.value * 100).rounded()))%")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    .font(.callout)
                    GeometryReader { space in
                        Capsule().fill(.quaternary)
                            .overlay(alignment: .leading) {
                                Capsule().fill(.primary)
                                    .frame(width: max(5, space.size.width * (model.muted ? 0 : model.value)))
                                    .opacity(model.muted || model.value <= 0 ? 0 : 1)
                            }
                    }
                    .frame(height: 5)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .frame(width: model.messageOnly ? 320 : 280, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.primary.opacity(0.1), lineWidth: 0.5))
    }
}
