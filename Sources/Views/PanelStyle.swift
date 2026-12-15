import Cocoa
import SwiftUI

/// 设置使用冷色，阅读数据使用暖色。底层材质只透出环境色，文字对比度由上层底色保证。
struct PanelSurface: View {
    enum Tone { case settings, reading }
    let tone: Tone
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var opaque

    private var palette: [UInt32] {
        switch (tone, scheme) {
        case (.settings, .dark): return [0x3E495C, 0x2A3548, 0x222633]
        case (.settings, _): return [0xF2F6FA, 0xE6EDF5, 0xE1E6EF]
        case (.reading, .dark): return [0x403317, 0x29251F, 0x17171F]
        case (.reading, _): return [0xFAF2DF, 0xF4F1EB, 0xECECF1]
        }
    }

    var body: some View {
        ZStack {
            if !opaque { WindowMaterial() }
            LinearGradient(colors: palette.map { Color(nsColor: DesignTokens.rgb($0)) },
                           startPoint: .topLeading, endPoint: .bottom)
                .opacity(opaque ? 1 : 0.89)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct WindowMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .underWindowBackground
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }
    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

struct PanelCloseButton: View {
    let close: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: close) {
            Image(systemName: "xmark")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(hovered ? Color.primary : Color.brandSecondary)
                .frame(width: 28, height: 28)
                .background(Circle().fill(hovered ? Color.brandTrack : Color.brandField))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .accessibilityLabel("关闭窗口")
        .help("关闭窗口 ⌘W")
    }
}

extension AppDelegate {
    func makeUtilityWindow(title: String, size: NSSize) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                              styleMask: [.titled, .closable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.title = title
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            window.standardWindowButton(button)?.isHidden = true
        }
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.level = .floating
        window.delegate = self
        window.center()
        return window
    }
}
