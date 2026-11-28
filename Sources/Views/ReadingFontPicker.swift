import Cocoa
import CoreText
import SwiftUI

struct ReadingFontFamily: Identifiable {
    let id: String
    let name: String
    /// 同时包含「书」「读」「风」三个常用汉字才视为中文字体。
    let supportsChinese: Bool

    static let chineseProbe: [UTF32Char] = [0x4E66, 0x8BFB, 0x98CE]

    init(id: String, name: String, supportsChinese: Bool) {
        self.id = id
        self.name = name
        self.supportsChinese = supportsChinese
    }

    static func available(chineseOnly: Bool = false) -> [Self] {
        let manager = NSFontManager.shared
        let families: [Self] = manager.availableFontFamilies.compactMap { family in
            guard let font = regularFont(for: family) else { return nil }
            let ctFont = CTFontCreateWithName(font.fontName as CFString, 24, nil)
            let name = CTFontCopyLocalizedName(ctFont, kCTFontFamilyNameKey, nil) as String? ?? family
            return Self(id: family, name: name, supportsChinese: covers(ctFont, chineseProbe))
        }
        return families
            .filter { !chineseOnly || $0.supportsChinese }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    static func covers(_ font: CTFont, _ characters: [UTF32Char]) -> Bool {
        let set = CTFontCopyCharacterSet(font)
        return characters.allSatisfy { CFCharacterSetIsLongCharacterMember(set, $0) }
    }

    static func regularFont(for family: String) -> NSFont? {
        NSFontManager.shared.font(withFamily: family, traits: [], weight: 5, size: 24)
    }

    var previewFont: Font {
        if let font = Self.regularFont(for: id) {
            return Font(font)
        }
        return .system(size: 24)
    }
}

final class ReadingFontPreference: ObservableObject {
    static let key = "WeReadReadingFontFamily"
    @Published var family = ""
    @Published var message: String?
    @Published var isApplying = false
    @Published var families: [ReadingFontFamily] = []
}

struct ReadingFontPicker: View {
    static let previewText = "风起时，读一页书。Reading 2026"
    @ObservedObject var preference: ReadingFontPreference
    let onApply: (String) -> Void
    let onCancel: (() -> Void)?
    /// 嵌入偏好设置时：单击即应用，不显示取消/应用按钮，高度随容器。
    let embedded: Bool
    @State private var search = ""
    @State private var selection: String?
    @State private var chineseOnly = true
    @FocusState private var listFocused: Bool

    init(preference: ReadingFontPreference, onApply: @escaping (String) -> Void, onCancel: (() -> Void)? = nil, embedded: Bool = false) {
        self.preference = preference
        self.onApply = onApply
        self.onCancel = onCancel
        self.embedded = embedded
        _selection = State(initialValue: preference.family)
    }

    private struct Row: Identifiable {
        let id: String
        let name: String
        let meta: String
        let font: NSFont?
    }

    private var rows: [Row] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        var rows: [Row] = []
        if query.isEmpty || "微信读书默认".localizedStandardContains(query) {
            rows.append(Row(id: "", name: "微信读书默认", meta: "恢复原有排版", font: nil))
        }
        for family in preference.families where (!chineseOnly || family.supportsChinese) &&
            (query.isEmpty || family.name.localizedStandardContains(query) || family.id.localizedStandardContains(query)) {
            // 个别字体的英文族名本身是乱码，此时不显示副标题。
            let meta = family.name != family.id && family.id.unicodeScalars.allSatisfy { $0.isASCII } ? family.id : ""
            rows.append(Row(id: family.id, name: family.name, meta: meta, font: ReadingFontFamily.regularFont(for: family.id)))
        }
        return rows
    }

    var body: some View {
        let rows = self.rows
        let selected = preference.families.first { $0.id == selection }
        let selectedFont = selected.flatMap { ReadingFontFamily.regularFont(for: $0.id) }
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("预览 · \(selected?.name ?? "微信读书默认")")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.brandAccent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.brandAccentWash))
                    Spacer()
                    Text("Aa 中 123").font(.system(size: 11)).foregroundStyle(Color.brandSecondary)
                }
                Text(Self.previewText)
                    .font(selectedFont.map { Font($0.withSize(22)) } ?? .system(size: 22))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text("一行正文的排版预览：标点、English 与数字 0123456789 混排。")
                    .font(selectedFont.map { Font($0.withSize(13)) } ?? .system(size: 13))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(EdgeInsets(top: 14, leading: 16, bottom: 14, trailing: 16))
            .brandCard()
            .accessibilityElement(children: .combine)
            .accessibilityLabel("预览文字。\(Self.previewText)")

            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(Color.brandSecondary)
                    TextField("搜索字体", text: $search)
                        .textFieldStyle(.plain)
                        .onSubmit(applySelection)
                }
                .padding(.horizontal, 10)
                .frame(height: 30)
                .brandCard(radius: DesignTokens.controlRadius)
                Picker("字体范围", selection: $chineseOnly) {
                    Text("中文").tag(true)
                    Text("全部").tag(false)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                .help("仅中文字体：同时包含「书」「读」「风」的字体")
            }

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(rows) { row in
                            rowView(row)
                                .id(row.id)
                        }
                    }
                    .padding(6)
                }
                .overlay {
                    if rows.isEmpty {
                        Text(chineseOnly ? "没有匹配的中文字体" : "没有匹配的字体").foregroundStyle(.secondary)
                    }
                }
                .frame(height: embedded ? 240 : nil)
                .brandCard()
                .focusable()
                .focused($listFocused)
                .focusEffectDisabled()
                .onKeyPress(.downArrow) { move(1, in: rows, proxy: proxy); return .handled }
                .onKeyPress(.upArrow) { move(-1, in: rows, proxy: proxy); return .handled }
                .onKeyPress(.return) { applySelection(); return .handled }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("字体列表")
            }

            HStack(spacing: 8) {
                Group {
                    if preference.isApplying {
                        Text("正在应用…")
                    } else if let message = preference.message {
                        Text(message)
                    } else {
                        Text(embedded ? "单击即应用到正文；选择「微信读书默认」恢复原有排版" : "双击或回车直接应用")
                    }
                }
                .font(.system(size: 11))
                .foregroundStyle(Color.brandSecondary)
                .lineLimit(2)
                Spacer()
                if !embedded {
                if let onCancel {
                    Button("取消", action: onCancel)
                        .keyboardShortcut(.cancelAction)
                        .controlSize(.large)
                }
                Button("应用", action: applySelection)
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .tint(.brandAccent)
                    .disabled(preference.isApplying || (selection != "" && selected == nil))
                }
            }
        }
        .padding(embedded ? 0 : 16)
        .frame(width: embedded ? nil : 440, height: embedded ? nil : 480)
        .background(embedded ? Color.clear : Color.brandWindow)
    }

    private func rowView(_ row: Row) -> some View {
        let isSelected = selection == row.id
        return HStack(spacing: 10) {
            ZStack {
                if isSelected {
                    Circle().fill(Color.brandAccent)
                    Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
                } else {
                    Circle().strokeBorder(Color.secondary.opacity(0.35), lineWidth: 1.5)
                }
            }
            .frame(width: 18, height: 18)
            Text(row.name)
                .font(row.font.map { Font($0.withSize(14)) } ?? .system(size: 14))
                .lineLimit(1)
            Spacer(minLength: 8)
            if !row.meta.isEmpty {
                Text(row.meta).font(.system(size: 11)).foregroundStyle(Color.brandSecondary).lineLimit(1)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: DesignTokens.controlRadius, style: .continuous).fill(isSelected ? Color.brandAccentWash : Color.clear))
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
            selection = row.id
            onApply(row.id)
        }
        .onTapGesture {
            selection = row.id
            listFocused = true
            if embedded { onApply(row.id) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.name)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { selection = row.id }
    }

    private func move(_ delta: Int, in rows: [Row], proxy: ScrollViewProxy) {
        guard !rows.isEmpty else { return }
        let current = rows.firstIndex { $0.id == selection } ?? (delta > 0 ? -1 : rows.count)
        let next = min(max(current + delta, 0), rows.count - 1)
        selection = rows[next].id
        proxy.scrollTo(rows[next].id)
        if embedded { onApply(rows[next].id) }
    }

    private func applySelection() {
        guard let selection, selection.isEmpty || preference.families.contains(where: { $0.id == selection }) else { return }
        onApply(selection)
    }
}
