import SwiftUI
import CinderCore

/// The label frames determine both the drop target and the capsule's travel.
struct TabTrack {
    let frames: [Int: CGRect]

    func target(at point: CGPoint) -> Int? {
        frames.first { $0.value.contains(point) }?.key
    }

    func indicator(for index: Int, following x: CGFloat?) -> CGRect? {
        guard var frame = frames[index] else { return nil }
        guard let x else { return frame }
        let edges = frames.values
        let left = edges.lazy.map(\.minX).min() ?? frame.minX
        let right = edges.lazy.map(\.maxX).max() ?? frame.maxX
        frame.origin.x = min(max(x - frame.width / 2, left), right - frame.width)
        return frame
    }
}

struct GlassSegmentedPicker<Value: Hashable>: View {
    let label: String
    let id: String
    let values: [Value]
    @Binding var selection: Value
    let title: (Value) -> String

    @Environment(\.controlSize) private var controlSize
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor
    @Environment(\.legibilityWeight) private var legibilityWeight
    @Environment(\.cinderTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.layoutDirection) private var direction
    @FocusState private var focusedTab: Int?
    @Namespace private var trackSpace
    @State private var frames: [Int: CGRect] = [:]
    @GestureState private var pointer: CGPoint?

    private var height: CGFloat { controlSize == .large ? 36 : 30 }

    var body: some View {
        if #available(macOS 26, *) {
            segments
                .background { SegmentGlass(height: height, id: id) }
                .accessibilityElement(children: .contain)
                .accessibilityLabel(Text(label))
        } else {
            Picker(label, selection: $selection) {
                ForEach(values, id: \.self) { value in Text(title(value)).tag(value) }
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize()
            .padding(controlSize == .large ? 4 : 0)
        }
    }

    @available(macOS 26, *)
    private var segments: some View {
        let emphasizeSelection = contrast == .increased || differentiateWithoutColor ||
            legibilityWeight == .bold || theme?.id == "high-contrast"
        let track = TabTrack(frames: frames)
        let target = isEnabled ? pointer.flatMap(track.target) : nil
        let preview = target ?? values.firstIndex(of: selection)
        let tracking = target != nil && !reduceMotion
        return HStack(spacing: 0) {
            ForEach(values.indices, id: \.self) { index in
                let text = Text(title(values[index]))
                Button { select(index) } label: {
                    ZStack {
                        // Reserve the bold width so a drag never shifts a target.
                        text.font(.body.bold()).hidden().accessibilityHidden(true)
                        text.font(preview == index ? .body.bold() : .body)
                            .underline(preview == index && emphasizeSelection)
                            .foregroundStyle(.primary)
                    }
                    .frame(minWidth: controlSize == .large ? 76 : 40, minHeight: height)
                    .padding(.horizontal, 8)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .focused($focusedTab, equals: index)
                .accessibilityLabel(text)
                .accessibilityIdentifier("\(id)-\(index)")
                .accessibilityAddTraits(selection == values[index] ? .isSelected : [])
                .onGeometryChange(for: CGRect.self) { [trackSpace] in $0.frame(in: .named(trackSpace)) } action: {
                    frames[index] = $0
                }
            }
        }
        .fixedSize()
        .opacity(isEnabled ? 1 : 0.65)
        .coordinateSpace(name: trackSpace)
        .background {
            if let preview, let frame = track.indicator(for: preview, following: tracking ? pointer?.x : nil) {
                let lifted = tracking && !reduceTransparency
                Capsule()
                    .fill(Color(white: 0.65, opacity: lifted ? 0.15 : 0.34))
                    .frame(width: frame.width - 6, height: frame.height - 6)
                    .glassEffect(lifted ? .regular.interactive() : .identity, in: .capsule)
                    .scaleEffect(x: lifted ? 1.04 : 1, y: lifted ? 1.1 : 1)
                    .position(x: frame.midX, y: frame.midY)
                    .animation(reduceMotion || tracking ? nil : .snappy(duration: 0.23), value: frame)
                    .animation(reduceMotion ? nil : .snappy(duration: 0.16), value: lifted)
            }
        }
        // Only commit on release. Crossing a segment must not change playback.
        .highPriorityGesture(DragGesture(minimumDistance: 0)
            .updating($pointer) { value, state, _ in state = value.location }
            .onEnded { value in
                if let target = track.target(at: value.location) { select(target) }
            }, including: isEnabled ? .all : .none)
        .onMoveCommand { command in
            guard isEnabled, let current = focusedTab, command == .left || command == .right else { return }
            let step = command == .left ? -1 : 1
            let next = current + (direction == .leftToRight ? step : -step)
            guard values.indices.contains(next) else { return }
            select(next)
            focusedTab = next
        }
    }

    private func select(_ index: Int) {
        guard isEnabled, values.indices.contains(index), selection != values[index] else { return }
        selection = values[index]
    }
}

/// Keep the text outside the material so it follows the window appearance.
@available(macOS 26, *)
private struct SegmentGlass: NSViewRepresentable {
    let height: CGFloat
    let id: String
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func makeNSView(context: Context) -> NSGlassEffectView {
        let glass = NSGlassEffectView()
        glass.style = .regular
        glass.identifier = NSUserInterfaceItemIdentifier(id)
        return glass
    }

    func updateNSView(_ glass: NSGlassEffectView, context: Context) {
        if glass.cornerRadius != height / 2 { glass.cornerRadius = height / 2 }
        if #available(macOS 27, *) {
            let interactive = isEnabled && !reduceMotion && !reduceTransparency
            if glass.effectIsInteractive != interactive {
                glass.effectIsInteractive = interactive
            }
        }
    }
}
