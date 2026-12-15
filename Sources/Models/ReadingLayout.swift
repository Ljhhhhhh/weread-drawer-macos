import Foundation

/// 未自定义时，保留原书字号、行高与按窗口宽度计算的页边距。
struct ReadingLayout: Equatable {
    static let key = "WeReadReadingLayout"
    var size = 18
    var leading = 19  // 行高倍数 × 10
    var margin = 0
    var customType = false

    init(_ saved: [String: Int] = [:]) {
        if let size = saved["size"], let leading = saved["leading"],
           (14...28).contains(size), (14...24).contains(leading) {
            self.size = size
            self.leading = leading
            customType = true
        }
        if let margin = saved["margin"], (16...72).contains(margin) { self.margin = margin }
    }

    static func automaticMargin(_ width: Int) -> Int {
        width <= 450 ? 24 : width <= 560 ? 32 : width <= 720 ? 44 : 60
    }

    var settings: [String: Int] {
        var values = customType ? ["size": size, "leading": leading] : [:]
        if margin > 0 { values["margin"] = margin }
        return values
    }
}
