import SwiftUI

struct ChoiceStrip<Value: Hashable>: View {
    let label: String
    @Binding var selection: Value
    let options: [(Value, String)]

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.0) { value, name in
                let active = value == selection
                Button {
                    selection = value
                } label: {
                    Text(name)
                        .font(.system(size: 12, weight: active ? .medium : .regular))
                        .foregroundStyle(active ? Color.brandAccent : Color.brandSecondary)
                        .padding(.horizontal, 10)
                        .frame(height: 24)
                        .background(RoundedRectangle(cornerRadius: 6).fill(active ? Color.brandCard : .clear))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .fixedSize()
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.brandField))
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
        .frame(height: 28)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.brandField))
    }
}

struct ReadingLayoutControls: View {
    @ObservedObject var preference: ReadingFontPreference
    let width: Int
    let apply: (ReadingLayout) -> Void

    var body: some View {
        let layout = preference.layout
        let inset = layout.margin == 0 ? ReadingLayout.automaticMargin(width) : layout.margin
        HStack(spacing: 10) {
            control("字号", "\(layout.size)", layout.size, 14...28) { $0.size = $1; $0.customType = true }
            Spacer(minLength: 0)
            control("行高", String(format: "%.1f", Double(layout.leading) / 10), layout.leading, 14...24) {
                $0.leading = $1; $0.customType = true
            }
            Spacer(minLength: 0)
            control("页边距", layout.margin == 0 ? "自动" : "\(inset)", inset, 16...72, step: 4) { $0.margin = $1 }
        }
    }

    private func control(_ name: String, _ text: String, _ value: Int, _ range: ClosedRange<Int>,
                         step: Int = 1, change: @escaping (inout ReadingLayout, Int) -> Void) -> some View {
        HStack(spacing: 6) {
            Text(name).font(.system(size: 12))
            HStack(spacing: 0) {
                ForEach([-step, 0, step], id: \.self) { delta in
                    if delta == 0 {
                        Text(text).monospacedDigit().font(.system(size: 12)).frame(width: 36)
                    } else {
                        Button {
                            var next = preference.layout
                            change(&next, value + delta)
                            apply(next)
                        } label: {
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
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.brandField))
        }
    }
}
