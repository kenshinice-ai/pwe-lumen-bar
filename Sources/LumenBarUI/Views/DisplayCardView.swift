import LumenBarCore
import SwiftUI

struct DisplayCardView: View {
    let card: DisplayCard
    @EnvironmentObject private var controller: DisplayController

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            titleRow
            if let note = controller.notes[card.info.persistentKey] {
                // A result that belongs to this display is said here, on it,
                // not in the status line at the foot of the panel.
                Label(note, systemImage: "info.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            quickActions
            if card.canControlBrightness {
                brightnessRow
            } else {
                unavailableRow(icon: "sun.max.fill", label: L10n.t("亮度", "Brightness"),
                               reason: card.info.connection.ddcExplanation)
            }
            if let contrast = card.contrast { contrastRow(contrast) }
            warmthRow
            if card.canControlVolume {
                volumeRow
                if !card.isActiveOutput, let output = card.systemOutputName {
                    outputElsewhereNote(output)
                }
            }
            resolutionRow
            sharpness
            // A display that cannot turn has no row: there is nothing to do about it.
            if card.rotationSupported { rotationRow }
        }
        .padding(13)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 13))
    }

    // MARK: - Header

    private var titleRow: some View {
        HStack(spacing: 8) {
            Image(systemName: card.info.isBuiltin ? "laptopcomputer" : "display")
                .foregroundStyle(.tint)
                .frame(width: SliderRow.iconWidth)
            // The resolution is not repeated here: its own row is a few lines down.
            HStack(spacing: 5) {
                Text(card.info.name)
                    .font(.callout.weight(.semibold))
                    .lineLimit(1)
                    .layoutPriority(1)
                    .help(card.info.name)
                if card.info.isMain {
                    badge(L10n.t("主屏", "Main"))
                        .help(L10n.t("菜单栏和 Dock 在这块屏上",
                                     "The menu bar and Dock live on this display"))
                }
                if card.info.isMirrored {
                    // Say which display it shows: "Mirrored" alone leaves
                    // the reader to work out the other half of the relationship.
                    let source = controller.mirrorSourceName(of: card)
                    badge(source.map { L10n.t("镜像 \($0)", "Mirroring \($0)") }
                          ?? L10n.t("镜像", "Mirrored"))
                        .help(L10n.t("正在显示另一块屏的画面",
                                     "Showing another display's picture"))
                }
                if card.isAsleep { badge(L10n.t("已熄屏", "Off")) }
                if card.isProtected {
                    badge(L10n.t("已锁定", "Locked"))
                        .help(L10n.t("外部对分辨率或方向的改动会被自动还原",
                                     "Outside changes to resolution or orientation are reverted"))
                }
                // The icon already tells a wired monitor from the built-in panel. Only a
                // connection that limits what the card can do is worth a word.
                if !card.info.connection.isPhysical {
                    badge(card.info.connection.label)
                        .help(card.info.connection.ddcExplanation)
                }
            }
            Spacer(minLength: 4)
            actionsMenu
        }
    }

    /// What people come to a card for besides its sliders. Everything else is in the ⋯ menu, and
    /// nothing is in both.
    private var quickActions: some View {
        HStack(spacing: 8) {
            // Feedback on the press, not after the display has finished leaving:
            // a reconfiguration takes a moment, and a button that does nothing
            // visible for that moment invites a second press.
            let leaving = controller.turningOff.contains(card.info.persistentKey)
            quickButton(icon: card.isAsleep ? "power" : "moon.fill",
                        title: leaving ? L10n.t("正在熄灭…", "Turning off…")
                            : card.isAsleep ? L10n.t("点亮", "Turn on") : L10n.t("熄屏", "Turn off"),
                        help: card.isAsleep
                            ? L10n.t("重新点亮这块屏", "Bring this display back")
                            : L10n.t("把这块屏移出桌面，画面熄灭，随时可以点亮回来，其余屏幕不受影响。\(shortcutHint(.sleepDisplay))",
                                     "Takes this display off the desktop so it goes dark — always reversible, and the others are untouched. \(shortcutHint(.sleepDisplay))"),
                        tint: card.isAsleep ? .green : nil) {
                controller.toggleSleep(card)
            }
            .disabled(leaving)

            if !card.info.isMain {
                quickButton(icon: "menubar.rectangle",
                            title: L10n.t("设为主屏", "Make main"),
                            help: L10n.t("把菜单栏和 Dock 移到这块屏",
                                         "Move the menu bar and Dock to this display")) {
                    controller.setAsMain(card)
                }
            }

            quickButton(icon: "camera.fill",
                        title: L10n.t("截图", "Capture"),
                        help: L10n.t("截取这块屏并存到桌面。\(shortcutHint(.capture))",
                                     "Capture this display to the desktop. \(shortcutHint(.capture))")) {
                controller.captureToFile(card)
            }
            Spacer(minLength: 0)
        }
        .padding(.leading, SliderRow.iconWidth + SliderRow.gap)
    }

    private func quickButton(icon: String, title: String, help: String,
                             tint: Color? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.caption)
                .labelStyle(.titleAndIcon)
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .tint(tint)
        .help(help)
    }

    /// Pointless with one screen, or when this one has no brightness to copy.
    private var canMatchBrightness: Bool {
        card.canControlBrightness
            && controller.cards.filter(\.canControlBrightness).count > 1
    }

    /// Only advertise a key combination when it is actually registered.
    /// Promising ⌃⌥S while global shortcuts are switched off sends the user
    /// hunting for a bug that is really a preference.
    private func shortcutHint(_ action: HotKeyCenter.Action) -> String {
        let combination = action.shortcutLabel
        return controller.shortcutsEnabled
            ? L10n.t("快捷键 \(combination)", "Shortcut \(combination)")
            : L10n.t("在设置里打开全局快捷键后可用 \(combination)",
                     "Turn global shortcuts on in Settings to use \(combination)")
    }

    private func badge(_ text: String) -> some View {
        Text(text)
            .font(.caption2)
            // A badge that wraps is worse than one that is slightly too wide:
            // two lines of badge push the whole row apart.
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(.tint.opacity(0.18), in: Capsule())
    }

    /// Grouped by what it is about: this display's light, where it sits and what it shows, the app's
    /// view of it, and last, apart from the rest, the one thing software cannot undo.
    private var actionsMenu: some View {
        Menu {
            if canMatchBrightness {
                Button(L10n.t("其他屏都调到这个亮度（\(Int(card.brightness * 100))%）",
                              "Match the others to this one (\(Int(card.brightness * 100))%)")) {
                    controller.matchBrightnessToAll(from: card)
                }
            }
            if !card.info.isBuiltin && card.canControlBrightness {
                Toggle(card.followsBuiltIn && !controller.builtInIsLit
                       ? L10n.t("跟随内建屏亮度（内建屏没亮着，暂不跟随）", "Follow the built-in display's brightness (it is off, so not now)")
                       : L10n.t("跟随内建屏亮度", "Follow the built-in display's brightness"),
                       isOn: Binding(get: { card.followsBuiltIn }, set: { _ in controller.toggleFollowBuiltIn(card) }))
            }

            Divider()

            if controller.cards.count > 1 {
                if card.info.isMirrored {
                    Button(L10n.t("停止镜像", "Stop mirroring")) { controller.toggleMirror(card) }
                } else if !card.info.isMain {
                    Button(L10n.t("镜像主屏", "Mirror the main display")) { controller.toggleMirror(card) }
                }
                if !card.info.isMain {
                    Menu(L10n.t("位置", "Position")) {
                        ForEach(ArrangementEdge.allCases) { edge in
                            Button {
                                controller.place(card, edge)
                            } label: {
                                Label(L10n.t("放到主屏\(edge.label)", "Place \(edge.preposition) the main display"),
                                      systemImage: edge.symbol)
                            }
                        }
                    }
                }
            }
            if !availableInputs.isEmpty {
                Menu(L10n.t("输入源", "Input source")) {
                    ForEach(availableInputs, id: \.self) { raw in
                        choice(InputEngine.label(forRawValue: raw), chosen: card.inputSourceRaw == raw) {
                            controller.selectInput(rawValue: raw, for: card)
                        }
                    }
                }
            }
            Menu(L10n.t("颜色配置文件", "Colour profile")) {
                ForEach(controller.colorProfiles) { profile in
                    choice(profile.name, chosen: profile.name == card.colorProfileName) {
                        controller.applyColorProfile(profile, to: card)
                    }
                }
                Divider()
                Button(L10n.t("恢复出厂配置", "Reset to factory profile")) {
                    controller.resetColorProfile(card)
                }
            }
            Button(L10n.t("截图到剪贴板", "Capture to the clipboard")) { controller.captureToClipboard(card) }

            Divider()

            Toggle(L10n.t("锁定分辨率和方向", "Lock resolution and orientation"),
                   isOn: Binding(get: { card.isProtected }, set: { _ in controller.toggleProtection(card) }))
            Button(L10n.t("重命名…", "Rename…")) { controller.renameDisplay(card) }
            if !card.info.isBuiltin {
                if card.hasHiDPIOverride {
                    Button(L10n.t("移除强制 HiDPI…", "Stop forcing HiDPI…")) { controller.removeHiDPIOverride(card) }
                } else {
                    Button(L10n.t("强制开启 HiDPI…（需重启）", "Force HiDPI on… (needs a restart)")) { controller.forceHiDPI(card) }
                }
            }
            if card.ddcChannelCount > 1 {
                Menu(L10n.t("DDC 通道", "DDC channel")) {
                    choice(automaticChannelLabel, chosen: !card.ddcChannelIsManual) { controller.setDDCChannel(nil, for: card) }
                    Divider()
                    ForEach(0 ..< card.ddcChannelCount, id: \.self) { channel in
                        choice(L10n.t("通道 \(channel)", "Channel \(channel)"),
                               chosen: card.ddcChannelIsManual && card.ddcChannel == channel) {
                            controller.setDDCChannel(channel, for: card)
                        }
                    }
                }
            }
            // Channels, modes and everything else read off the display are in this window.
            Button(L10n.t("显示器详情…", "Display details…")) { controller.showDetails(card) }

            if card.hasDDC {
                Divider()
                Button(L10n.t("给显示器断电（可能要按它的电源键才能恢复）",
                              "Cut monitor power (may need its physical button to return)")) {
                    controller.turnOffBacklight(card)
                }
            }
        } label: {
            Image(systemName: "ellipsis.circle")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(L10n.t("这块屏的更多操作", "More actions for this display"))
        .accessibilityLabel(L10n.t("\(card.info.name) 的更多操作", "More actions for \(card.info.name)"))
    }

    /// One of several, with the menu's own checkmark. Choosing the chosen one does nothing.
    private func choice(_ title: String, chosen: Bool, _ pick: @escaping () -> Void) -> some View {
        Toggle(title, isOn: Binding(get: { chosen }, set: { _ in if !chosen { pick() } }))
    }

    private var automaticChannelLabel: String {
        guard !card.ddcChannelIsManual, let channel = card.ddcChannel else { return L10n.t("自动", "Automatic") }
        return L10n.t("自动（现在是通道 \(channel)）", "Automatic (now channel \(channel))")
    }

    // MARK: - Sliders

    private var brightnessRow: some View {
        VStack(alignment: .leading, spacing: 3) {
            SliderRow(
                icon: "sun.max.fill",
                label: L10n.t("亮度", "Brightness"),
                name: L10n.t("\(card.info.name) 的亮度", "Brightness of \(card.info.name)"),
                value: Binding(get: { card.brightness },
                               set: { controller.setBrightness($0, for: card) }),
                help: card.brightnessChannel.explanation)

            // Software dimming is not real brightness, and pretending otherwise
            // is the kind of thing that makes people think the app is broken.
            if card.brightnessChannel == .gamma {
                note(L10n.t("软件调光：背光不变，只是画面变暗",
                            "Software dimming: the backlight is unchanged, only the picture darkens"))
            }
        }
    }

    private func contrastRow(_ contrast: Double) -> some View {
        SliderRow(
            icon: "circle.lefthalf.filled",
            label: L10n.t("对比度", "Contrast"),
            name: L10n.t("\(card.info.name) 的对比度", "Contrast of \(card.info.name)"),
            value: Binding(get: { contrast },
                           set: { controller.setContrast($0, for: card) }),
            help: L10n.t("通过 DDC/CI 调节显示器对比度。",
                         "Adjusts the monitor's contrast over DDC/CI."))
    }

    /// Colour temperature works on any display, wired or not — it is a gamma
    /// curve, not a hardware control.
    private var warmthRow: some View {
        SliderRow(
            icon: "thermometer.sun.fill",
            label: L10n.t("色温", "Warmth"),
            name: L10n.t("\(card.info.name) 的色温", "Colour temperature of \(card.info.name)"),
            value: Binding(get: { card.warmth },
                           set: { controller.setWarmth($0, for: card) }),
            help: L10n.t("向右更暖（减少蓝光）。系统的 Night Shift 是全局的，这里是单块屏的调整；两者会叠加。",
                         "Right is warmer (less blue). Night Shift is system-wide; this is per display, and the two stack."))
    }

    private var volumeRow: some View {
        SliderRow(
            icon: card.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill",
            label: L10n.t("音量", "Volume"),
            name: L10n.t("\(card.info.name) 的音量", "Volume of \(card.info.name)"),
            value: Binding(get: { card.isMuted ? 0 : card.volume },
                           set: { controller.setVolume($0, for: card) }),
            help: card.audioDeviceName.map { "\($0). \(card.volumeChannel.explanation)" } ?? card.volumeChannel.explanation,
            iconHelp: card.isMuted ? L10n.t("取消静音", "Unmute") : L10n.t("静音", "Mute"),
            onIconTap: { controller.toggleMute(card) })
    }

    /// A line under a row, in line with its control.
    private func note(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.leading, SliderRow.controlInset)
    }

    /// The slider above moves this monitor's own speakers — which are silent
    /// when macOS is playing through something else. Saying so is the whole
    /// point: a volume control that changes nothing you can hear is worse than
    /// no volume control at all.
    private func outputElsewhereNote(_ output: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: card.systemOutputKind == "AirPlay"
                  ? "airplayaudio"
                  : (card.systemOutputKind == L10n.t("蓝牙", "Bluetooth") ? "wave.3.right" : "hifispeaker"))
                .imageScale(.small)
            Text(L10n.t("当前输出：\(output)", "Now playing on \(output)"))
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.leading, SliderRow.controlInset)
        .help(L10n.t("系统声音正走 \(output)，所以这条滑块调的是这台显示器自己的扬声器，你现在听不到它。音量键也会交还 macOS，去调真正在发声的设备。",
                     "System audio is going to \(output), so the slider above moves this display's own speakers, which you cannot hear right now. The volume keys are handed back to macOS too, so they move whatever is actually playing."))
    }

    private func unavailableRow(icon: String, label: String, reason: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: SliderRow.gap) {
            RowLabel(icon: icon, text: label)
            Text(reason)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }

    // MARK: - Resolution

    private var resolutionRow: some View {
        HStack(spacing: SliderRow.gap) {
            RowLabel(icon: "aspectratio", text: L10n.t("分辨率", "Resolution"))

            Menu {
                // Only the sharp ones up front. A 1x mode on a Retina panel is
                // a downgrade nobody picks by accident, so it moves out of the way.
                ForEach(shortList) { mode in
                    modeButton(mode)
                }
                Divider()
                Menu(L10n.t("全部模式（\(card.allModes.count)）",
                            "All modes (\(card.allModes.count))")) {
                    let hidpi = card.allModes.filter(\.isHiDPI)
                    let standard = card.allModes.filter { !$0.isHiDPI }
                    if !hidpi.isEmpty {
                        Section(L10n.t("HiDPI · 清晰", "HiDPI · sharp")) {
                            ForEach(hidpi) { modeButton($0, detailed: true) }
                        }
                    }
                    if !standard.isEmpty {
                        Section(L10n.t("1x · 在高分屏上会发虚", "1x · soft on a dense panel")) {
                            ForEach(standard) { modeButton($0, detailed: true) }
                        }
                    }
                }
            } label: {
                Text(currentResolutionLabel)
            }
            .menuStyle(.borderlessButton)
            .help(hiDPIHelp)

            if !card.refreshOptions.isEmpty {
                Menu {
                    ForEach(card.refreshOptions) { mode in
                        choice(mode.refreshLabel, chosen: mode.id == card.currentMode?.id) {
                            controller.applyMode(mode, for: card)
                        }
                    }
                } label: {
                    Text(card.currentMode?.refreshLabel ?? "—")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help(L10n.t("刷新率", "Refresh rate"))
            } else if let rate = card.currentMode?.refreshLabel {
                Text(rate)
                    .foregroundStyle(.secondary)
                    .help(L10n.t("刷新率：这个分辨率只有这一档", "Refresh rate: the only one at this resolution"))
            }
        }
        .controlSize(.small)
    }

    /// Soft text is the thing people notice most and the app used to say least about: it was in a
    /// tooltip. Said on the card only when there is something to do about it.
    @ViewBuilder
    private var sharpness: some View {
        if let sharper = Sharpness.sharperAtTheSameSize(than: card.currentMode, among: card.allModes) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                note(L10n.t("现在是 1x，文字会发虚。同样大小有清晰的一档。",
                            "This is 1x, so text looks soft. The same size exists as a sharp mode."))
                Spacer(minLength: 4)
                Button(L10n.t("切到清晰", "Make sharp")) { controller.applyMode(sharper, for: card) }
                    .controlSize(.small)
            }
        } else if card.isLoaded, card.hasHiDPIOverride, !card.allModes.contains(where: \.isHiDPI) {
            note(L10n.t("已强制开启 HiDPI，重启这台 Mac 后，这里会多出清晰的档位。",
                        "HiDPI is forced on. Restart this Mac and the sharp modes appear here."))
        }
    }

    /// What the monitor says it accepts; empty when it says nothing.
    private var availableInputs: [UInt16] {
        if let listed = card.ddcCapabilities?.inputSources, !listed.isEmpty {
            return listed.map(UInt16.init)
        }
        return card.hasDDC ? InputSource.allCases.map(\.rawValue) : []
    }

    /// HiDPI entries, or the plain list when the display offers no HiDPI at all.
    private var shortList: [DisplayMode] {
        card.hidpiModes.isEmpty ? card.recommendedModes : card.hidpiModes
    }

    private func modeButton(_ mode: DisplayMode, detailed: Bool = false) -> some View {
        choice(detailed ? mode.describe() : mode.pointsLabel + (mode.isHiDPI ? "  ·  HiDPI" : "  ·  1x"),
               chosen: mode.id == card.currentMode?.id) { controller.applyMode(mode, for: card) }
    }

    private var currentResolutionLabel: String {
        guard let mode = card.currentMode else { return L10n.t("未知", "Unknown") }
        return mode.pointsLabel + (mode.isHiDPI ? "  HiDPI" : "  1x")
    }

    private var hiDPIHelp: String {
        let base = L10n.t(
            "HiDPI 以 2 倍像素渲染再输出，文字锐利；1x 按标注尺寸直接渲染，在高分屏上会发虚。切换后有 15 秒确认，不确认自动还原。",
            "HiDPI renders at 2× and downsamples, keeping text sharp. 1x renders at the labelled size and looks soft on a dense panel. Every switch has a 15-second confirmation and reverts itself if you do nothing.")
        guard card.isLoaded, !card.allModes.contains(where: \.isHiDPI) else { return base }
        return base + "\n\n" + L10n.t(
            "这块屏没有报告任何 HiDPI 模式。",
            "This display reports no HiDPI modes at all.")
    }

    // MARK: - Rotation

    private var rotationRow: some View {
        HStack(spacing: SliderRow.gap) {
            RowLabel(icon: "rotate.right", text: L10n.t("方向", "Orientation"))
            Picker(L10n.t("\(card.info.name) 的方向", "Orientation of \(card.info.name)"), selection: Binding(
                get: { card.info.rotation },
                set: { controller.rotate(card, to: $0) })) {
                    ForEach(Rotation.allCases) { rotation in
                        Text(rotation.label).tag(rotation)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.small)
                .help(L10n.t("旋转后有 15 秒确认，不确认自动转回来",
                             "A rotation has 15 seconds to be confirmed, and turns back on its own if you do nothing"))
        }
    }
}

/// What a row is about: an icon and a word, so every control on a card starts at the same place.
struct RowLabel: View {
    let icon: String
    let text: String
    var iconHelp: String?
    var onIconTap: (() -> Void)?

    var body: some View {
        HStack(spacing: SliderRow.gap) {
            Group {
                if let onIconTap {
                    Button(action: onIconTap) { Image(systemName: icon) }
                        .buttonStyle(.borderless)
                        .help(iconHelp ?? "")
                        .accessibilityLabel(iconHelp ?? "")
                } else {
                    Image(systemName: icon).accessibilityHidden(true)
                }
            }
            .frame(width: SliderRow.iconWidth)
            .foregroundStyle(.secondary)
            Text(text)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(width: SliderRow.labelWidth, alignment: .leading)
        }
    }
}

/// Icon, name, slider, value. How the value is set (DDC, the system, software) is in the tooltip
/// and in the display's details, not in a column of its own.
struct SliderRow: View {
    static let iconWidth: CGFloat = 18
    static let gap: CGFloat = 8
    /// Wide enough for the longest label in each language on one line.
    @MainActor static var labelWidth: CGFloat { L10n.isChinese ? 36 : 62 }
    @MainActor static var controlInset: CGFloat { iconWidth + gap + labelWidth + gap }

    let icon: String
    let label: String
    /// What the slider sets, for VoiceOver: the label alone does not say on which display.
    let name: String
    @Binding var value: Double
    var help: String = ""
    var iconHelp: String?
    var onIconTap: (() -> Void)?

    var body: some View {
        HStack(spacing: Self.gap) {
            RowLabel(icon: icon, text: label, iconHelp: iconHelp, onIconTap: onIconTap)
            Slider(value: $value, in: 0 ... 1)
                .controlSize(.small)
                .accessibilityLabel(name)
            Text("\(Int((value * 100).rounded()))%")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 34, alignment: .trailing)
        }
        .help(help)
    }
}
