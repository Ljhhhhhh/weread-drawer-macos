import Cocoa
import Combine

enum ThemeMode: String {
    case auto = "auto"
    case light = "light"
    case dark = "dark"
}

enum VerticalAlignment: String {
    case bottom = "bottom"
    case top = "top"
}

enum HandleVerticalMode: String {
    case center = "center"
    case corner = "corner"
    case custom = "custom"
}

/// 偏好设置窗口的视图模型。真实状态只存在于 AppDelegate 与 UserDefaults（单一事实来源），
/// 这里的属性都是直接读写 AppDelegate 的计算属性；任何入口（菜单、顶栏、快捷键）修改状态后
/// 调用 `refresh()` 通知界面刷新。
final class PreferencesModel: ObservableObject {
    weak var delegate: AppDelegate?
    @Published var hotKeyMessages: [HotKeyAction: String] = [:]
    @Published var pane: PreferencesPane = .general

    init(delegate: AppDelegate?) {
        self.delegate = delegate
    }

    func refresh() {
        objectWillChange.send()
    }

    static let releaseOptions: [(minutes: Double, title: String)] = [(15, "15 分钟"), (30, "30 分钟"), (45, "45 分钟"), (60, "60 分钟"), (0, "常驻（不释放）")]

    var autoLaunch: Bool {
        get { delegate?.isAutoLaunchEnabled ?? false }
        set { if newValue != autoLaunch { delegate?.toggleAutoLaunch() } }
    }

    var releaseMinutes: Double {
        get { delegate?.webViewReleaseMinutes ?? 45 }
        set { delegate?.setWebViewReleaseMinutes(newValue) }
    }

    var drawerWidth: Int {
        get { Int((delegate?.drawerWidth ?? 520).rounded()) }
        set { delegate?.setDrawerWidth(CGFloat(newValue)) }
    }

    var minimumHeightPercent: Int {
        guard let delegate else { return 10 }
        let screen = delegate.drawerScreen ?? delegate.currentActiveScreen()
        return min(100, Int(ceil(AppDelegate.minimumDrawerHeight / screen.visibleFrame.height * 100)))
    }

    var heightPercent: Int {
        get { Int(((delegate?.maxHeightRatio ?? 1) * 100).rounded()) }
        set { delegate?.setMaxHeightRatio(CGFloat(newValue) / 100) }
    }

    var corner: Int {
        get { delegate?.cornerIndex ?? 3 }
        set { delegate?.setCorner(index: newValue) }
    }

    var handleMode: HandleVerticalMode {
        get { delegate?.handleVerticalMode ?? .center }
        set { delegate?.setHandleVerticalMode(newValue) }
    }

    var hoverToOpen: Bool {
        get { delegate?.hoverToOpenEnabled ?? true }
        set { if newValue != hoverToOpen { delegate?.toggleHoverToOpen() } }
    }

    var wheelPageTurn: Bool {
        get { delegate?.wheelPageTurnEnabled ?? true }
        set { if newValue != wheelPageTurn { delegate?.toggleWheelPageTurn() } }
    }

    var showPageTurnHUD: Bool {
        get { delegate?.showPageTurnHUD ?? false }
        set { if newValue != showPageTurnHUD { delegate?.togglePageTurnHUD() } }
    }

    var themeMode: ThemeMode {
        get { delegate?.themeMode ?? .auto }
        set {
            switch newValue {
            case .auto: delegate?.setThemeAuto()
            case .light: delegate?.setThemeLight()
            case .dark: delegate?.setThemeDark()
            }
        }
    }

    var dailyGoalMinutes: Int {
        get { delegate?.dailyGoalMinutes ?? 30 }
        set { delegate?.setDailyGoalMinutes(newValue) }
    }

    var goalToast: Bool {
        get { delegate?.goalToastEnabled ?? true }
        set { if newValue != goalToast { delegate?.toggleGoalToast() } }
    }

    var readingFontTitle: String {
        let family = delegate?.readingFont.family ?? ""
        return family.isEmpty ? "微信读书默认" : family
    }

    func combo(for action: HotKeyAction) -> HotKeyCombo {
        delegate?.hotKeyCombo(for: action) ?? action.defaultCombo
    }

    func setCombo(_ combo: HotKeyCombo, for action: HotKeyAction) {
        hotKeyMessages[action] = delegate?.updateHotKey(combo, for: action)
    }

    func resetCombo(for action: HotKeyAction) {
        setCombo(action.defaultCombo, for: action)
    }

    func setRecording(_ recording: Bool) {
        delegate?.hotKeys.setSuspended(recording)
    }

    var readingFont: ReadingFontPreference? { delegate?.readingFont }

    func loadFontFamilies() {
        delegate?.loadReadingFontFamilies()
    }

    func applyReadingFont(_ family: String) {
        delegate?.setReadingFont(family)
        refresh()
    }
}
