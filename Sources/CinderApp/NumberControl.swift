import SwiftUI

/// Keep the value between two independent targets so a short pointer movement
/// cannot turn a decrement into an increment.
struct NumberControl<Content: View>: View {
    let model: AppModel
    let title: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    @ViewBuilder let content: () -> Content

    var body: some View {
        HStack(spacing: 6) {
            step(-1)
            content()
            step(1)
        }
    }

    private func step(_ delta: Int) -> some View {
        let label = String(format: model.t(delta < 0 ? "Decrease %@" : "Increase %@"), title)
        return Button {
            let next = value + delta
            if range.contains(next) { value = next }
        } label: {
            Image(systemName: delta < 0 ? "minus" : "plus")
                .font(.body.weight(.semibold))
                .frame(width: 32, height: 30)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
                .padding(4)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel(Text(label))
        .accessibilityValue(Text(value.formatted()))
        .help(label)
        .disabled(delta < 0 ? value <= range.lowerBound : value >= range.upperBound)
        .padding(-4)
    }
}
