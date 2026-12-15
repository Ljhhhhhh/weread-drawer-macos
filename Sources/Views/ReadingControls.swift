import SwiftUI

struct ChoiceStrip<Value: Hashable>: View {
    let label: String
    @Binding var selection: Value
    let options: [(Value, String)]
    var navigation = false
    var segmentWidth: CGFloat?

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.0) { value, name in
                let active = value == selection
                Button {
                    selection = value
                } label: {
                    Text(name)
                        .font(.system(size: navigation ? 13 : 12, weight: .semibold))
                        .foregroundStyle(active ? Color.black.opacity(0.9) : Color.brandSecondary)
                        .padding(.horizontal, segmentWidth == nil ? (navigation ? 16 : 10) : 0)
                        .frame(width: segmentWidth)
                        .frame(height: navigation ? 26 : 23)
                        .background(Capsule().fill(active ? Color.white : .clear)
                            .shadow(color: Color.black.opacity(active ? 0.08 : 0), radius: 2, y: 1))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .fixedSize()
        .padding(navigation ? 3 : 2)
        .background(Capsule().fill(Color.brandField))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }
}

struct DimensionField: View {
    let label: String
    @Binding var value: Int
    let unit: String
    var minimum = 1
    @State private var draft = ""
    @FocusState private var editing: Bool

    var body: some View {
        HStack(spacing: 4) {
            TextField(label, text: $draft)
                .focused($editing)
                .textFieldStyle(.plain)
                .multilineTextAlignment(.trailing)
                .frame(width: 38)
                .onSubmit { editing = false }
                .onExitCommand { draft = String(value); editing = false }
                .onAppear { draft = String(value) }
                .onChange(of: value) { draft = String(value) }
                .onChange(of: editing) {
                    if !editing {
                        if let number = Int(draft), number > 0 { value = max(minimum, number) }
                        draft = String(value)
                    }
                }
            Text(unit).foregroundStyle(Color.brandSecondary)
        }
        .monospacedDigit()
        .font(.system(size: 12))
        .padding(.horizontal, 8)
        .frame(width: 74, height: 28)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.brandField))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(editing ? Color.brandAccent : Color.brandHairline, lineWidth: 1))
        .help("点按输入" + label)
    }
}

struct ReadingLayoutControls: View {
    let layout: ReadingLayout
    @Binding var draft: ReadingLayout?
    let width: Int
    let apply: (ReadingLayout) -> Void

    var body: some View {
        let current = draft ?? layout
        let inset = current.margin == 0 ? ReadingLayout.automaticMargin(width) : current.margin
        control("字号", "\(current.size)", current.size, 14...28) { $0.size = $1; $0.customType = true }
        SettingsDivider()
        control("行高", String(format: "%.1f", Double(current.leading) / 10), current.leading, 14...24) {
            $0.leading = $1; $0.customType = true
        }
        SettingsDivider()
        control("页边距", current.margin == 0 ? "自动" : "\(inset)", inset, 16...72, step: 4) { $0.margin = $1 }
    }

    private func control(_ name: String, _ text: String, _ value: Int, _ range: ClosedRange<Int>,
                         step: Int = 1, change: @escaping (inout ReadingLayout, Int) -> Void) -> some View {
        func adjusted(_ number: Int) -> ReadingLayout {
            var next = layout
            change(&next, number)
            return next
        }

        // 拖动时仅更新预览，松手再让阅读器重新分页。
        let binding = Binding<Double>(get: { Double(value) }) { position in
            let snapped = Int((position / Double(step)).rounded()) * step
            guard snapped != value else { return }
            let next = adjusted(snapped)
            if draft != nil { draft = next } else { apply(next) }
        }
        return SettingsRow(title: name) {
            Slider(value: binding, in: Double(range.lowerBound)...Double(range.upperBound)) { editing in
                if editing {
                    draft = layout
                } else if let next = draft {
                    draft = nil
                    if next != layout { apply(next) }
                }
            }
            .frame(width: 214)
            .controlSize(.small)
            .accessibilityLabel(name)
            .accessibilityValue(text)
            HStack(spacing: 0) {
                ForEach([-step, 0, step], id: \.self) { delta in
                    if delta == 0 {
                        Text(text).font(.system(size: 12, weight: .semibold)).monospacedDigit().frame(width: 40)
                    } else {
                        Button { apply(adjusted(value + delta)) } label: {
                            Image(systemName: delta > 0 ? "plus" : "minus")
                                .font(.system(size: 11, weight: .medium))
                                .frame(width: 28, height: 28)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(!range.contains(value + delta))
                        .accessibilityLabel((delta > 0 ? "增加" : "减小") + name)
                    }
                }
            }
            .background(Capsule().fill(Color.brandField))
        }
    }
}
