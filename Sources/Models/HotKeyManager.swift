import Carbon
import Cocoa

enum HotKeyAction: UInt32, CaseIterable {
    case toggleDrawer = 1
    case toggleTheme = 2

    var defaultsKey: String {
        switch self {
        case .toggleDrawer: return "WeReadToggleDrawerHotKey"
        case .toggleTheme: return "WeReadToggleThemeHotKey"
        }
    }

    var defaultCombo: HotKeyCombo {
        switch self {
        case .toggleDrawer: return HotKeyCombo(keyCode: UInt32(kVK_ANSI_S), modifiers: UInt32(optionKey))
        case .toggleTheme: return HotKeyCombo(keyCode: UInt32(kVK_ANSI_T), modifiers: UInt32(optionKey))
        }
    }

    var title: String {
        switch self {
        case .toggleDrawer: return "显示/隐藏抽屉"
        case .toggleTheme: return "切换亮/暗色主题"
        }
    }
}

/// 全局快捷键组合：Carbon 虚拟键码 + Carbon 修饰键（`optionKey` = 2048 等）。
struct HotKeyCombo: Equatable {
    var keyCode: UInt32
    var modifiers: UInt32

    static let supportedModifiers = UInt32(cmdKey | optionKey | controlKey | shiftKey)

    init(keyCode: UInt32, modifiers: UInt32) {
        self.keyCode = keyCode
        self.modifiers = modifiers & Self.supportedModifiers
    }

    /// 从 `UserDefaults` 字典 `["keyCode": Int, "modifiers": Int]` 读取；数据无效时返回 nil。
    init?(dictionary: [String: Any]?) {
        guard let dictionary,
              let keyCode = (dictionary["keyCode"] as? NSNumber)?.intValue,
              let modifiers = (dictionary["modifiers"] as? NSNumber)?.intValue,
              (0..<128).contains(keyCode) else { return nil }
        self.init(keyCode: UInt32(keyCode), modifiers: UInt32(modifiers))
        guard isValid else { return nil }
    }

    /// 至少包含 ⌘ / ⌥ / ⌃ 之一，避免抢占普通输入。
    var isValid: Bool { modifiers & UInt32(cmdKey | optionKey | controlKey) != 0 }

    var dictionary: [String: Int] { ["keyCode": Int(keyCode), "modifiers": Int(modifiers)] }

    init?(event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        var modifiers: UInt32 = 0
        if flags.contains(.command) { modifiers |= UInt32(cmdKey) }
        if flags.contains(.option) { modifiers |= UInt32(optionKey) }
        if flags.contains(.control) { modifiers |= UInt32(controlKey) }
        if flags.contains(.shift) { modifiers |= UInt32(shiftKey) }
        self.init(keyCode: UInt32(event.keyCode), modifiers: modifiers)
        guard isValid else { return nil }
    }

    var displayString: String {
        var text = ""
        if modifiers & UInt32(controlKey) != 0 { text += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { text += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { text += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { text += "⌘" }
        // macOS 原生写法：修饰键符号紧跟按键，如 ⌥S、⌃⌥⌘F。
        return text + Self.keyName(for: keyCode)
    }

    static func keyName(for keyCode: UInt32) -> String {
        let special: [Int: String] = [
            kVK_Return: "↩", kVK_Tab: "⇥", kVK_Space: "Space", kVK_Delete: "⌫", kVK_Escape: "⎋",
            kVK_ForwardDelete: "⌦", kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_DownArrow: "↓", kVK_UpArrow: "↑",
            kVK_PageUp: "PageUp", kVK_PageDown: "PageDown", kVK_Home: "Home", kVK_End: "End",
            kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
            kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
        ]
        if let name = special[Int(keyCode)] { return name }
        if let name = translatedKeyName(for: keyCode), !name.isEmpty { return name.uppercased() }
        return "Key\(keyCode)"
    }

    /// 按当前键盘布局把虚拟键码翻译为可显示字符。
    private static func translatedKeyName(for keyCode: UInt32) -> String? {
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let pointer = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(pointer).takeUnretainedValue()
        guard let bytes = CFDataGetBytePtr(data) else { return nil }
        return bytes.withMemoryRebound(to: UCKeyboardLayout.self, capacity: 1) { layout in
            var deadKeyState: UInt32 = 0
            var length = 0
            var chars = [UniChar](repeating: 0, count: 4)
            let status = UCKeyTranslate(layout, UInt16(keyCode), UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                                        OptionBits(kUCKeyTranslateNoDeadKeysBit), &deadKeyState, chars.count, &length, &chars)
            guard status == noErr, length > 0 else { return nil }
            return String(utf16CodeUnits: chars, count: length)
        }
    }
}

enum HotKeyError: Error, Equatable {
    case invalid
    case duplicate(HotKeyAction)
    case registrationFailed(OSStatus)

    var message: String {
        switch self {
        case .invalid: return "快捷键需要包含 ⌘、⌥ 或 ⌃ 中的至少一个。"
        case .duplicate(let other): return "该快捷键已用于「\(other.title)」。"
        case .registrationFailed(let status): return "快捷键已被系统或其他应用占用（错误 \(status)），已恢复原快捷键。"
        }
    }
}

/// Carbon 全局快捷键注册：替换时先注销旧键再注册新键，失败则回滚到旧键。
final class HotKeyManager {
    private static let signature = OSType(0x57524452) // "WRDR"
    var onHotKey: ((HotKeyAction) -> Void)?
    private(set) var combos: [HotKeyAction: HotKeyCombo] = [:]
    private var refs: [HotKeyAction: EventHotKeyRef] = [:]
    private var eventHandler: EventHandlerRef?
    private(set) var isSuspended = false

    deinit {
        unregisterAll()
        if let eventHandler { RemoveEventHandler(eventHandler) }
    }

    func installHandlerIfNeeded() {
        guard eventHandler == nil else { return }
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: OSType(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, eventRef, userData -> OSStatus in
            guard let userData else { return noErr }
            let manager = Unmanaged<HotKeyManager>.fromOpaque(userData).takeUnretainedValue()
            var hotKeyID = EventHotKeyID()
            GetEventParameter(eventRef, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
            guard hotKeyID.signature == HotKeyManager.signature, let action = HotKeyAction(rawValue: hotKeyID.id) else { return noErr }
            DispatchQueue.main.async { manager.onHotKey?(action) }
            return noErr
        }, 1, &eventType, Unmanaged.passUnretained(self).toOpaque(), &eventHandler)
    }

    /// 注册或替换某个动作的快捷键。失败时保持（或恢复）原快捷键并返回错误。
    @discardableResult
    func register(_ combo: HotKeyCombo, for action: HotKeyAction) -> Result<Void, HotKeyError> {
        guard combo.isValid else { return .failure(.invalid) }
        if let other = combos.first(where: { $0.key != action && $0.value == combo })?.key {
            return .failure(.duplicate(other))
        }
        installHandlerIfNeeded()
        let previous = combos[action]
        unregisterRef(for: action)
        combos[action] = combo
        guard !isSuspended else { return .success(()) }
        let status = registerRef(combo, for: action)
        guard status == noErr else {
            combos[action] = previous
            if let previous { _ = registerRef(previous, for: action) }
            return .failure(.registrationFailed(status))
        }
        return .success(())
    }

    /// 录制新快捷键期间暂停全部全局快捷键，避免按下旧组合时被系统截走。
    func setSuspended(_ suspended: Bool) {
        guard suspended != isSuspended else { return }
        isSuspended = suspended
        if suspended {
            for action in HotKeyAction.allCases { unregisterRef(for: action) }
        } else {
            for (action, combo) in combos { _ = registerRef(combo, for: action) }
        }
    }

    func unregisterAll() {
        for action in HotKeyAction.allCases { unregisterRef(for: action) }
    }

    private func registerRef(_ combo: HotKeyCombo, for action: HotKeyAction) -> OSStatus {
        var ref: EventHotKeyRef?
        let id = EventHotKeyID(signature: Self.signature, id: action.rawValue)
        let status = RegisterEventHotKey(combo.keyCode, combo.modifiers, id, GetApplicationEventTarget(), 0, &ref)
        if status == noErr, let ref { refs[action] = ref }
        return status
    }

    private func unregisterRef(for action: HotKeyAction) {
        if let ref = refs.removeValue(forKey: action) { UnregisterEventHotKey(ref) }
    }
}
