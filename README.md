# WeRead Drawer

把微信读书放在 Mac 屏幕边缘。工作间隙展开读几页，读完收回把手。

[下载最新版](https://github.com/Ljhhhhhh/weread-drawer-macos/releases/latest) · macOS 14 或更新版本 · 支持 Apple Silicon 和 Intel

<p align="center">
  <img src="docs/screenshots/reader-catalog.png" width="448" alt="贴边阅读抽屉，《道德经》的章节目录已打开" />
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/menu-dark.png" />
    <img src="docs/screenshots/menu-light.png" width="300" alt="状态栏菜单，显示阅读目标和当前抽屉设置" />
  </picture>
</p>

## 安装与使用

1. 在发布页下载 DMG，将 **WeReadDrawer** 拖入「应用程序」后打开。
2. 按 **⌥ S** 展开抽屉，按微信读书页面提示扫码登录。再次按 **⌥ S** 收起。
3. 从状态栏菜单调整抽屉宽度、高度和位置，或打开「偏好设置…」自定义快捷键、字体和阅读目标。

应用尚未经过 Apple 公证。若 macOS 阻止首次打开，请在确认下载来源后前往「系统设置 → 隐私与安全性」允许打开。已安装的用户可从状态栏菜单选择「检查更新…」。

## 常用操作

| 想做什么 | 怎么操作 |
| --- | --- |
| 让抽屉留在屏幕上 | 点击顶栏或状态栏菜单的「固定窗口」 |
| 查看目录或收起抽屉 | 从阅读顶栏打开目录。**Esc** 先关闭已打开的目录，再按一次收起抽屉 |
| 切换浅色和深色 | 按 **⌥ T**，或在状态栏菜单选择「外观主题」 |
| 查看阅读时长和打卡 | 在状态栏菜单顶部查看今日进度，点击摘要打开统计看板 |

## 从源码运行

安装 Xcode Command Line Tools 后，在项目目录运行 `make run`。首次构建会下载 Sparkle。

[发布指南](docs/releasing.md) · [MIT 许可证](LICENSE)
