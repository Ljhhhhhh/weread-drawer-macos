import Cocoa
import WebKit

class WeReadWebView: WKWebView {
    enum ReaderProgressSync: Equatable {
        case idle, syncing(UUID), confirmed, unconfirmed
    }

    var canSwipeToHide: (() -> Bool)?
    var onSwipeToHide: (() -> Void)?
    var isLeftDrawer = false
    private var horizontalTravel: CGFloat = 0
    private var verticalTravel: CGFloat = 0
    private var swipeConsumed = false
    var onScrollPage: ((Bool) -> Void)?
    var canTurnPage: (() -> Bool)?
    var onUserActivity: (() -> Void)?
    var onCatalogOpenChange: ((Bool) -> Void)?
    var isCatalogOpen = false {
        didSet { if isCatalogOpen != oldValue { onCatalogOpenChange?(isCatalogOpen) } }
    }
    var hasReadingFontOverride = false
    var readerProgressSync = ReaderProgressSync.idle
    var isWheelPageTurnEnabled: Bool = true
    /// 页面内笔记、搜索、弹窗等浮层可见时放行原生滚动。
    var isScrollOverlayActive = false
    /// 左右翻页模式才拦截滚轮；上下滚动模式保留原生滚动。
    var isPaginatedReader = true
    private var lastScrollTime: TimeInterval = 0
    private var preciseScrollOffset: CGFloat = 0
    private var preciseGestureTriggered = false
    private let trackpadPageThreshold: CGFloat = 36

    override func scrollWheel(with event: NSEvent) {
        if event.momentumPhase.isEmpty { onUserActivity?() }
        // 横向手势与纵向翻页互斥，目录、笔记、选区、惯性事件均不参与。
        if event.hasPreciseScrollingDeltas, event.momentumPhase.isEmpty, !event.phase.isEmpty {
            if event.phase.contains(.began) || event.phase.contains(.mayBegin) {
                resetPreciseGesture()
                horizontalTravel = 0
                verticalTravel = 0
                swipeConsumed = false
            }
            if event.phase.contains(.ended) || event.phase.contains(.cancelled) {
                resetPreciseGesture()
                if swipeConsumed { return }
            } else if !isCatalogOpen && !isScrollOverlayActive && !preciseGestureTriggered && canSwipeToHide?() == true {
                let dx = event.scrollingDeltaX * (event.isDirectionInvertedFromDevice ? 1 : -1)
                horizontalTravel += dx * (isLeftDrawer ? -1 : 1)
                verticalTravel += abs(event.scrollingDeltaY)
                if abs(horizontalTravel) > max(6, verticalTravel * 1.6) {
                    if !swipeConsumed && horizontalTravel >= 90 {
                        swipeConsumed = true
                        onSwipeToHide?()
                    }
                    return
                }
                if swipeConsumed { return }
            }
        }
        guard event.momentumPhase.isEmpty,
              isWheelPageTurnEnabled,
              !isCatalogOpen,
              !isScrollOverlayActive,
              isPaginatedReader,
              canTurnPage?() == true else {
            if event.momentumPhase.isEmpty { resetPreciseGesture() }
            super.scrollWheel(with: event)
            return
        }

        if event.hasPreciseScrollingDeltas {
            handlePreciseScroll(event)
            return
        }

        let delta = event.scrollingDeltaY != 0 ? event.scrollingDeltaY : event.deltaY
        if abs(delta) >= 3 {
            let now = Date().timeIntervalSince1970
            if now - lastScrollTime > 0.32 {
                lastScrollTime = now
                // delta < 0 表示手指向下滑动，阅读后文 -> 下一页
                // delta > 0 表示手指向上滑动，回看前文 -> 上一页
                onScrollPage?(delta < 0)
                return
            }
        }
        super.scrollWheel(with: event)
    }

    /// 只在手指真实触摸阶段累计位移，一次手势最多翻一页；惯性阶段已在入口过滤。
    private func handlePreciseScroll(_ event: NSEvent) {
        guard event.momentumPhase.isEmpty else { return }
        if event.phase == .began || event.phase == .mayBegin {
            resetPreciseGesture()
        }
        if event.phase == .ended || event.phase == .cancelled {
            resetPreciseGesture()
            return
        }
        // 无 phase 的连续滚动设备（部分鼠标）按时间间隔分段。
        if event.phase.isEmpty {
            let now = event.timestamp
            if now - lastScrollTime > 0.24 { resetPreciseGesture() }
            lastScrollTime = now
        }
        guard !preciseGestureTriggered else { return }
        preciseScrollOffset += event.scrollingDeltaY
        if abs(preciseScrollOffset) >= trackpadPageThreshold {
            preciseGestureTriggered = true
            onScrollPage?(preciseScrollOffset < 0)
        }
    }

    /// 在网页视口坐标（CSS px）处发送一次真实的鼠标点击。网页只信任原生事件，脚本 click() 会被忽略。
    /// 要求所在窗口可见且为 key window，否则 WebKit 会丢弃首次点击。
    @discardableResult
    func performTrustedClick(atViewportPoint point: CGPoint) -> Bool {
        guard let window, window.isVisible,
              point.x >= 0, point.y >= 0, point.x <= bounds.width, point.y <= bounds.height else { return false }
        let local = NSPoint(x: point.x, y: isFlipped ? point.y : bounds.height - point.y)
        let location = convert(local, to: nil)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            guard let event = NSEvent.mouseEvent(
                with: type, location: location, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
                pressure: type == .leftMouseDown ? 1 : 0
            ) else { return false }
            window.sendEvent(event)
        }
        return true
    }

    private func resetPreciseGesture() {
        preciseScrollOffset = 0
        preciseGestureTriggered = false
    }
}
