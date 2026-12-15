import Cocoa

/// 只保存本机最近打开的书名和书籍标识。章节定位、搜索参数和账号信息不进入历史。
struct RecentBooks {
    struct Book: Codable, Equatable {
        let id: String
        let title: String

        var url: URL? {
            guard !id.isEmpty, id.count <= 256,
                  id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }) else { return nil }
            return URL(string: "https://weread.qq.com/web/reader/" + id)
        }
    }

    static let key = "WeReadRecentBooks"
    private let defaults: UserDefaults
    private(set) var books: [Book]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let data = defaults.data(forKey: Self.key) ?? Data()
        let stored = (try? JSONDecoder().decode([Book].self, from: data)) ?? []
        books = Array(stored.filter { $0.url != nil && !$0.title.isEmpty }.prefix(5))
    }

    static func id(for url: URL?) -> String? {
        guard let url, url.scheme == "https", url.host == "weread.qq.com",
              url.path.hasPrefix("/web/reader/"), url.pathComponents.count == 4 else { return nil }
        let id = String(url.lastPathComponent.prefix { $0 != "k" })
        return Book(id: id, title: "").url == nil ? nil : id
    }

    mutating func record(url: URL, title: String) {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let id = Self.id(for: url), !title.isEmpty, title != "微信读书" else { return }
        let book = Book(id: id, title: String(title.prefix(160)))
        guard books.first != book else { return }
        books.removeAll { $0.id == id }
        books.insert(book, at: 0)
        books = Array(books.prefix(5))
        defaults.set(try? JSONEncoder().encode(books), forKey: Self.key)
    }

    mutating func clear() {
        books.removeAll()
        defaults.removeObject(forKey: Self.key)
    }
}

extension AppDelegate {
    func recentMenu() -> NSMenu {
        let menu = NSMenu(title: "最近阅读")
        let current = RecentBooks.id(for: webView?.url ?? suspendedURL)
        for book in recentBooks.books {
            let title = book.title.count > 24 ? String(book.title.prefix(23)) + "…" : book.title
            let item = menu.addItem(withTitle: title, action: #selector(openRecentBook(_:)), keyEquivalent: "")
            item.target = self
            item.toolTip = book.title
            item.representedObject = book.id
            item.state = book.id == current ? .on : .off
        }
        if !menu.items.isEmpty {
            menu.addItem(.separator())
            menu.addItem(withTitle: "清空最近阅读列表", action: #selector(clearRecentBooks), keyEquivalent: "").target = self
        }
        return menu
    }

    @objc func clearRecentBooks() {
        clearedBookID = RecentBooks.id(for: webView?.url)
        recentBooks.clear()
    }

    func rememberCurrentBook() {
        guard panel?.isVisible == true, hasReadableContent, let url = webView?.url,
              let title = topBar?.dragView.bookTitle, let id = RecentBooks.id(for: url),
              id != clearedBookID else { return }
        clearedBookID = nil
        recentBooks.record(url: url, title: title)
    }

    @objc func openRecentBook(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String,
              let url = recentBooks.books.first(where: { $0.id == id })?.url else { return }
        if RecentBooks.id(for: webView?.url ?? suspendedURL) == id {
            showDrawer()
            return
        }
        navigateFromReader(to: url)
    }

    /// 离开前让阅读器提交位置。异步完成后再次核对来源，避免覆盖随后发起的跳转。
    func navigateFromReader(to destination: URL) {
        let request = UUID()
        pendingBookSwitch = request
        let source = webView?.url
        let open = { [weak self] in
            guard let self, self.pendingBookSwitch == request else { return }
            self.pendingBookSwitch = nil
            guard self.webView?.url == source else { return }
            self.cancelLoadingRecoveryCheck()
            self.recordSessionTime()
            self.hasReadableContent = false
            self.positionToRestore = nil
            self.deferredLoginLoad = false
            if self.webView == nil {
                self.suspendedURL = nil
                self.suspendedSnapshot = nil
                self.suspendedPosition = []
                self.setupWebView()
            }
            self.webView?.readerProgressSync = .idle
            self.webView?.load(URLRequest(url: destination))
            if !self.panel.isVisible { self.showDrawer() }
        }
        if RecentBooks.id(for: source) == nil || webView?.readerProgressSync == .confirmed {
            open()
        } else {
            syncReaderProgressOnHide(completion: open)
            // 网页同步可能永远没有回调。过期请求由 UUID 和来源 URL 双重校验。
            DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: open)
        }
    }
}
