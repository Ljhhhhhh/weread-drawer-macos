import Cocoa
import SwiftUI

enum PreferencesPane: String, CaseIterable, Identifiable {
    case general = "通用"
    case appearance = "阅读"
    case drawer = "窗口与交互"

    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .general: return "gearshape"
        case .drawer: return "sidebar.right"
        case .appearance: return "textformat.size"
        }
    }
}

struct PreferencesView: View {
    static let windowSize = CGSize(width: 740, height: 592)
    static let sidebarWidth: CGFloat = 176
    @ObservedObject var model: PreferencesModel

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Rectangle().fill(Color.brandHairline).frame(width: 0.5)
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text(model.pane.rawValue).font(.system(size: 22, weight: .semibold))
                    Spacer()
                    if model.pane == .appearance {
                        Button("恢复默认排版") {
                            model.delegate?.setReadingLayout(ReadingLayout())
                            model.applyReadingFont("")
                        }
                        .font(.system(size: 12))
                        .foregroundStyle(Color.brandAccent)
                        .buttonStyle(.plain)
                    }
                }
                switch model.pane {
                case .general: generalPane
                case .drawer: drawerPane
                case .appearance: appearancePane
                }
                Spacer(minLength: 0)
            }
            .padding(EdgeInsets(top: 38, leading: 26, bottom: 12, trailing: 26))
            // 固定内容列宽：任何控件都不能把侧边栏挤出窗口。
            .frame(width: Self.windowSize.width - Self.sidebarWidth - 0.5)
            .background(Color.brandWindow)
        }
        // 侧边栏与内容延伸到透明标题栏下方。
        .ignoresSafeArea()
        .frame(width: Self.windowSize.width, height: Self.windowSize.height)
        .toggleStyle(.switch)
        .tint(.brandAccent)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 3) {
            ForEach(PreferencesPane.allCases) { item in
                let selected = model.pane == item
                Button {
                    model.pane = item
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: item.symbol)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(selected ? Color.brandAccent : Color.brandSecondary)
                            .frame(width: 24, height: 24)
                        Text(item.rawValue)
                            .font(.system(size: 13, weight: selected ? .semibold : .regular))
                            .foregroundStyle(selected ? Color.brandAccent : Color.primary)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background {
                        if selected {
                            RoundedRectangle(cornerRadius: DesignTokens.controlRadius, style: .continuous)
                                .fill(Color.brandAccentWash)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
            Spacer()
        }
        .padding(EdgeInsets(top: 46, leading: 10, bottom: 14, trailing: 10))
        .frame(width: Self.sidebarWidth)
        .background(SidebarMaterial())
    }

    // MARK: 通用

    private var generalPane: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingsGroup {
                SettingsRow(title: "开机自启动", subtitle: "登录 Mac 后在菜单栏运行，首次展开时加载书架") {
                    Toggle("开机自启动", isOn: $model.autoLaunch).labelsHidden()
                }
            }
            SettingsGroup {
                ForEach(Array(HotKeyAction.allCases.enumerated()), id: \.element.rawValue) { index, action in
                    if index > 0 { SettingsDivider() }
                    SettingsRow(title: action.title, subtitle: model.hotKeyMessages[action], subtitleIsError: model.hotKeyMessages[action] != nil) {
                        HStack(spacing: 8) {
                            HotKeyRecorder(
                                combo: model.combo(for: action),
                                onChange: { model.setCombo($0, for: action) },
                                onRecordingChange: { model.setRecording($0) }
                            )
                            .frame(width: 96, height: 26)
                            Button("恢复默认") { model.resetCombo(for: action) }
                                .buttonStyle(.plain)
                                .font(.system(size: 12))
                                .foregroundStyle(model.combo(for: action) == action.defaultCombo ? Color.brandSecondary.opacity(0.5) : Color.brandAccent)
                                .disabled(model.combo(for: action) == action.defaultCombo)
                        }
                    }
                }
            }
            SettingsGroup {
                SettingsRow(title: "每日阅读目标", subtitle: "每天阅读满 1 分钟计入连续阅读") {
                    GoalStepper(minutes: $model.dailyGoalMinutes)
                }
                SettingsDivider()
                SettingsRow(title: "达成时轻提示", subtitle: "在抽屉底部弹出一次，不打断阅读") {
                    Toggle("达成时轻提示", isOn: $model.goalToast).labelsHidden()
                }
            }
            SettingsGroup {
                SettingsRow(title: "收起后保留页面", subtitle: "到时释放内存，无法恢复页码的书会继续保留") {
                    Picker("收起后保留页面", selection: $model.releaseMinutes) {
                        ForEach(PreferencesModel.releaseOptions, id: \.minutes) { option in
                            Text(option.title).tag(option.minutes)
                        }
                        if !PreferencesModel.releaseOptions.contains(where: { $0.minutes == model.releaseMinutes }) {
                            Text("\(Int(model.releaseMinutes)) 分钟").tag(model.releaseMinutes)
                        }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
            }
            Text("仅统计正文阅读。停留不到 5 秒不计入，连续 3 分钟无操作后暂停。")
                .font(.system(size: 11))
                .foregroundStyle(Color.brandSecondary)
                .padding(.horizontal, 4)
                .fixedSize(horizontal: false, vertical: true)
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
            .padding(16)
            .brandCard()

            SettingsGroup {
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

            SettingsGroup {
                SettingsRow(title: "悬停把手自动展开", subtitle: "停留片刻展开，关闭后仍可点击或用快捷键", icon: "cursorarrow.motionlines", iconTint: .brandAccent) {
                    Toggle("悬停把手自动展开", isOn: $model.hoverToOpen).labelsHidden()
                }
                SettingsDivider(leading: 52)
                SettingsRow(title: "滚轮 / 触控板翻页", subtitle: "仅左右翻页模式生效，一次手势翻一页", icon: "arrow.up.arrow.down", iconTint: .brandAccent) {
                    Toggle("滚轮翻页", isOn: $model.wheelPageTurn).labelsHidden()
                }
                SettingsDivider(leading: 52)
                SettingsRow(title: "显示翻页提示", subtitle: "翻页时在底部短暂显示小胶囊", icon: "capsule", iconTint: .brandAccent) {
                    Toggle("显示翻页提示", isOn: $model.showPageTurnHUD).labelsHidden()
                }
            }
        }
    }

    // MARK: 阅读

    private var appearancePane: some View {
        VStack(alignment: .leading, spacing: 12) {
            SettingsGroup {
                SettingsRow(title: "主题", subtitle: "切换明暗  \(model.combo(for: .toggleTheme).displayString)") {
                    ChoiceStrip(label: "主题", selection: $model.themeMode, options: [(.auto, "跟随系统"), (.light, "亮色"), (.dark, "暗色")])
                }
                if let font = model.readingFont {
                    SettingsDivider()
                    ReadingLayoutControls(preference: font, width: model.drawerWidth) { model.delegate?.setReadingLayout($0) }
                        .padding(.horizontal, 16).padding(.vertical, 12)
                }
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

/// 同一组设置共用背景。
struct SettingsGroup<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        VStack(spacing: 0) { content }
            .brandCard()
    }
}

struct SettingsDivider: View {
    var leading: CGFloat = 16
    var body: some View {
        Rectangle()
            .fill(Color.brandHairline)
            .frame(height: 0.5)
            .padding(.leading, leading)
            .padding(.trailing, 16)
    }
}

struct SettingsRow<Control: View>: View {
    let title: String
    var subtitle: String?
    var subtitleIsError = false
    var icon: String?
    var iconTint: Color = .brandAccent
    @ViewBuilder let control: Control

    init(title: String, subtitle: String? = nil, subtitleIsError: Bool = false, icon: String? = nil, iconTint: Color = .brandAccent, @ViewBuilder control: () -> Control) {
        self.title = title
        self.subtitle = subtitle
        self.subtitleIsError = subtitleIsError
        self.icon = icon
        self.iconTint = iconTint
        self.control = control()
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(iconTint)
                    .frame(width: 24, height: 24)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13)).lineLimit(1).fixedSize()
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(subtitleIsError ? Color.red : Color.brandSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            control
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(minHeight: 46)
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

struct SidebarMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .sidebar
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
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
        let rect = bounds.insetBy(dx: 1, dy: 1)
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
