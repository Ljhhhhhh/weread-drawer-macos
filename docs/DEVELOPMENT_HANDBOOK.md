# WeRead Drawer macOS 优化开发手册（Agent 执行版）

> 本文档面向接手本仓库开发的工程 Agent 与人类开发者，提供从 **P0（硬伤修复）→ P1（核心体验跃升）→ P2（视觉精致与架构模块化）** 的完整需求规格、接口契约、实现指引与自动化验收标准。

---

## 1. 产品第一性原理与设计原则

**核心定位（JTBD）**：在敲代码、查资料、等编译/AI 响应的 30 秒 ~ 5 分钟碎片时间里，**零切换成本**呼出阅读抽屉读几页书，放下即无缝回到主工作流。

所有设计与实现决策必须服从以下 5 条不变量：

1. **瞬时呼出，拒绝冷启动打断**：不因短时间隐藏（如 10 分钟）销毁页面导致反复白屏重载与进度丢失。
2. **控制面分层，高频就近可达**：阅读高频动作（书架、目录、固定 Pin、明暗切换）放在抽屉顶栏；低频配置放在菜单栏或统一设置页。
3. **绝对不干扰主工作流**：严禁切换 Dock 图标（保持 `.accessory`），严禁触控板惯性连翻或劫持弹窗/长滚动，严禁在边缘角落高频误触。
4. **单一事实来源（Single Source of Truth）**：主题、Pin、目录开合、窗口尺寸、快捷键等状态在原生壳层、菜单项、WebView DOM 与 `UserDefaults` 四处严格一致。
5. **诚实统计**：阅读时长只统计真实活跃阅读，休眠/锁屏/挂机自动结算暂停。

---

## 2. 项目现状与构建约束

### 2.1 技术栈与环境
- **平台**：macOS 14.0+（`arm64` + `x86_64` Universal Binary）
- **语言与框架**：Swift 6、AppKit（`Cocoa`）、`WebKit`、`Carbon`、`SwiftUI`、`Sparkle`（P2 引入 `Charts`）
- **当前入口**：单文件 [Sources/main.swift](../Sources/main.swift)（约 1808 行）
- **构建脚本**：[build.sh](../build.sh) 与 [Makefile](../Makefile)
- **依赖目录**：`.dependencies/Sparkle`（首次由 `./scripts/fetch-sparkle.sh` 拉取）

### 2.2 关键构建与测试约束（必读）
1. **禁止破坏既有回归测试**：
   - `Tests/check-corners.py`
   - `Tests/check-height.py`
   - `Tests/check-multiscreen.py`
   - `Tests/check-catalog.py`（依赖外网访问微信读书公开页）
2. **入口点隔离规则（支持测试 Harness 与 P2 模块化）**：
   - 测试脚本会剥离顶层应用启动代码 `let app = NSApplication.shared ... app.run()` 后，将源码与测试驱动合并编译执行。
   - **在 P0 / P1 阶段**：保留 `let app = NSApplication.shared` 位于 `Sources/main.swift` 文件最末尾。
   - **在 P2-4 拆分多文件时**：
     - 将应用启动入口单独放在 `Sources/AppEntry.swift`（或保持 `Sources/main.swift` 仅含启动入口，业务拆分到 `Sources/*.swift`）。
     - 同步更新 `build.sh` 编译全部 `Sources/**/*.swift` 并链接 `-framework Charts`。
     - 同步确保 `Tests/check-corners.py`、`Tests/check-height.py`、`Tests/check-multiscreen.py`、`Tests/check-catalog.py` 改为使用 `Tests/test_harness.py` 或支持多文件编译，全部回归通过。
3. **Web 注入容错**：微信读书网页版 DOM 可能迭代，所有注入脚本不得抛出未捕获异常，元素缺失时必须安全降级。

---

## 3. 可测试契约规范（Contract Reference）

自动化测试脚本（`Tests/check-p0.py`、`Tests/check-p1.py`、`Tests/check-p2.py`）依赖以下 **公开契约** 进行验收。开发 Agent **必须严格遵守下列标识符、Key 名称与行为语义**：

### 3.1 `UserDefaults` Keys

| Key 名称 | 类型 | 默认值 | 所属任务 | 说明 |
| :--- | :--- | :--- | :--- | :--- |
| `WeReadDrawerWidth` | `Double` | `520` | 既有 | 抽屉宽度（380~1400） |
| `WeReadMaxHeightRatio` | `Double` | `1.0` | 既有 | 抽屉高度比例（0~1.0） |
| `WeReadVerticalAlignment` | `String` | `"bottom"` | 既有 | `"top"` / `"bottom"` |
| `WeReadDrawerLeft` | `Bool` | `false` | 既有 | 是否吸附左侧 |
| `WeReadThemeMode` | `String` | `"auto"` | 既有 / P0-2 | `"auto"` / `"light"` / `"dark"` |
| `WeReadReadingFontFamily` | `String` | `""` | 既有 | 正文字体 Family ID |
| `WeReadWheelPageTurnEnabled` | `Bool` | `true` | P0-3 | 是否启用滚轮/触控板翻页拦截 |
| `WeReadHoverToOpenEnabled` | `Bool` | `true` | P1-3 | 鼠标悬停边缘把手是否自动展开 |
| `WeReadHandleVerticalMode` | `String` | `"center"` | P1-3 | `"center"` / `"corner"` / `"custom"` |
| `WeReadHandleCustomYRatio` | `Double` | `0.5` | P1-3 | 自定义把手垂直比例（0.0~1.0） |
| `WeReadWebViewReleaseMinutes` | `Double` | `45` | P1-4 | 隐藏后释放 WebView 的分钟数（`0` 表示永不自动释放） |
| `WeReadShowPageTurnHUD` | `Bool` | `false`（或轻量默认，开关生效） | P1-5 | 是否显示翻页浮层提示（`false` 时 `show()` 不显示） |
| `WeReadToggleDrawerHotKey` | `[String: Int]` | `["keyCode": 1, "modifiers": 2048]` (`⌥+S`) | P2-3 | 自定义显示/隐藏快捷键 |
| `WeReadToggleThemeHotKey` | `[String: Int]` | `["keyCode": 17, "modifiers": 2048]` (`⌥+T`) | P2-3 | 自定义主题切换快捷键 |
| `WeReadDailyGoalMinutes` | `Int` | `30` | UI 方案 C | 每日阅读目标（5~240 分钟） |
| `WeReadGoalToastEnabled` | `Bool` | `true` | UI 方案 C | 当天首次达成目标时是否在抽屉底部轻提示 |
| `WeReadGoalCelebratedDay` | `String` | 无 | UI 方案 C | 已提示过的日期（`yyyy-MM-dd`），保证每天只提示一次 |

### 3.2 原生控件 `accessibilityIdentifier` 契约（用于 UI 自动化测试）

| 控件 | `accessibilityIdentifier` | 所属任务 | 行为要求 |
| :--- | :--- | :--- | :--- |
| 顶栏容器 | `drawer.topbar` | P1-1 | 高度 `36pt`，位于 `panel.contentView` 顶部 |
| 回书架按钮 | `drawer.topbar.shelf` | P1-1 | 点击调用 `goShelf()` |
| 目录按钮 | `drawer.topbar.catalog` | P1-1 | 在阅读页常驻可见（非 hover 隐藏），点击调用 `toggleCatalog()` |
| 固定窗口按钮 | `drawer.topbar.pin` | P1-1 | 点击调用 `togglePin()`，固定态视觉高亮（如 `pin.fill`） |
| 主题切换按钮 | `drawer.topbar.theme` | P1-1 | 点击调用 `toggleThemeMode()`，图标反映当前亮/暗态 |

### 3.3 关键行为与方法契约
- `AppDelegate`:
  - 实现 `NSMenuDelegate` 的 `menuWillOpen(_:)` 与 `menuDidClose(_:)`。
  - `loadSavedSettings()` 读取上述所有新增 `UserDefaults` Key（当 Key 未设置时采用默认值）。
  - 接收 `NSWorkspace.willSleepNotification` 与 `NSWorkspace.screensDidSleepNotification` 立即结算当前阅读会话时长。
- `WeReadWebView`:
  - `scrollWheel(with:)` 在 `momentumPhase != []`、或 `WeReadWheelPageTurnEnabled == false`、或 `isCatalogOpen == true`、或 `canTurnPage?() != true` 时不得触发 `onScrollPage`。
- `WeReadPanel`:
  - `cancelOperation(_:)` 在 `webView?.isCatalogOpen == true` 时仅关闭目录而不隐藏抽屉；再次调用才隐藏抽屉。

---

## 4. 分阶段开发任务清单

> **执行纪律**：严格按 `P0 → P1 → P2` 顺序推进；每完成一个阶段，必须运行对应自动化测试脚本与回归测试，全绿后再进入下一阶段。

---

### Phase P0：修复体验硬伤与状态撕裂

#### Task P0-1：修复状态栏菜单交互悖论与菜单同步
- **现状问题**：
  1. `Sources/main.swift:571-572, 663` 同时设置了 `button.action = #selector(toggleDrawer)` 和 `statusItem.menu = menu`，AppKit 下前者无效。
  2. `Sources/main.swift:1070-1084` 在点击状态栏展开菜单或点击统计看板窗口时触发 `scheduleHideIfNeeded()`，抽屉立刻收起，导致用户无法一边看抽屉一边调整宽度/高度/主题，也无法直接点“固定窗口”。
  3. `Sources/main.swift:590-593` 在 `LSUIElement` 菜单中设置了 `keyEquivalent: "s"` / `"p"`，菜单上同时显示 `(⌥+S)` 和 `⌘S`，造成误导。
  4. `Sources/main.swift:1657-1683` `menuWillOpen(_:)` 同步了位置、主题、高度的勾选态，但遗漏了「抽屉宽度预设」与「开机自启动」。
- **实现要求**：
  1. 在 `AppDelegate` 增加 `private var isStatusMenuOpen = false`，在 `menuWillOpen(_:)` 中设为 `true`，新增 `menuDidClose(_:)` 设为 `false`。
  2. `scheduleHideIfNeeded()` 增加豁免条件：
     - 若 `isStatusMenuOpen == true`，直接 `return`，不隐藏抽屉；
     - 若点击落在 `statsWindowController?.window` 可见区域内，直接 `return`（与 `readingFontWindowController` 一致）。
  3. 状态栏菜单交互优化（二选一，推荐方案 A）：
     - **方案 A（推荐）**：不直接绑定 `statusItem.menu`，在按钮上监听 `sendAction(on: [.leftMouseUp, .rightMouseUp])`：左键直接 `toggleDrawer()`，右键通过 `statusItem.popUpMenu(menu)` 弹出菜单（或 `statusItem.menu` 仅在右键时临时挂载并在 `menuDidClose` 清空）。注意：为兼容测试与既有引用，保留 `var statusMenu: NSMenu!` 并在 `statusItem.menu` 或测试访问时确保菜单可检索（如果采用方案 A，测试若读取 `statusItem.menu` 可能为 nil，请保持 `statusItem.menu = menu` **或**在 `menuWillOpen` 正常工作，推荐使用 **方案 B** 或保留兼容属性——**注意：为保证 `Tests/check-p0.py` 与旧代码通过 `statusItem.menu` 访问菜单，请保持 `statusItem.menu = menu` 赋值，或将状态菜单保存在 `statusItem.menu` 并在 `menuWillOpen` 中抑制自动隐藏**）。
     - **结论**：保留 `statusItem.menu = menu`，核心解决「展开菜单不收起抽屉」问题，确保菜单内任何预览调节（宽度、高度、主题、角落）均实时可见。
  4. 移除状态栏菜单项上与全局快捷键冲突的 `keyEquivalent`（将 `"显示/隐藏抽屉 (⌥+S)"`、`"固定窗口 (阻止自动隐藏)"` 的 `keyEquivalent` 改为空字符串 `""`）。
  5. 在 `menuWillOpen(_:)` 中补齐：
     - 同步「抽屉宽度预设」子菜单每一项的 `.state`（`abs(drawerWidth - CGFloat(item.tag)) < 1.0 ? .on : .off`）；
     - 同步「开机自启动」和「固定窗口」的 `.state`。
- **验收命令**：`python3 Tests/check-p0.py --only p0_1`

---

#### Task P0-2：修复 `⌥+T` 主题切换状态撕裂
- **现状问题**：
  - `Sources/main.swift:1191-1218` 的 `toggleThemeMode()` 若在阅读页找到了官方主题按钮，只执行 `btn.click()` 便返回，未更新 `self.themeMode`、`UserDefaults("WeReadThemeMode")`、`panel.appearance`、`panel.backgroundColor` 和菜单勾选状态。下次 `showDrawer()` 完成动画调用 `applyCurrentTheme()` 时会被旧值强行覆盖回原主题。
- **实现要求**：
  1. 重写 `toggleThemeMode()`：统一先计算目标模式 `let nextMode: ThemeMode = isEffectiveDark() ? .light : .dark`。
  2. 更新 `self.themeMode = nextMode` 并立即持久化 `UserDefaults.standard.set(nextMode.rawValue, forKey: "WeReadThemeMode")`。
  3. 统一调用 `self.applyCurrentTheme()`，同时刷新 `panel.appearance`、`webView?.appearance`、`panel.backgroundColor`、顶栏样式以及网页主题（DOM 按钮或 Vuex Store）。
  4. 同步刷新顶栏主题按钮图标（与 P1-1 衔接）。
- **验收命令**：`python3 Tests/check-p0.py --only p0_2`

---

#### Task P0-3：修复滚轮/触控板翻页劫持、惯性连翻与双倍跳动
- **现状问题**：
  1. `Sources/main.swift:232-254` `handlePreciseScroll` 未过滤 `event.momentumPhase`，触控板快速轻扫后的惯性阶段可能超过 `0.24s` 重置窗口触发二次翻页。
  2. `Sources/main.swift:205-230` 只要 URL 在 `/web/reader/` 就无条件劫持所有滚动，破坏微信读书「上下滚动模式」以及笔记/想法/书评等浮层弹窗内部滚动。
  3. `Sources/main.swift:1043-1067` `flipPage()` 找不到“下一页”按钮时，**同时**派发了 `ArrowRight` 键盘事件 **和** `window.scrollBy`，导致分页模式下多余位移。
- **实现要求**：
  1. 新增配置开关 `WeReadWheelPageTurnEnabled`（默认 `true`），状态栏菜单/设置中可切换，并在 `WeReadWebView` 上暴露 `var isWheelPageTurnEnabled: Bool = true`。
  2. `handlePreciseScroll(_:)` 第一行即拦截惯性事件：`guard event.momentumPhase.isEmpty else { return }`；仅当手指真实触摸阶段（`.began` / `.changed`）累计位移；在 `.ended` / `.cancelled` 时重置手势状态。
  3. 仅在阅读器处于分页模式且无浮层弹窗打开时触发翻页：
     - 在 `WeReadWebView` 中维护 `var isScrollOverlayActive = false` 或 `var isPaginatedReader = true`，通过页面注入的轻量事件监听（或在滚轮拦截前根据页面模式判断：若为上下滚动模式且用户未强制开启，放行原生滚动；检测 `.readerNotePanel, .readerSearch, .wr_mask, .reader_dialog` 等浮层可见时放行滚动）。
     - 在非分页滚动模式下，允许用户自由平滑滚动阅读，或通过点击底栏/快捷键翻章。
  4. 修复 `flipPage(forward:)` JS 逻辑：改为严格互斥分支：
     - 优先级 1：查找可见的「下一页 / 上一页」按钮并点击 -> `return 'clicked'`；
     - 优先级 2：若存在横向分页容器（`.wr_horizontalReader`），仅派发 `ArrowRight` / `ArrowLeft` 键盘事件 -> `return 'key'`，**绝不再额外执行 `window.scrollBy`**；
     - 优先级 3：长滚动模式下才执行 `window.scrollBy` -> `return 'scroll'`。
- **验收命令**：`python3 Tests/check-p0.py --only p0_3`

---

#### Task P0-4：消除打开次级窗口时的 Dock 图标闪烁跳动
- **现状问题**：
  - `Sources/main.swift:1438, 1501, 1653` 在打开/关闭统计看板与字体选择器时来回切换 `NSApp.setActivationPolicy(.regular)` 和 `.accessory`，导致 macOS Dock 栏跳动、顶部应用菜单栏闪烁切换。
- **实现要求**：
  1. 删除 `openStatsDashboard()`、`openReadingFontPicker()` 和 `windowWillClose(_:)` 中所有 `NSApp.setActivationPolicy(.regular)` 调用，应用全生命周期保持 `.accessory`。
  2. 打开次级窗口时使用 `NSApp.activate(ignoringOtherApps: true)` + `window.makeKeyAndOrderFront(nil)`，确保窗口置前并能正常响应文本输入（如字体搜索框）与快捷键（`⌘W` 关闭窗口）。
  3. 验证 `window.level` 合理（如 `.floating` 或常规层但能正确置前于当前工作窗口），且在字体选择器的 `TextField` 内输入中文/英文正常。
- **验收命令**：`python3 Tests/check-p0.py --only p0_4`

---

### Phase P1：核心微阅读体验跃升

#### Task P1-1：重塑抽屉顶栏（就近高频控制 + 背景无缝融合 + 边界描边）
- **目标**：把被浪费的 `36px` 顶部区域升级为克制、融合、原生手感的微阅读控制条。
- **实现要求**：
  1. **顶栏容器**（`accessibilityIdentifier = "drawer.topbar"`，高度 `36pt`）：
     - 中间区域保留拖拽移动能力（拖拽到屏幕任意一角吸附）。
     - 左侧放置低对比度图标按钮：
       - `书架`（SF Symbol `books.vertical`，`accessibilityIdentifier = "drawer.topbar.shelf"`，toolTip `"回到书架"`，触发 `goShelf()`）。
       - `目录`（SF Symbol `list.number`，`accessibilityIdentifier = "drawer.topbar.catalog"`，toolTip `"当前书籍目录"`，触发 `toggleCatalog()`）——在阅读页 `/web/reader/` **常驻显示**（不再藏于隐形热区），非阅读页自动隐藏。
     - 右侧放置低对比度图标按钮：
       - `固定窗口`（SF Symbol `pin` / `pin.fill`，`accessibilityIdentifier = "drawer.topbar.pin"`，toolTip `"固定窗口"`，触发 `togglePin()`，固定态用主题强调色或 `.labelColor` 高亮）。
       - `明暗切换`（SF Symbol `moon` / `sun.max`，`accessibilityIdentifier = "drawer.topbar.theme"`，toolTip `"切换亮/暗色主题 (⌥+T)"`，触发 `toggleThemeMode()`）。
     - **视觉克制**：按钮平时 `alphaValue = 0.55`（固定态 Pin 保持 `0.95` 以清晰传达锁定状态），鼠标进入顶栏时以 `0.15s` 动画平滑提亮至 `1.0`。
  2. **顶栏与正文无缝融合**：
     - 在网页加载完成及主题切换后，执行轻量 JS 读取 `getComputedStyle(document.body).backgroundColor`（若透明则回退 `document.documentElement`），将解析出的 `NSColor` 应用到顶栏背景与 `panel.backgroundColor`。
     - 顶栏底部绘制一条 `0.5pt` 的微弱分割线（`NSColor.separatorColor.withAlphaComponent(0.35)`）。
  3. **深色桌面边界清晰度**：
     - 给抽屉内侧边缘（贴近屏幕内容区的那一侧）加 `0.5pt` 内描边（暗色模式 `white @ 12%`，亮色模式 `black @ 8%`），避免暗色抽屉叠在深色 IDE 上融成一团。
- **验收命令**：`python3 Tests/check-p1.py --only p1_1`

---

#### Task P1-2：`Esc` 分层关闭与目录外点击自动收起
- **现状问题**：
  - 打开目录后按 `Esc` 直接关掉整个抽屉；点击目录外正文空白区域不关闭目录；抽屉贴左侧时目录样式仍硬编码 `right: 12px`。
- **实现要求**：
  1. 修改 `WeReadPanel.onEscapePressed` 处理逻辑：
     - 若 `webView?.isCatalogOpen == true`：仅调用 `closeCatalog()`（关闭目录并将 `isCatalogOpen = false`），**不隐藏抽屉**。
     - 否则：调用 `hideDrawer()`。
  2. 目录展开时，在网页中监听目录外点击事件（`document.addEventListener('click', ...)`，若点击目标不在 `.readerCatalog` 内且目录正处于展开态），自动隐藏 `.readerCatalog`、清理 `data-drawer-catalog-open` 并通过 `window.webkit.messageHandlers.catalogClosed.postMessage(null)` 通知原生端。
  3. 目录定位自适应 `isLeft`：通过给 `document.documentElement.dataset.drawerSide = isLeft ? "left" : "right"` 同步方向，CSS 根据方向决定贴左或贴右弹出（默认保持 `12px` 边距且不超出视口宽度）。
- **验收命令**：`python3 Tests/check-p1.py --only p1_2`

---

#### Task P1-3：边缘把手防误触定位、悬停开关与呼吸微动效
- **现状问题**：
  - 把手默认死贴屏幕最底角/最顶角（易与 macOS 触发角、Dock、IDE 底栏冲突），悬停 `0.3s` 强制弹开不可关闭，纯灰单色无描边且 hover 尺寸瞬切跳变。
- **实现要求**：
  1. 新增偏好项 `WeReadHoverToOpenEnabled`（默认 `true`），在菜单栏/设置中可勾选切换；关闭时 `HandleView.mouseEntered` 仅做视觉高亮，不触发 `onHoverOpen`。
  2. 把手垂直位置支持 `WeReadHandleVerticalMode`（`"center"` / `"corner"` / `"custom"`，默认 `"center"`）：
     - 兼容既有四角吸附（`Tests/check-corners.py` 和 `Tests/check-multiscreen.py` 中对 `snapDrawer` / `setCorner` 后的把手检查：注意查看 `Tests/check-corners.py:43` 仅检查 X 轴对齐与在 `visibleFrame` 内，但 `Tests/check-multiscreen.py:32` 检查了初始 `handle.panel.frame.minY == handle.screen.visibleFrame.minY`！）。
     - **重要兼容约定**：
       - 为不破坏既有 `Tests/check-multiscreen.py`（除非同步更新该测试），如果保持默认 `"center"`，需同步更新 `Tests/check-multiscreen.py:32` 的断言为 `screen.visibleFrame.contains(handle.panel.frame)`；或在 `WeReadHandleVerticalMode == "center"` 时将把手居中于 `visibleFrame.midY - handleHeight / 2`，并允许沿屏幕边缘拖动记录 `WeReadHandleCustomYRatio`。**本手册要求默认使用 `"center"` 并同步更新 `Tests/check-multiscreen.py` 中写死的 `minY` 断言为包含性断言（同时保留 X 贴边断言）**。
  3. **视觉与动效升级**：
     - 给胶囊增加极细双层对比描边（暗色外晕 + 亮色微边），确保浅色/深色/灰色窗口边缘都清晰可见。
     - Hover 时通过 `CALayer` 或 `NSAnimationContext` 实现 `0.15s` 平滑呼吸缩放动画，替换瞬切跳变。
- **验收命令**：`python3 Tests/check-p1.py --only p1_3`

---

#### Task P1-4：智能 WebView 内存驻留策略 + 有效阅读心跳计时
- **现状问题**：
  - 隐藏 10 分钟即销毁 WebView 导致碎片阅读频繁白屏重载；统计计时把挂机/休眠时间全部算作专注阅读。
- **实现要求**：
  1. **WebView 内存驻留**：
     - 读取 `WeReadWebViewReleaseMinutes`（默认 `45` 分钟；若为 `0` 则禁用定时销毁）。
     - 暴露只读属性 `var webViewReleaseInterval: TimeInterval` 供测试与设置页读取。
     - 注册系统内存压力监听 `DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)`：当抽屉处于隐藏态且系统发出内存警告时提前释放 WebView。
     - 释放前调用 `webView.takeSnapshot(with: nil)` 保存轻量快照并在下次 `resumeWebView()` 期间作为占位图垫底，待 `didFinish` 后淡出移除。
  2. **有效阅读心跳计时**：
     - 引入活跃心跳机制：记录 `lastReadingActivityTime`（打开抽屉、翻页、滚轮、点击面板内均刷新活跃时间戳）。
     - 超过 `180` 秒（3 分钟）无阅读交互时视为进入空闲态，不再累计后续挂机时长（结算截至 `lastReadingActivityTime + 180s` 或最后活跃时刻）。
     - 监听 `NSWorkspace.shared.notificationCenter` 的 `NSWorkspace.willSleepNotification` 与 `NSWorkspace.screensDidSleepNotification`，收到后立即调用 `recordSessionTime()` 结算并清空 `currentSessionStartTime`，唤醒后若有新交互再开启新会话。
- **验收命令**：`python3 Tests/check-p1.py --only p1_4`

---

#### Task P1-5：轻量化翻页提示 HUD 与 README 文档对齐
- **现状问题**：
  - `PageTurnFeedbackView`（`148×48`）体积过大遮挡正文底部两行，停留 0.62s + 渐出近 1 秒；SF Symbol 未着色适配暗色模式；`README.md` 写了未实现的 `⌥+PageUp/PageDown` 和「移出离开收起」。
- **实现要求**：
  1. 新增配置开关 `WeReadShowPageTurnHUD`（默认 `false`，或极简模式可控），在 `PageTurnFeedbackView.show(direction:)` 开头检查开关，为 `false` 时直接 `isHidden = true; return`。
  2. 重做 `PageTurnFeedbackView` 视觉：
     - 缩小为紧凑毛玻璃微胶囊（宽度 `<= 104pt`，高度 `<= 34pt`），使用 `NSVisualEffectView(material: .hudWindow)` 或动态语义色，正确配置 SF Symbol 模板着色（`.labelColor`）与基于 `size()` 计算的居中排版，停留时间缩短至 `0.35s`。
  3. 同步更新 [README.md](../README.md)：
     - 移除或诚实标注未实现的特性（或者如果实现 `⌥+PageUp`/`⌥+PageDown` 全局翻页则补充对应实现与测试），确保文档与软件行为 100% 一致。
- **验收命令**：`python3 Tests/check-p1.py --only p1_5`

---

### Phase P2：视觉精致度、高阶能力与架构模块化

#### Task P2-1：Swift Charts 重构统计看板 + 品牌视觉统一
- **现状问题**（对照 [Resources/stats_board.png](../Resources/stats_board.png)）：
  - 亮色模式卡片和窗口底色融为一体；`0m` 标签浮在柱图顶端形成视觉断裂；底部大段留白；时间超过 60 分钟仍只显示“600 分钟”；菜单栏使用 Emoji `📊`；视觉色彩未延续 [AppIcon.png](../Resources/AppIcon.png) 的深青/墨绿书卷气质。
- **实现要求**：
  1. **菜单栏规范化**：移除 `statsMenuItem` 标题中的 Emoji `📊`，改用 SF Symbol 模板图标 `NSImage(systemSymbolName: "chart.bar", accessibilityDescription: "阅读统计")`。
  2. **品牌主色调**：提取与 AppIcon 一致的品牌深青色（如 `Color(red: 0.08, green: 0.36, blue: 0.38)` / 暗色模式提亮版 `Color(red: 0.24, green: 0.68, blue: 0.66)`）作为看板主强调色。
  3. **卡片与布局**：
     - 统计卡片使用 `Color.primary.opacity(0.04)`（暗色 `Color.white.opacity(0.06)`）填充 + `0.5pt` `Color.primary.opacity(0.08)` 描边，亮暗模式边界清晰。
     - 窗口高度收紧至约 `390~420pt`（宽 `440pt`），消除底部大片空洞。
  4. **新增指标与格式化**：
     - 实现时长格式化工具函数 `formatReadingDuration(minutes: Int) -> String`：`< 60` 返回 `"\(m) 分钟"`；`>= 60` 返回 `"\(h) 小时 \(m) 分钟"`（整点返回 `"\(h) 小时"`）。
     - 实现连续阅读天数计算 `calculateReadingStreak(dailySeconds: [String: Double], referenceDate: Date) -> Int`：统计截至今天（若今天尚未阅读但昨天有阅读，按连续中计入或清晰区分）的连续有效阅读天数（当日 `>= 60` 秒计 1 天）。
     - 看板增加「连续阅读 X 天」与「近 7 天日均」摘要。
  5. **Swift Charts 柱状图**：
     - `import Charts`（同步在 `build.sh` 与测试脚本链接 `-framework Charts`），使用 `Chart` + `BarMark` 绘制近 7 天阅读趋势，数值标注紧贴柱顶，支持鼠标悬浮显示当日分钟数与打开次数。
- **验收命令**：`python3 Tests/check-p2.py --only p2_1`

---

#### Task P2-2：正文字体选择器升级（中文过滤 + 中英数混排预览 + 双击应用）
- **实现要求**：
  1. 在 `ReadingFontFamily` 上增加 `let supportsChinese: Bool` 属性与过滤方法 `static func available(chineseOnly: Bool = false) -> [ReadingFontFamily]`：
     - 使用 `CTFontCopyCharacterSet(ctFont)` 检查是否包含典型中文字符（如 `"书"` U+4E66、`"读"` U+8BFB、`"风"` U+98CE），同时具备才标记 `supportsChinese = true`。
  2. 在 `ReadingFontPicker` 顶部搜索栏旁增加 Toggle「仅中文字体」（默认开启），大幅降低选字成本。
  3. 预览文本改为中英数混排：`"风起时，读一页书。Reading 2026"`，并展示字号清晰的正文排版感。
  4. 支持双击列表项直接触发 `onApply`；按回车键也立即应用。
- **验收命令**：`python3 Tests/check-p2.py --only p2_2`

---

#### Task P2-3：自定义全局快捷键与统一偏好设置窗口
- **实现要求**：
  1. 支持持久化自定义全局快捷键：
     - `WeReadToggleDrawerHotKey`（默认 `⌥+S`）
     - `WeReadToggleThemeHotKey`（默认 `⌥+T`）
     - 修改后先 `UnregisterEventHotKey` 旧快捷键再重新注册新快捷键；注册失败时给出明确提示并回滚。
  2. 新增原生 SwiftUI「偏好设置…」窗口（`NSWindow`，保持 `.accessory` 策略不闪 Dock），将分散的配置统一收纳为清晰分组：
     - **通用**：开机自启动、自定义快捷键、WebView 内存保留时间（15 / 30 / 45 / 60 分钟 / 常驻）
     - **抽屉与交互**：宽度预设、高度预设、位置、把手模式（居中 / 角落）、悬停自动展开、滚轮翻页、翻页浮层提示
     - **外观**：主题模式、正文字体快捷入口
  3. 保留状态栏菜单中的最高频操作（显示/隐藏、固定、统计概览、回书架、偏好设置…、检查更新…、退出），大幅瘦身菜单层级。
- **验收命令**：`python3 Tests/check-p2.py --only p2_3`

---

#### Task P2-4：拆分 `Sources/main.swift` 并抽离 Web 注入资源
- **现状问题**：1808 行全部挤在一个文件，Web CSS/JS 内联字符串难以维护与审查。
- **推荐目录结构**：
  ```text
  Sources/
  ├── AppEntry.swift              # 仅包含 NSApplication 启动代码（测试时自动排除）
  ├── AppDelegate.swift           # 应用生命周期、协调器
  ├── Models/
  │   ├── Preferences.swift       # UserDefaults 读写与枚举定义
  │   ├── ReadingStats.swift      # 心跳计时、Streak、时长格式化
  │   └── HotKeyManager.swift     # Carbon 全局快捷键管理
  ├── Drawer/
  │   ├── WeReadPanel.swift       # 抽屉窗口与分层 Esc
  │   ├── DrawerTopBarView.swift  # 集成顶栏（书架/目录/Pin/主题/拖拽）
  │   ├── HandlePanel.swift       # 边缘把手与呼吸动效
  │   ├── ResizeHandleView.swift  # 宽度拖拽条
  │   └── PageTurnFeedbackView.swift
  ├── Web/
  │   ├── WeReadWebView.swift     # 滚轮/触控板手势过滤
  │   └── WebScriptLoader.swift   # 加载注入 CSS/JS 脚本
  └── Views/
      ├── StatsDashboardView.swift
      ├── ReadingFontPicker.swift
      └── PreferencesView.swift
  Resources/
  └── WebScripts/
      ├── clean.css
      ├── theme.js
      ├── flip-page.js
      ├── catalog.js
      └── reading-font.js
  ```
- **构建与测试适配**：
  1. 更新 [build.sh](../build.sh)：
     - 用 `find Sources -name '*.swift' | sort` 传入 `swiftc`；
     - 添加 `-framework Charts`；
     - 复制 `Resources/WebScripts` 到 `${OUTPUT_DIR}/Contents/Resources/WebScripts`（同时保留无 Bundle 运行时从源码目录或内联回退的能力，确保 `swiftc` 单二进制测试模式也能正常加载脚本！）。
  2. 更新既有测试脚本（`check-corners.py`、`check-height.py`、`check-multiscreen.py`、`check-catalog.py`）复用 `Tests/test_harness.py` 的多文件编译能力。
- **验收命令**：`python3 Tests/check-p2.py --only p2_4 && python3 Tests/run-all.py --phase all`

---

## 5. 自动化测试体系使用说明

本项目提供统一的 Python + `swiftc` 原生测试体系（无需 Xcode 工程即可直接编译运行真实 AppKit/WebKit/SwiftUI 代码）：

| 脚本 | 覆盖范围 | 网络依赖 |
| :--- | :--- | :--- |
| [Tests/run-all.py](../Tests/run-all.py) | 统一调度器，支持分阶段与 JSON 输出 | 默认离线 |
| [Tests/test_harness.py](../Tests/test_harness.py) | 共享编译/运行/UserDefaults 隔离框架 | 离线 |
| [Tests/check-corners.py](../Tests/check-corners.py) | 回归：四角吸附、菜单、拖拽边、恢复 | 离线 |
| [Tests/check-height.py](../Tests/check-height.py) | 回归：高度预设、原生缩放、持久化 | 离线 |
| [Tests/check-multiscreen.py](../Tests/check-multiscreen.py) | 回归：多屏把手、共享抽屉、显示器变化 | 离线 |
| [Tests/check-catalog.py](../Tests/check-catalog.py) | 回归 E2E：真实微信读书目录交互与截图 | **需外网** |
| [Tests/check-p0.py](../Tests/check-p0.py) | P0-1 ~ P0-4 全量自动化验收 | 离线 |
| [Tests/check-p1.py](../Tests/check-p1.py) | P1-1 ~ P1-5 全量自动化验收 | 离线 |
| [Tests/check-p2.py](../Tests/check-p2.py) | P2-1 ~ P2-4 全量自动化验收（含构建校验） | 离线 |
| [Tests/check-ui.py](../Tests/check-ui.py) | UI 方案 C：每日目标、最长连续、达成提示、菜单摘要、顶栏进度、清单式目录 | 离线 |

### 常用命令
```bash
# 仅跑既有回归测试
python3 Tests/run-all.py --phase regression

# 按阶段验证（开发完对应阶段后执行）
python3 Tests/run-all.py --phase p0
python3 Tests/run-all.py --phase p1
python3 Tests/run-all.py --phase p2

# 运行全量离线测试 + 输出机器可读 JSON（推荐给 Agent 使用）
python3 Tests/run-all.py --phase all --json

# 单独调试某一个任务用例
python3 Tests/check-p0.py --only p0_2
python3 Tests/check-p1.py --only p1_1

# 完整构建 + 含在线目录 E2E 的发布前终验
./build.sh && python3 Tests/run-all.py --phase all --include-live
```

---

## 6. Agent 开发交接 SOP

给接手开发的 Agent 的标准工作流：

1. **先跑基线**：执行 `python3 Tests/run-all.py --phase all` 确认既有回归全绿，并观察目标阶段的红灯项。
2. **小步提交**：每完成一个 Task（如 `P0-1`）或一个 Phase，立即运行对应 `--only` 测试和 `regression`，确认零回归后再提交一次清晰 commit（如 `fix(menu): pause auto-hide while status menu is open`）。
3. **不要篡改测试断言来凑绿**：除非本手册明确标注（如 P1-3 更新 `check-multiscreen.py` 的 `minY` 断言），否则测试红灯代表契约或行为尚未满足，必须修代码而非删测试。
4. **注意 `UserDefaults` 隔离**：`test_harness.py` 已自动在测试前后备份和还原所有 `WeRead*` 键，但在手工运行调试 App 时注意检查偏好重置情况。
5. **最终交付检查清单**：
   - [ ] `python3 Tests/run-all.py --phase all` 全绿
   - [ ] `./build.sh` 成功产出 Universal Binary 且 `codesign --verify --deep --strict build/WeReadDrawer.app` 通过
   - [ ] 实机视觉抽检：亮色/暗色下的抽屉顶栏融合度、边缘描边、统计看板对比度、字体选择器中文筛选
   - [ ] `README.md` 与实际快捷键/功能完全一致
