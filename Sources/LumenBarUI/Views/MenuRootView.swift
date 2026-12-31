import LumenBarCore
import SwiftUI

public struct MenuRootView: View {
    public init() {}

    @EnvironmentObject private var controller: DisplayController
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var updater = Updater.shared

    public var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            displayList
            statusBar
            Divider()
            footer
        }
        .frame(width: 400)
        // Language changes rewrite every label in the tree.
        .id(controller.languageRevision)
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 8) {
            WingMark(height: 13)
            Text("PWE Lumen Bar").font(.headline)
            if controller.isRefreshing {
                ProgressView().controlSize(.small).scaleEffect(0.6)
            }
            Spacer()
            Text(displayCountLabel)
                .font(.caption)
                .foregroundStyle(.secondary)
            Button {
                controller.redetect()
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(L10n.t("重新检测显示器", "Re-detect displays"))
            .help(L10n.t("重新检测显示器和它们支持的功能",
                         "Re-detect displays and the controls each one supports"))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private var displayCountLabel: String {
        let count = controller.cards.count
        return L10n.isChinese
            ? "\(count) 块屏"
            : (count == 1 ? "1 display" : "\(count) displays")
    }

    // MARK: - Displays

    @ViewBuilder
    private var displayList: some View {
        if controller.cards.isEmpty && controller.offRecords.isEmpty {
            // Every Mac has at least one screen, so this state is not "nothing is plugged in" —
            // it is "detection came back empty", which is a fault and not a situation. Naming
            // the fault and stopping is half an empty state: it has to say what to do next, and
            // the thing to do is right there in the header where nobody is looking at that
            // moment. The button repeats it here, where the reader already is.
            VStack(spacing: 8) {
                Image(systemName: "display.trianglebadge.exclamationmark")
                    .font(.title2)
                    .foregroundStyle(.tertiary)
                Text(L10n.t("没有检测到显示器", "No displays detected"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Text(L10n.t("这台 Mac 至少有一块屏，所以这多半是检测没成功，而不是真的没有。",
                            "Every Mac has at least one screen, so this is more likely a detection that came back empty than a Mac with no display."))
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 20)
                Button(L10n.t("重新检测", "Detect again")) { controller.redetect() }
                    .disabled(controller.isRefreshing)
                    .padding(.top, 2)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 28)
        } else {
            ScrollView {
                VStack(spacing: 13) {
                    if controller.cards.filter(\.canControlBrightness).count > 1 {
                        masterBrightnessRow
                    }
                    ForEach(entries) { entry in
                        switch entry {
                        case .card(let card):
                            DisplayCardView(card: card)
                                .transition(collapse)
                        case .off(let record):
                            offRow(record)
                                .transition(collapse)
                        }
                    }
                }
                .padding(13)
                // Critically damped, from wherever the layout is now: the card and the
                // row it becomes are the same object changing size, not two things
                // swapping — no overshoot, because nothing here was thrown.
                .animation(reduceMotion ? .easeInOut(duration: 0.2)
                                        : .spring(response: 0.3, dampingFraction: 1),
                           value: entries.map(\.id))
            }
            // As tall as the screen allows: a scroll bar only when there is no room.
            .frame(maxHeight: Self.roomForDisplays)
        }
    }

    /// What the screen the panel opens on leaves for the list, after the menu bar, the header, the
    /// footer and the popover's own margins.
    private static var roomForDisplays: CGFloat {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        return max(320, (screen?.visibleFrame.height ?? 800) - 140)
    }

    /// Everything about all displays at once, together: one slider for "the room got darker", and
    /// the two ways of keeping the displays in step.
    private var masterBrightnessRow: some View {
        VStack(alignment: .leading, spacing: 9) {
            SliderRow(icon: "sun.max.fill",
                      label: L10n.t("全部", "All"),
                      name: L10n.t("所有屏的亮度", "Brightness of every display"),
                      value: Binding(get: { controller.averageBrightness },
                                     set: { controller.setBrightnessForAll($0) }),
                      help: L10n.t("同时调节所有支持亮度控制的屏",
                                   "Move every display that has a working brightness channel"))
            HStack(spacing: 8) {
                if let reference = matchReference {
                    Button {
                        controller.matchBrightnessToAll(from: reference)
                    } label: {
                        Label(L10n.t("统一亮度", "Match all"), systemImage: "equal").font(.caption)
                    }
                    .help(L10n.t("把所有屏的亮度调到和主屏一样（\(reference.info.name)，\(Int(reference.brightness * 100))%）。想以别的屏为准，用那块屏的 ⋯ 菜单。",
                                 "Bring every display to the main one's brightness (\(reference.info.name), \(Int(reference.brightness * 100))%). To match another display instead, use its ⋯ menu."))
                }
                Spacer(minLength: 0)
                // A switch, not a button that stays down: on and off have to look different at a glance.
                Toggle(isOn: Binding(get: { controller.brightnessLinked },
                                     set: { controller.setBrightnessLinked($0) })) {
                    Text(L10n.t("联动", "Link")).font(.caption).foregroundStyle(.secondary)
                }
                .toggleStyle(.switch)
                .controlSize(.mini)
                .help(L10n.t("打开后，拖动任意一块屏的亮度，其余的按现在的比例一起动。",
                             "With this on, dragging any display's brightness moves the others, keeping the ratios they have now."))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .padding(.leading, SliderRow.iconWidth + SliderRow.gap)
        }
        .padding(13)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 13))
    }

    // MARK: - Cards and the rows that replace them

    private enum Entry: Identifiable {
        case card(DisplayCard)
        case off(OffRecord)
        var id: String {
            switch self {
            case .card(let card): return "card-\(card.info.persistentKey)-\(card.id)"
            case .off(let record): return "off-\(record.id)"
            }
        }
    }

    /// Online cards, with each switched-off display's row put back in the slot
    /// its card left from. Turning a display off should not make something
    /// appear somewhere else in the panel; the way back is where the hand
    /// already is.
    private var entries: [Entry] {
        var list = controller.cards.map(Entry.card)
        for record in controller.offRecords.sorted(by: { $0.slot < $1.slot }) {
            list.insert(.off(record), at: min(max(record.slot, 0), list.count))
        }
        return list
    }

    private var collapse: AnyTransition {
        reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.98, anchor: .top))
    }

    /// A display that was switched off leaves the online list entirely, so its
    /// own card is gone — this row is the only way back.
    private func offRow(_ record: OffRecord) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Image(systemName: "moon.zzz.fill")
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(record.name).font(.callout)
                    Text(offReason(record))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Button(controller.turningOff.contains(record.key)
                       ? L10n.t("正在点亮…", "Turning on…")
                       : L10n.t("重新点亮", "Turn back on")) { controller.turnOn(record) }
                    .controlSize(.small)
                    .tint(.green)
                    .disabled(controller.turningOff.contains(record.key))
            }
            if let note = controller.notes[record.key] {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Label(note, systemImage: "info.circle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    if !PowerEngine.displaysAreAsleep {
                        Button(L10n.t("移除这一行", "Remove this row")) { controller.forget(record) }
                            .controlSize(.small)
                    }
                }
                .padding(.leading, 26)
            }
            if record.key == "builtin", controller.offersAutoCollapse {
                offer(L10n.t("以后接上外接屏时，自动这样做？", "Do this by itself whenever an external display connects?"),
                      accept: L10n.t("自动收起", "Do it automatically"),
                      onAccept: controller.acceptAutoCollapse,
                      onDismiss: controller.declineAutoCollapse)
            } else if record.key == "builtin", controller.offersLoginItem {
                offer(L10n.t("已开启。它只在本应用运行时生效 —— 顺便让它开机时启动？",
                             "On. It only works while the app is running — start it at login too?"),
                      accept: L10n.t("开机时启动", "Launch at login"),
                      onAccept: controller.enableLoginItemFromOffer,
                      onDismiss: controller.dismissLoginItemOffer)
            }
        }
        .padding(10)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 10))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(record.name), \(offReason(record))")
    }

    private func offReason(_ record: OffRecord) -> String {
        switch record.reason {
        case .automatic:
            return L10n.t("已收起 —— 接着外接屏时自动熄灭，拔掉后自己亮回来",
                          "Put away — off while an external display is connected, back when it is not")
        case .commandLine:
            return L10n.t("已用命令行熄灭，显示器本身仍然通电",
                          "Switched off from the command line — the monitor itself is still powered")
        case .manual:
            return L10n.t("已熄灭并移出桌面，显示器本身仍然通电",
                          "Off and removed from the desktop — the monitor itself is still powered")
        }
    }

    /// A one-time suggestion: a sentence, one button that does it, one that
    /// makes it go away for good. No animation of its own.
    private func offer(_ text: String, accept: String,
                       onAccept: @escaping () -> Void, onDismiss: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            Text(text)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button(accept, action: onAccept)
                .controlSize(.small)
            Button(action: onDismiss) {
                Image(systemName: "xmark")
            }
            .buttonStyle(.borderless)
            .controlSize(.small)
            .help(L10n.t("不用了", "No thanks"))
            .accessibilityLabel(L10n.t("不用了", "No thanks"))
        }
        .padding(.leading, 26)
    }

    // MARK: - Status

    @ViewBuilder
    private var statusBar: some View {
        if let status = controller.status {
            Divider()
            HStack(alignment: .top, spacing: 6) {
                Image(systemName: "info.circle")
                Text(status).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Button {
                    controller.status = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.tertiary)
                .accessibilityLabel(L10n.t("关掉这条提示", "Dismiss this message"))
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        }
    }

    // MARK: - Footer

    /// Sleep on its own side, and on the other: presets, settings, and the rest. Switches are not
    /// here. They are in Settings, once.
    private var footer: some View {
        HStack(spacing: 14) {
            Button {
                controller.sleepAll()
            } label: {
                Label(L10n.t("全部睡眠", "Sleep all"), systemImage: "moon.zzz")
                    .foregroundStyle(Color.primary)
            }
            .help(L10n.t("让所有屏立刻进入显示器睡眠，动一下鼠标就恢复",
                         "Put every display to sleep now — any input wakes them"))

            Spacer()

            presetsMenu

            Button {
                controller.openSettings()
            } label: {
                Image(systemName: "gearshape").foregroundStyle(Color.primary)
            }
            .keyboardShortcut(",", modifiers: .command)
            .help(L10n.t("设置", "Settings"))
            .accessibilityLabel(L10n.t("设置", "Settings"))

            moreMenu
        }
        // Menus draw in the text colour whatever they are told, so the two buttons do as well.
        .menuStyle(.borderlessButton)
        .buttonStyle(.borderless)
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }

    private var presetsMenu: some View {
        Menu {
            if controller.presets.isEmpty {
                Text(L10n.t("还没有场景", "No presets yet"))
            } else {
                ForEach(controller.presets) { preset in
                    Button(preset.name) { controller.applyPreset(preset) }
                }
            }
            Divider()
            Button(L10n.t("把现在的样子存为场景…", "Save the displays as they are now…"), action: savePreset)
            if !controller.presets.isEmpty {
                Menu(L10n.t("删除", "Delete")) {
                    ForEach(controller.presets) { preset in
                        Button("\(preset.name)…") { deletePreset(preset) }
                    }
                }
            }
        } label: {
            Label(L10n.t("场景", "Presets"), systemImage: "square.stack.3d.up")
                .labelStyle(.titleAndIcon)
        }
        .menuIndicator(.hidden)
        .fixedSize()
        .help(L10n.t("一键恢复整桌显示器的亮度、分辨率和位置。右键菜单栏图标也能切换。",
                     "Bring back brightness, resolution and position for every display at once. Right-clicking the menu bar icon does it too."))
    }

    private func savePreset() {
        guard let name = Prompt.text(
            title: L10n.t("存为场景", "Save preset"),
            message: L10n.t("会记录每块屏的亮度、色温、音量、分辨率、方向、位置和颜色配置。",
                            "Records each display's brightness, warmth, volume, resolution, orientation, position and colour profile."))
        else { return }
        if let old = PresetStore.shared.preset(named: name) {
            guard Prompt.confirm(
                title: L10n.t("覆盖场景「\(old.name)」？", "Replace the preset \u{201C}\(old.name)\u{201D}?"),
                message: L10n.t("它现在存的内容会被当前状态换掉，不能撤销。",
                                "What it holds now is replaced by the current state. This cannot be undone."),
                confirmLabel: L10n.t("覆盖", "Replace")) else { return }
        }
        controller.savePreset(named: name)
    }

    private func deletePreset(_ preset: Preset) {
        guard Prompt.confirm(
            title: L10n.t("删除场景「\(preset.name)」？", "Delete the preset \u{201C}\(preset.name)\u{201D}?"),
            message: L10n.t("不能撤销。显示器现在的样子不变。",
                            "This cannot be undone. The displays stay as they are now."),
            confirmLabel: L10n.t("删除", "Delete")) else { return }
        controller.deletePreset(preset)
    }

    private var moreMenu: some View {
        Menu {
            // Only ever shown when there is something to say. A permanently-present
            // "Check for Updates" that usually reports nothing trains people to ignore it;
            // a line that appears means a line worth reading.
            if let version = updater.pending {
                Button(L10n.t("安装 \(version) 版…", "Install version \(version)…")) {
                    controller.dismissPopover?()
                    updater.checkNow()
                }
                Divider()
            }
            Button(L10n.t("截取所有屏", "Capture every display")) { controller.captureAllToFiles() }
            if controller.cards.count > 1 {
                Button(L10n.t("水平排列所有屏", "Tile displays horizontally")) { controller.tileHorizontally() }
            }
            Button(L10n.t("系统的「显示器」设置…", "System Settings for displays…")) { controller.openDisplaySettings() }
            Divider()
            Button(L10n.t("使用提示…", "Tips…")) { controller.showWelcome() }
            Button(controller.quitTitle) { NSApplication.shared.terminate(nil) }
        } label: {
            Image(systemName: "ellipsis.circle")
        }
        .menuIndicator(.hidden)
        .fixedSize()
        .help(L10n.t("更多操作", "More"))
        .accessibilityLabel(L10n.t("更多操作", "More actions"))
    }

    /// The main display is the sensible default reference; each card's ⋯
    /// menu covers the case where another screen is the one you trust.
    private var matchReference: DisplayCard? {
        let controllable = controller.cards.filter(\.canControlBrightness)
        guard controllable.count > 1 else { return nil }
        return controllable.first(where: { $0.info.isMain }) ?? controllable.first
    }
}

#Preview {
    MenuRootView()
        .environmentObject(DisplayController(previewCards: PreviewData.sampleCards()))
}
