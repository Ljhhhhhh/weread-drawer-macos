import Foundation

/// 加载注入网页的 CSS/JS 资源（Resources/WebScripts）。
///
/// 查找顺序：App Bundle → `WEREAD_REPO_ROOT` 环境变量 → 当前工作目录 → 源码目录。
/// 后三者让 `swiftc` 直接编译的单二进制（测试 Harness、调试运行）无需 Bundle 也能加载脚本。
/// 全部缺失时返回空字符串并记录日志，注入点按空脚本安全降级。
enum WebScriptLoader {
    static let directoryName = "WebScripts"
    private nonisolated(unsafe) static var cache: [String: String] = [:]
    private static let lock = NSLock()

    static func source(_ name: String) -> String {
        lock.lock()
        defer { lock.unlock() }
        if let cached = cache[name] { return cached }
        for url in candidateURLs(for: name) {
            if let text = try? String(contentsOf: url, encoding: .utf8) {
                cache[name] = text
                return text
            }
        }
        NSLog("[WeReadDrawer] 未找到网页脚本资源: %@", name)
        return ""
    }

    static func candidateURLs(for name: String) -> [URL] {
        var urls: [URL] = []
        if let url = Bundle.main.url(forResource: name, withExtension: nil, subdirectory: directoryName) {
            urls.append(url)
        }
        var roots: [URL] = []
        if let root = ProcessInfo.processInfo.environment["WEREAD_REPO_ROOT"], !root.isEmpty {
            roots.append(URL(fileURLWithPath: root))
        }
        roots.append(URL(fileURLWithPath: FileManager.default.currentDirectoryPath))
        // Sources/Web/WebScriptLoader.swift → 仓库根目录
        roots.append(URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent())
        for root in roots {
            urls.append(root.appendingPathComponent("Resources").appendingPathComponent(directoryName).appendingPathComponent(name))
        }
        return urls
    }
}
