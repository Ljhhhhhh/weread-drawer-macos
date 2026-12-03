import Cocoa
import SwiftUI

enum PreferencesPane: String, CaseIterable, Identifiable {
    case general = "通用"
    case drawer = "抽屉与交互"
    case appearance = "外观"

    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .general: return "gearshape.fill"
        case .drawer: return "sidebar.right"
        case .appearance: return "circle.lefthalf.filled"
        }
    }
    var tint: Color {
        switch self {
        case .general: return Color(nsColor: DesignTokens.neutralIcon)
        case .drawer: return .brandAccent
        case .appearance: return Color(nsColor: DesignTokens.indigo)
        }
    }
}

/// 方案 C 偏好设置：彩色图标侧边栏 + 浮起白卡片分组。
struct PreferencesView: View {
    static let windowSize = CGSize(width: 720, height: 560)
    static let sidebarWidth: CGFloat = 200
    @ObservedObject var model: PreferencesModel

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Rectangle().fill(Color.brandHairline).frame(width: 0.5)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(model.pane.rawValue).font(.rounded(24, weight: .heavy))
                    switch model.pane {
                    case .general: generalPane
                    case .drawer: drawerPane
                    case .appearance: appearancePane
                    }
                }
                .padding(EdgeInsets(top: 40, leading: 28, bottom: 24, trailing: 28))
                .frame(maxWidth: .infinity, alignment: .leading)
            }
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
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { model.pane = item }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: item.symbol)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 24, height: 24)
                            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(item.tint))
                        Text(item.rawValue)
                            .font(.system(size: 13, weight: selected ? .semibold : .regular))
                            .foregroundStyle(Color.primary)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background {
                        if selected {
                            RoundedRectangle(cornerRadius: DesignTokens.controlRadius, style: .continuous)
                                .fill(Color.brandCard)
                                .shadow(color: .black.opacity(0.08), radius: 1, y: 1)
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
                SettingsRow(title: "开机自启动", subtitle: "登录 Mac 后自动在状态栏运行") {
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
                SettingsRow(title: "每日阅读目标", subtitle: "用于今日目标环与连续打卡") {
                    GoalStepper(minutes: $model.dailyGoalMinutes)
                }
                SettingsDivider()
                SettingsRow(title: "达成时轻提示", subtitle: "在抽屉底部弹出一次，不打断阅读") {
                    Toggle("达成时轻提示", isOn: $model.goalToast).labelsHidden()
                }
            }
            SettingsGroup {
                SettingsRow(title: "隐藏后释放网页内存", subtitle: "部分分页阅读器会保持载入，以保留当前页") {
                    Picker("隐藏后释放网页内存", selection: $model.releaseMinutes) {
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
                    Text("点选一角，或拖动抽屉顶栏到屏幕任意一角松手吸附。")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.brandSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(16)
            .brandCard()

            SettingsGroup {
                // 拖动调整过的自定义宽度/高度只在副标题显示，不额外增加分段，避免行宽溢出。
                SettingsRow(title: "宽度", subtitle: AppDelegate.widthPresets.contains(where: { $0.width == model.drawerWidth }) ? nil : "当前自定义 \(model.drawerWidth)px") {
                    Picker("宽度", selection: $model.drawerWidth) {
                        ForEach(AppDelegate.widthPresets, id: \.width) { Text($0.title).tag($0.width) }
                    }
                    .pickerStyle(.segmented).labelsHidden().fixedSize()
                }
                SettingsDivider()
                SettingsRow(title: "高度", subtitle: AppDelegate.heightPresets.contains(where: { $0.percent == model.heightPercent }) ? nil : "当前自定义 \(model.heightPercent)%") {
                    Picker("高度", selection: $model.heightPercent) {
                        ForEach(AppDelegate.heightPresets, id: \.percent) { Text("\($0.percent)%").tag($0.percent) }
                    }
                    .pickerStyle(.segmented).labelsHidden().fixedSize()
                }
                SettingsDivider()
                SettingsRow(title: "边缘把手", subtitle: model.handleMode == .custom ? "当前为拖动后的位置" : nil) {
                    Picker("边缘把手", selection: $model.handleMode) {
                        Text("沿边缘居中").tag(HandleVerticalMode.center)
                        Text("贴近角落").tag(HandleVerticalMode.corner)
                        if model.handleMode == .custom {
                            Text("自定义").tag(HandleVerticalMode.custom)
                        }
                    }
                    .pickerStyle(.segmented).labelsHidden().fixedSize()
                }
            }

            SettingsGroup {
                SettingsRow(title: "悬停把手自动展开", subtitle: "关闭后只能点击把手打开", icon: "cursorarrow.motionlines", iconTint: .brandAccent) {
                    Toggle("悬停把手自动展开", isOn: $model.hoverToOpen).labelsHidden()
                }
                SettingsDivider(leading: 52)
                SettingsRow(title: "滚轮 / 触控板翻页", subtitle: "仅左右翻页模式生效，一次手势翻一页", icon: "arrow.up.arrow.down", iconTint: .brandWarm) {
                    Toggle("滚轮翻页", isOn: $model.wheelPageTurn).labelsHidden()
                }
                SettingsDivider(leading: 52)
                SettingsRow(title: "显示翻页提示", subtitle: "翻页时在底部短暂显示小胶囊", icon: "capsule", iconTint: Color(nsColor: DesignTokens.indigo)) {
                    Toggle("显示翻页提示", isOn: $model.showPageTurnHUD).labelsHidden()
                }
            }
        }
    }

    // MARK: 外观

    private var appearancePane: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingsGroup {
                SettingsRow(title: "主题", subtitle: "快捷键 \(model.combo(for: .toggleTheme).displayString) 在亮色与暗色之间切换") {
                    Picker("主题", selection: $model.themeMode) {
                        Text("跟随系统").tag(ThemeMode.auto)
                        Text("亮色").tag(ThemeMode.light)
                        Text("暗色").tag(ThemeMode.dark)
                    }
                    .pickerStyle(.segmented).labelsHidden().fixedSize()
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("正文字体").font(.system(size: 13, weight: .semibold))
                if let font = model.readingFont {
                    // 直接在设置页内选择：单击即应用到正文。
                    ReadingFontPicker(preference: font, onApply: { model.applyReadingFont($0) }, embedded: true)
                }
            }
            .onAppear { model.loadFontFamilies() }
        }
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

/// 一组设置行：共用浮起白卡片。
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
                    .foregroundStyle(.white)
                    .frame(width: 24, height: 24)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(iconTint))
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

/// 抽屉位置：四角点选，选中为湖青浮起块。
struct CornerPicker: View {
    @Binding var selection: Int

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.brandTrack)
            ForEach(0..<4, id: \.self) { index in
                let selected = selection == index
                Button {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { selection = index }
                } label: {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(selected ? Color.brandAccent : Color.brandCard)
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(Color.primary.opacity(selected ? 0 : 0.12), lineWidth: 1)
                        )
                        .shadow(color: Color.brandAccent.opacity(selected ? 0.4 : 0), radius: 4, y: 3)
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
