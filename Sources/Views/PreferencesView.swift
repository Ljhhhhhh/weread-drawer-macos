import Cocoa
import SwiftUI

enum PreferencesPane: String, CaseIterable, Identifiable {
    case general = "通用"
    case appearance = "阅读"
    case drawer = "窗口与交互"

    var id: String { rawValue }
}

struct PreferencesView: View {
    static let windowSize = CGSize(width: 568, height: 594)
    @ObservedObject var model: PreferencesModel

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            ChoiceStrip(label: "偏好设置", selection: $model.pane,
                        options: PreferencesPane.allCases.map { ($0, $0.rawValue) }, navigation: true)
                .frame(maxWidth: .infinity)
                .overlay(alignment: .trailing) {
                    PanelCloseButton { model.delegate?.preferencesWindowController?.window?.performClose(nil) }
                }
            switch model.pane {
            case .general: generalPane
            case .drawer: drawerPane
            case .appearance: appearancePane
            }
        }
        .padding(EdgeInsets(top: 30, leading: 32, bottom: 22, trailing: 32))
        .frame(width: Self.windowSize.width, height: Self.windowSize.height, alignment: .top)
        .background(PanelSurface(tone: .settings))
        .ignoresSafeArea()
        .toggleStyle(PanelSwitch())
        .tint(.brandAccent)
    }

    // MARK: 通用

    private var generalPane: some View {
        VStack(alignment: .leading, spacing: 22) {
            SettingsGroup("App 偏好") {
                SettingsRow(title: "登录时自动启动", subtitle: "登录后在菜单栏待命，展开抽屉时加载书架") {
                    Toggle("登录时自动启动", isOn: $model.autoLaunch)
                }
                SettingsDivider()
                SettingsRow(title: "收起后保留页面", subtitle: "到时释放内存，无法恢复页码的书会继续保留") {
                    Menu {
                        ForEach(PreferencesModel.releaseOptions, id: \.minutes) { option in
                            Button {
                                model.releaseMinutes = option.minutes
                            } label: {
                                if option.minutes == model.releaseMinutes {
                                    Label(option.title, systemImage: "checkmark")
                                } else { Text(option.title) }
                            }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Text(model.releaseMinutes == 0 ? "始终保留" : "\(Int(model.releaseMinutes)) 分钟")
                            Image(systemName: "chevron.up.chevron.down").font(.system(size: 10, weight: .bold))
                        }
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.brandSecondary)
                        .padding(.horizontal, 11)
                        .frame(height: 26)
                        .background(Capsule().fill(Color.brandField))
                    }
                    .menuStyle(.button)
                    .buttonStyle(.plain)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .accessibilityLabel("收起后保留页面")
                }
            }

            SettingsGroup("全局快捷键") {
                ForEach(Array(HotKeyAction.allCases.enumerated()), id: \.element.rawValue) { index, action in
                    if index > 0 { SettingsDivider() }
                    SettingsRow(title: action == .toggleDrawer ? "展开或收起抽屉" : "切换明暗主题",
                                subtitle: model.hotKeyMessages[action] ?? (action == .toggleDrawer ? "在任何 App 中继续阅读" : "在亮色和暗色之间切换"),
                                subtitleIsError: model.hotKeyMessages[action] != nil) {
                        if model.combo(for: action) != action.defaultCombo {
                            Button("恢复默认") { model.resetCombo(for: action) }
                                .buttonStyle(.plain)
                                .font(.system(size: 12))
                                .foregroundStyle(Color.brandAccent)
                        }
                        HotKeyRecorder(
                            combo: model.combo(for: action),
                            onChange: { model.setCombo($0, for: action) },
                            onRecordingChange: { model.setRecording($0) }
                        )
                        .frame(width: 86, height: 28)
                        .help("点击录制快捷键，按 Esc 取消")
                    }
                }
            }

            SettingsGroup("阅读习惯") {
                SettingsRow(title: "每日阅读目标", subtitle: "每天读满 1 分钟就计入连续阅读") {
                    GoalStepper(minutes: $model.dailyGoalMinutes)
                }
                SettingsDivider()
                SettingsRow(title: "达标时提醒", subtitle: "每天首次达标时，在抽屉底部短暂显示提醒") {
                    Toggle("达标时提醒", isOn: $model.goalToast)
                }
            }
            Text("仅统计正文阅读。停留不到 5 秒不计入，连续 3 分钟无操作后暂停。")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Color.brandSecondary)
        }
    }

    // MARK: 抽屉与交互

    private var drawerPane: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 18) {
                CornerPicker(selection: $model.corner)
                VStack(alignment: .leading, spacing: 4) {
                    Text(AppDelegate.cornerTitles[min(max(model.corner, 0), 3)])
                        .font(.system(size: 14, weight: .bold))
                    Text("拖动顶栏可换角。未固定时，向屏幕外拖动顶栏或用双指向外滑动即可收起。")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.brandSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 4)

            SettingsGroup("窗口布局") {
                SettingsRow(title: "宽度") {
                    ChoiceStrip(label: "宽度", selection: $model.drawerWidth, options: AppDelegate.widthPresets.map { ($0.width, $0.title) })
                    DimensionField(label: "自定义宽度", value: $model.drawerWidth, unit: "pt")
                }
                SettingsDivider()
                SettingsRow(title: "高度") {
                    ChoiceStrip(label: "高度", selection: $model.heightPercent, options: AppDelegate.heightPresets.map { ($0.percent, "\($0.percent)%") })
                    DimensionField(label: "自定义高度", value: $model.heightPercent, unit: "%", minimum: model.minimumHeightPercent)
                }
                SettingsDivider()
                SettingsRow(title: "边缘把手", subtitle: model.handleMode == .custom ? "已手动调整位置" : nil) {
                    ChoiceStrip(label: "边缘把手", selection: $model.handleMode, options: [(.center, "沿边居中"), (.corner, "贴近角落")])
                }
            }

            SettingsGroup("交互") {
                SettingsRow(title: "悬停把手自动展开", subtitle: "停留片刻展开，关闭后仍可点击或用快捷键") {
                    Toggle("悬停把手自动展开", isOn: $model.hoverToOpen)
                }
                SettingsDivider()
                SettingsRow(title: "滚轮 / 触控板翻页", subtitle: "仅左右翻页模式生效，一次手势翻一页") {
                    Toggle("滚轮翻页", isOn: $model.wheelPageTurn)
                }
                SettingsDivider()
                SettingsRow(title: "显示翻页提示", subtitle: "在抽屉底部短暂显示翻页方向") {
                    Toggle("显示翻页提示", isOn: $model.showPageTurnHUD)
                }
            }
        }
    }

    // MARK: 阅读

    private var appearancePane: some View {
        VStack(alignment: .leading, spacing: 12) {
            SettingsGroup("阅读外观") {
                SettingsRow(title: "主题", subtitle: "切换明暗  \(model.combo(for: .toggleTheme).displayString)") {
                    ChoiceStrip(label: "主题", selection: $model.themeMode, options: [(.auto, "跟随系统"), (.light, "亮色"), (.dark, "暗色")])
                }
                if let font = model.readingFont {
                    SettingsDivider()
                    ReadingLayoutControls(preference: font, width: model.drawerWidth) { model.delegate?.setReadingLayout($0) }
                        .padding(.vertical, 12)
                }
            }
            HStack {
                SectionTitle("正文排版")
                Spacer()
                Button("恢复默认排版") {
                    model.delegate?.setReadingLayout(ReadingLayout())
                    model.applyReadingFont("")
                }
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color.brandAccent)
                .buttonStyle(.plain)
            }
            if let font = model.readingFont {
                ReadingFontPicker(preference: font, onApply: { model.applyReadingFont($0) }, embedded: true, width: model.drawerWidth)
            }
        }
        .onAppear { model.loadFontFamilies() }
    }
}

/// 每日目标步进器：− 30 分钟 +，步长 5 分钟。
struct GoalStepper: View {
    @Binding var minutes: Int

    var body: some View {
        HStack(spacing: 0) {
            stepButton("minus", label: "减少 5 分钟", delta: -5)
            Text("\(minutes) 分钟")
                .font(.rounded(13))
                .monospacedDigit()
                .frame(minWidth: 64)
            stepButton("plus", label: "增加 5 分钟", delta: 5)
        }
        .frame(height: 28)
        .background(RoundedRectangle(cornerRadius: DesignTokens.controlRadius, style: .continuous).fill(Color.brandField))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("每日阅读目标 \(minutes) 分钟")
    }

    private func stepButton(_ symbol: String, label: String, delta: Int) -> some View {
        let next = minutes + delta
        let enabled = AppDelegate.dailyGoalRange.contains(next)
        return Button {
            if enabled { minutes = next }
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .bold))
                .frame(width: 30, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(enabled ? Color.primary : Color.brandSecondary.opacity(0.5))
        .disabled(!enabled)
        .accessibilityLabel(label)
    }
}

private struct PanelSwitch: ToggleStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            Capsule()
                .fill(configuration.isOn ? Color(nsColor: DesignTokens.switchOn) : Color.brandTrack)
                .frame(width: 32, height: 18)
                .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                    Circle().fill(Color.white).frame(width: 14, height: 14).padding(2)
                }
                .frame(width: 36, height: 30)
                .contentShape(Rectangle())
                .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: configuration.isOn)
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.switch)
        }
    }
}

private struct SectionTitle: View {
    let title: String
    init(_ title: String) { self.title = title }
    var body: some View {
        Text(title).font(.system(size: 11, weight: .bold))
            .foregroundStyle(Color.brandSecondary)
            .accessibilityAddTraits(.isHeader)
    }
}

private struct SettingsGroup<Content: View>: View {
    let title: String
    let content: Content
    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionTitle(title).padding(.bottom, 2)
            content
        }
    }
}

private struct SettingsDivider: View {
    var body: some View { Rectangle().fill(Color.brandHairline).frame(height: 0.5) }
}

private struct SettingsRow<Control: View>: View {
    let title: String
    var subtitle: String?
    var subtitleIsError = false
    @ViewBuilder let control: Control

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 14, weight: .semibold))
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(subtitleIsError ? Color.red : Color.brandSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 4)
            control
        }
        .frame(minHeight: subtitle == nil ? 46 : 59)
    }
}

/// 抽屉位置：四角点选，选中位置高亮。
struct CornerPicker: View {
    @Binding var selection: Int

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.brandTrack)
            ForEach(0..<4, id: \.self) { index in
                let selected = selection == index
                Button {
                    withAnimation(.easeOut(duration: 0.15)) { selection = index }
                } label: {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(selected ? Color.brandAccent : Color.brandCard)
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(Color.primary.opacity(selected ? 0 : 0.12), lineWidth: 1)
                        )
                        .frame(width: 28, height: 30)
                        .scaleEffect(selected ? 1.06 : 1)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(AppDelegate.cornerTitles[index])
                .accessibilityAddTraits(selected ? .isSelected : [])
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment(for: index))
                .padding(7)
            }
        }
        .frame(width: 132, height: 84)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("抽屉位置")
    }

    private func alignment(for index: Int) -> Alignment {
        switch index {
        case 0: return .topLeading
        case 1: return .topTrailing
        case 2: return .bottomLeading
        default: return .bottomTrailing
        }
    }
}

/// 点击后录制下一次按键组合；Esc 取消。录制期间暂停全局快捷键，避免旧组合被系统截走。
final class HotKeyRecorderView: NSView {
    var combo: HotKeyCombo { didSet { needsDisplay = true; updateAccessibility() } }
    var onChange: ((HotKeyCombo) -> Void)?
    var onRecordingChange: ((Bool) -> Void)?
    private(set) var isRecording = false {
        didSet {
            guard isRecording != oldValue else { return }
            needsDisplay = true
            updateAccessibility()
            onRecordingChange?(isRecording)
        }
    }

    init(combo: HotKeyCombo) {
        self.combo = combo
        super.init(frame: NSRect(x: 0, y: 0, width: 96, height: 26))
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        updateAccessibility()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var acceptsFirstResponder: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: 96, height: 26) }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        isRecording.toggle()
    }

    override func accessibilityPerformPress() -> Bool {
        window?.makeFirstResponder(self)
        isRecording = true
        return true
    }

    override func keyDown(with event: NSEvent) {
        guard isRecording else {
            if event.keyCode == 49 || event.keyCode == 36 { isRecording = true } else { super.keyDown(with: event) }
            return
        }
        if event.keyCode == 53 {
            isRecording = false
            return
        }
        guard let newCombo = HotKeyCombo(event: event) else {
            NSSound.beep()
            return
        }
        // 先结束录制恢复全局快捷键，再注册新组合，注册结果才可信。
        isRecording = false
        onChange?(newCombo)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard isRecording, event.type == .keyDown else { return super.performKeyEquivalent(with: event) }
        keyDown(with: event)
        return true
    }

    override func resignFirstResponder() -> Bool {
        isRecording = false
        return super.resignFirstResponder()
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil { isRecording = false }
        super.viewWillMove(toWindow: newWindow)
    }

    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 4, dy: 1)
        let path = NSBezierPath(roundedRect: rect, xRadius: DesignTokens.controlRadius, yRadius: DesignTokens.controlRadius)
        (isRecording ? DesignTokens.accentWash : DesignTokens.fieldFill).setFill()
        path.fill()
        if isRecording {
            DesignTokens.accent.setStroke()
            path.lineWidth = 1.5
            path.stroke()
        }
        let text = isRecording ? "请按键…" : combo.displayString
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12, weight: .semibold),
            .foregroundColor: isRecording ? DesignTokens.accent : NSColor.labelColor,
        ]
        let size = text.size(withAttributes: attributes)
        text.draw(at: NSPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2), withAttributes: attributes)
    }

    private func updateAccessibility() {
        setAccessibilityLabel(isRecording ? "正在录制快捷键" : "快捷键 \(combo.displayString)，按下以修改")
    }
}

struct HotKeyRecorder: NSViewRepresentable {
    let combo: HotKeyCombo
    let onChange: (HotKeyCombo) -> Void
    let onRecordingChange: (Bool) -> Void

    func makeNSView(context: Context) -> HotKeyRecorderView {
        let view = HotKeyRecorderView(combo: combo)
        view.onChange = onChange
        view.onRecordingChange = onRecordingChange
        return view
    }

    func updateNSView(_ view: HotKeyRecorderView, context: Context) {
        if view.combo != combo { view.combo = combo }
        view.onChange = onChange
        view.onRecordingChange = onRecordingChange
    }
}
