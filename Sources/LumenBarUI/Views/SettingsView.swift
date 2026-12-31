import AppKit
import Carbon.HIToolbox
import LumenBarCore
import SwiftUI

// The settings window: four panes, each short enough to be read without scrolling.
//
// It used to be one page of seven sections, with every explanation a row of its own and five
// switches that were also in the panel's ⋯ menu. The rule now: the panel is for doing things to
// displays, this window is for how the app behaves, and nothing is in both. An explanation is one
// line under its switch; the guide has the long version.

enum SettingsPane: String, CaseIterable {
    case general, displays, keyboard, about

    var title: String {
        switch self {
        case .general: return L10n.t("通用", "General")
        case .displays: return L10n.t("显示器", "Displays")
        case .keyboard: return L10n.t("键盘", "Keyboard")
        case .about: return L10n.t("关于", "About")
        }
    }

    var symbol: String {
        switch self {
        case .general: return "gearshape"
        case .displays: return "display.2"
        case .keyboard: return "keyboard"
        case .about: return "info.circle"
        }
    }

    @MainActor @ViewBuilder func view(_ controller: DisplayController) -> some View {
        switch self {
        case .general: GeneralPane(controller: controller)
        case .displays: DisplaysPane(controller: controller)
        case .keyboard: KeyboardPane(controller: controller)
        case .about: AboutPane()
        }
    }
}

/// The frame every pane shares: one width, and exactly as tall as what is in it.
private struct Pane<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        Form { content }
            .formStyle(.grouped)
            .scrollDisabled(true)
            .frame(width: 500)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Something that is switched on and not working, said where it was switched on, with the button
/// that leads to the fix.
private struct NeedsAttention: View {
    let text: String
    let button: String
    let action: () -> Void
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Label(text, systemImage: "exclamationmark.triangle.fill")
                .font(.callout)
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Button(button, action: action)
        }
    }
}

// MARK: - General

private struct GeneralPane: View {
    @ObservedObject var controller: DisplayController
    @ObservedObject private var updater = Updater.shared

    var body: some View {
        Pane {
            Section {
                // Bound straight to the stored preference. A local @State copy could survive a
                // window rebuild holding a stale value and then write it back, which is how the
                // interface once silently went from Chinese back to the system language.
                Picker(L10n.t("语言", "Language"), selection: Binding(
                    get: { L10n.transientOverride ?? L10n.override },
                    set: { controller.setLanguage($0) })) {
                    ForEach(Language.allCases, id: \.self) { option in
                        Text(option.displayName).tag(option)
                    }
                }
                Toggle(L10n.t("开机时启动", "Launch at login"),
                       isOn: Binding(get: { controller.loginItem != .off },
                                     set: { controller.setLaunchesAtLogin($0) }))
                if controller.loginItem == .needsApproval {
                    NeedsAttention(text: L10n.t("系统设置里关着，还不会自动启动。", "It is off in System Settings, so it will not start by itself yet."),
                                   button: L10n.t("打开「登录项」…", "Open Login Items…"),
                                   action: LoginItem.openSystemSettings)
                }
            }

            // Off until it is turned on. What leaves the machine is said here and not behind a
            // link: this app reads EDIDs and panel serials to do its job.
            Section {
                Toggle(isOn: Binding(get: { updater.automaticallyChecks },
                                     set: { updater.automaticallyChecks = $0 })) {
                    Text(L10n.t("自动更新", "Update automatically"))
                    Text(L10n.t("每天查一次。有新版本就下载，在你退出时安装；只装带 PWE 签名的版本。",
                                "Checks once a day. A new version downloads by itself and installs when you quit, and only if it carries PWE's signature."))
                }
                .disabled(!Updater.isBuilt)

                LabeledContent {
                    if updater.pending != nil {
                        Button(L10n.t("安装…", "Install…")) { updater.checkNow() }
                            .buttonStyle(.borderedProminent)
                    } else {
                        Button(L10n.t("检查更新…", "Check for Updates…")) { updater.checkNow() }
                            .disabled(!Updater.isBuilt)
                    }
                } label: {
                    if let version = updater.pending {
                        Text(L10n.t("新版本 \(version)", "Version \(version) is available"))
                    } else {
                        Text(L10n.t("版本 \(Brand.version)", "Version \(Brand.version)"))
                    }
                }
            } footer: {
                Text(Updater.isBuilt
                     ? L10n.t("检查时只发送 App 的名字、版本号和系统语言，不发送显示器信息或设置。",
                              "A check sends the app's name and version and the system language. No display details, no settings.")
                     : L10n.t("这一份是从源代码构建的，不带更新功能。新版本在 pwestudio.site/lumen。",
                              "This copy was built from source and has no updater. New versions are at pwestudio.site/lumen."))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

// MARK: - Displays

private struct DisplaysPane: View {
    @ObservedObject var controller: DisplayController

    var body: some View {
        Pane {
            Section {
                Toggle(isOn: Binding(get: { controller.rememberEnabled },
                                     set: { controller.setRememberEnabled($0) })) {
                    Text(L10n.t("记住每块屏的设置", "Remember each display's settings"))
                    Text(L10n.t("重新接上或打开本应用时，恢复亮度、对比度、色温、分辨率和方向。外接屏重新接上时还恢复音量。",
                                "Restores brightness, contrast, warmth, resolution and orientation after a reconnect and when the app opens. An external display also gets its volume back after a reconnect."))
                }
                Toggle(isOn: Binding(get: { controller.autoDisconnectBuiltIn },
                                     set: { controller.setAutoDisconnectBuiltIn($0) })) {
                    Text(L10n.t("接外接屏时收起内建屏", "Put the built-in panel away when an external display connects"))
                    Text(L10n.t("不用合盖。拔掉外接屏，它就亮回来。本应用运行时才有效。",
                                "The lid can stay open. The panel comes back when the external display leaves. Works while the app is running."))
                }
            }

            Section(L10n.t("文字清晰度", "Sharp text")) {
                HiDPIExplainer()
                ForEach(controller.hidpiOverrides) { override in
                    LabeledContent {
                        Button(L10n.t("移除…", "Remove…")) { controller.removeHiDPIOverride(override) }
                    } label: {
                        Text(override.displayName)
                        Text(L10n.t("已强制开启 HiDPI。显示器不接着也能移除，要管理员密码，重启后生效。卸载本应用前请先移除。",
                                    "HiDPI is forced on. It can be removed without the monitor attached; needs an administrator password and a restart. Remove it before uninstalling this app."))
                    }
                }
            }
        }
        .onAppear { controller.refreshHiDPIOverrides() }
    }
}

// MARK: - Keyboard

private struct KeyboardPane: View {
    @ObservedObject var controller: DisplayController
    @State private var recording: HotKeyCenter.Action?
    @State private var bindingLabels: [UInt32: String] = [:]
    @State private var monitor: Any?
    @State private var conflictWarning: String?

    var body: some View {
        Pane {
            Section {
                Toggle(isOn: Binding(get: { controller.mediaKeysEnabled },
                                     set: { controller.applyMediaKeySetting($0) })) {
                    Text(L10n.t("用键盘的亮度键和音量键控制外接屏", "Use the brightness and volume keys on external displays"))
                    Text(L10n.t("亮度键跟着光标走，音量键跟着正在发声的设备走。轮不到外接屏时，按键照旧归 macOS。需要「辅助功能」权限。",
                                "Brightness follows the pointer; volume follows whatever is playing. When that is not an external display, the keys are left to macOS. Needs Accessibility permission."))
                }
                if let note = controller.mediaKeysNote {
                    NeedsAttention(text: note, button: L10n.t("打开「辅助功能」…", "Open Accessibility…"),
                                   action: controller.openAccessibilitySettings)
                }
            }

            Section {
                Toggle(isOn: Binding(get: { controller.shortcutsEnabled },
                                     set: { controller.applyShortcutSetting($0) })) {
                    Text(L10n.t("全局快捷键", "Global shortcuts"))
                    Text(L10n.t("作用于光标所在的那块屏。点右边的按键可以改。",
                                "Act on the display under the pointer. Click a combination to change it."))
                }
                ForEach(HotKeyCenter.Action.allCases, id: \.self) { action in
                    LabeledContent(action.describe) {
                        Button {
                            recording == action ? stopRecording() : beginRecording(action)
                        } label: {
                            Text(recording == action
                                 ? L10n.t("按下组合键…", "Press keys…")
                                 : (bindingLabels[action.rawValue] ?? action.shortcutLabel))
                                .monospacedDigit()
                                .frame(minWidth: 84)
                        }
                        .accessibilityLabel(L10n.t("\(action.describe)，现在是 \(action.shortcutLabel)，点按修改",
                                                   "\(action.describe), now \(action.shortcutLabel), press to change"))
                    }
                    .disabled(!controller.shortcutsEnabled)
                }
                if let conflictWarning {
                    Label(conflictWarning, systemImage: "exclamationmark.triangle.fill")
                        .font(.callout)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } footer: {
                // Only when there is something to put back.
                if HotKeyCenter.Action.allCases.contains(where: { $0.binding != $0.defaultBinding }) {
                    HStack {
                        Spacer()
                        Button(L10n.t("恢复默认快捷键", "Restore Defaults")) {
                            for action in HotKeyCenter.Action.allCases { HotKeyCenter.shared.rebind(action, to: nil) }
                            refreshLabels()
                            conflictWarning = nil
                        }
                        .disabled(!controller.shortcutsEnabled)
                    }
                }
            }
        }
        .onAppear(perform: refreshLabels)
        .onDisappear { if recording != nil { stopRecording() } }
    }

    // MARK: - Recording

    private func refreshLabels() {
        var labels: [UInt32: String] = [:]
        for action in HotKeyCenter.Action.allCases {
            labels[action.rawValue] = action.shortcutLabel
        }
        bindingLabels = labels
    }

    /// Captures the next key press. A bare key would swallow ordinary typing
    /// system-wide, so at least one of ⌃ ⌥ ⌘ is required.
    private func beginRecording(_ action: HotKeyCenter.Action) {
        stopRecording()
        recording = action
        conflictWarning = nil
        HotKeyCenter.shared.suspend()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == UInt16(kVK_Escape) {
                stopRecording()
                return nil
            }
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            guard flags.contains(.control) || flags.contains(.option) || flags.contains(.command) else {
                conflictWarning = L10n.t("请至少带一个 ⌃ ⌥ ⌘ 修饰键。",
                                         "Use at least one of ⌃ ⌥ ⌘.")
                return nil
            }
            let binding = KeyBinding(keyCode: UInt32(event.keyCode),
                                     modifiers: carbonModifiers(flags),
                                     label: describe(event, flags: flags))
            // Back on first, so the new combination is tried out for real.
            stopRecording()
            switch HotKeyCenter.shared.rebind(action, to: binding) {
            case .ok: break
            case .usedBy(let other):
                conflictWarning = L10n.t("\(binding.label) 已经给「\(other.describe)」用了，换一个。",
                                         "\(binding.label) is already “\(other.describe)”. Try a different one.")
            case .taken:
                conflictWarning = L10n.t("\(binding.label) 被别的程序占用了，没有改。换一个试试。",
                                         "Another app already owns \(binding.label), so nothing was changed. Try a different one.")
            }
            refreshLabels()
            return nil
        }
    }

    private func stopRecording() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        recording = nil
        HotKeyCenter.shared.resume()
    }

    private func carbonModifiers(_ flags: NSEvent.ModifierFlags) -> UInt32 {
        var value: UInt32 = 0
        if flags.contains(.command) { value |= UInt32(cmdKey) }
        if flags.contains(.option) { value |= UInt32(optionKey) }
        if flags.contains(.control) { value |= UInt32(controlKey) }
        if flags.contains(.shift) { value |= UInt32(shiftKey) }
        return value
    }

    private func describe(_ event: NSEvent, flags: NSEvent.ModifierFlags) -> String {
        var label = ""
        if flags.contains(.control) { label += "⌃" }
        if flags.contains(.option) { label += "⌥" }
        if flags.contains(.shift) { label += "⇧" }
        if flags.contains(.command) { label += "⌘" }
        return label + keyName(for: event)
    }

    private func keyName(for event: NSEvent) -> String {
        switch Int(event.keyCode) {
        case kVK_LeftArrow: return "←"
        case kVK_RightArrow: return "→"
        case kVK_UpArrow: return "↑"
        case kVK_DownArrow: return "↓"
        case kVK_Space: return "Space"
        case kVK_Return: return "↩"
        case kVK_Tab: return "⇥"
        case kVK_Delete: return "⌫"
        default:
            return event.charactersIgnoringModifiers?.uppercased() ?? "?"
        }
    }
}

// MARK: - About

private struct AboutPane: View {
    @State private var checks: [Platform.Check] = []
    @State private var copied = false

    var body: some View {
        Pane {
            Section {
                HStack(spacing: 14) {
                    WingMark(height: 34)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: "PWE Lumen Bar").font(.title3.weight(.semibold))
                        Text(L10n.t("版本 \(Brand.version) · 免费，开源（MIT 协议）", "Version \(Brand.version) · Free and open source (MIT)"))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(.vertical, 6)
                HStack(spacing: 18) {
                    Link(L10n.t("使用指南", "Guide"), destination: Brand.guide)
                    Link(L10n.t("源代码", "Source code"), destination: Brand.sourceCode)
                    Link(L10n.t("支持 PWE…", "Support PWE…"), destination: Brand.support)
                    Spacer()
                }
            }

            // PWE Lumen Bar stands on private interfaces that Apple can rename between releases.
            // Rather than claim a version range and hope, it checks them and says what it found.
            Section {
                LabeledContent(L10n.t("运行环境", "Running on"), value: "macOS \(Platform.osVersionString) · \(Platform.chipName)")
                LabeledContent(L10n.t("接口自检", "Interface self-check")) {
                    if checks.isEmpty {
                        ProgressView().controlSize(.small)
                    } else if failures.isEmpty {
                        Label(L10n.t("\(checks.count) 项全部可用", "All \(checks.count) available"), systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.secondary)
                    } else {
                        Label(L10n.t("\(failures.count) 项不可用", "\(failures.count) unavailable"), systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    }
                }
                ForEach(failures, id: \.name) { check in
                    Text(verbatim: "\(check.name): \(check.detail)")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                LabeledContent {
                    Button(copied ? L10n.t("已拷贝", "Copied") : L10n.t("拷贝", "Copy")) {
                        Diagnostics.copy { copied = true }
                    }
                } label: {
                    Text(L10n.t("诊断信息", "Diagnostics"))
                    Text(L10n.t("报告问题时贴上它：自检结果、每块屏的型号和最近的日志，不含序列号。只拷贝，不会发送。",
                                "Paste it when you report a problem: the self-check, each display's model and the recent log, without serial numbers. Copied only; nothing is sent."))
                }
            } header: {
                Text(L10n.t("这台 Mac", "This Mac"))
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    if !Platform.isSupportedOS {
                        Text(L10n.t("PWE Lumen Bar 支持 macOS \(Platform.minimumMajor) 及以上。更早的系统没有验证过，以上面的自检为准。",
                                    "PWE Lumen Bar supports macOS \(Platform.minimumMajor) and later. Earlier systems are unverified; go by the self-check above."))
                    }
                    HStack {
                        BrandSignature()
                        Spacer()
                        Text(verbatim: Brand.copyright).font(.caption2).foregroundStyle(.secondary)
                    }
                }
                .padding(.top, 8)
            }
        }
        .task {
            // Reads the mode table and looks up every symbol: not while the pane is being drawn.
            checks = await Task.detached { Platform.compatibilityReport() }.value
        }
    }

    private var failures: [Platform.Check] { checks.filter { !$0.ok } }
}


/// Why a Mac's text goes soft on an external monitor.
///
/// Most people meet this problem as "my expensive monitor looks worse than my
/// laptop" without ever learning why, so this says what macOS does and what the
/// override in each card's ⋯ menu changes, and stops there.
struct HiDPIExplainer: View {
    @State private var expanded = false

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 12) {
                paragraph(
                    L10n.t("macOS 只有 1 倍和 2 倍两种渲染方式",
                           "macOS renders at 1× or 2×, and nothing in between"),
                    L10n.t("它没有 Windows 那种任意比例缩放。要让文字锐利，macOS 得先按 2 倍渲染，再缩到显示器的实际分辨率输出 —— 这就是 Retina 屏字好看的原因。",
                           "There is no arbitrary scaling the way Windows has it. To keep text sharp, macOS renders at twice the layout size and downsamples to the panel's real resolution. That is what makes a Retina screen look the way it does."))

                paragraph(
                    L10n.t("4K 显示器恰好卡在中间",
                           "A 4K monitor lands awkwardly in the middle"),
                    L10n.t("27 吋 4K 约 163 PPI。1 倍跑 3840×2160，界面小到费眼；2 倍跑 1920×1080，界面又大得浪费屏幕。真正合适的是「看起来像 2560×1440」，但那需要显示器报告对应的 HiDPI 模式。",
                           "A 27-inch 4K panel is about 163 PPI. At 1× you get 3840×2160 and everything is too small to read comfortably; at 2× you get 1920×1080 and everything is too big. What you actually want is \u{201C}looks like 2560×1440\u{201D} — and that needs the monitor to advertise the matching HiDPI mode."))

                paragraph(
                    L10n.t("不报告，字就发虚",
                           "If it does not advertise them, text goes soft"),
                    L10n.t("很多显示器不报告这些模式。macOS 于是只能把一个非原生分辨率直接拉伸到面板上，每个像素都经过一次重采样 —— 看起来就是「字有点糊」，而显示器本身完全没有问题。",
                           "Many monitors do not report them. macOS then stretches a non-native resolution across the panel, resampling every pixel on the way. That is the slight blur people notice — and the monitor itself is fine."))

                paragraph(
                    L10n.t("强制开启 HiDPI 做了什么",
                           "What forcing HiDPI does"),
                    L10n.t("往系统的显示器覆盖文件里补上缺失的 2 倍模式。之后 macOS 会以 5120×2880 渲染、缩到 3840×2160 输出，文字锐利，界面大小也合适。需要管理员密码，重启后生效，随时可以在同一个菜单里移除。",
                           "It writes the missing 2× modes into the system's display override file. macOS then renders at 5120×2880 and outputs 3840×2160 — sharp text at a size you can actually work at. It needs an administrator password, takes effect after a restart, and can be removed again from the same menu."))

            }
            .padding(.top, 6)
        } label: {
            Label(L10n.t("为什么 Mac 接上显示器字会发虚？",
                         "Why does text go blurry when a Mac drives a monitor?"),
                  systemImage: "questionmark.circle")
                .font(.callout)
        }
    }

    private func paragraph(_ title: String, _ body: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption.weight(.semibold))
            Text(body)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
