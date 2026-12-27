import SwiftUI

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

@available(macOS 26, *)
struct MainTabs: View {
    let titles: [String]
    @Binding var selection: Int
    let emphasizeSelection: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.layoutDirection) private var direction
    @FocusState private var focusedTab: Int?
    @Namespace private var trackSpace
    @State private var frames: [Int: CGRect] = [:]
    @GestureState private var pointer: CGPoint?

    var body: some View {
        let track = TabTrack(frames: frames)
        let target = pointer.flatMap(track.target)
        let preview = target ?? selection
        let tracking = target != nil && !reduceMotion
        HStack(spacing: 0) {
            ForEach(titles.indices, id: \.self) { index in
                Button { select(index) } label: {
                    Text(titles[index])
                        .font(preview == index ? .body.bold() : .body)
                        .underline(preview == index && emphasizeSelection)
                        .foregroundStyle(.primary)
                        .frame(minWidth: 76, minHeight: 36)
                        .padding(.horizontal, 8)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .focused($focusedTab, equals: index)
                .accessibilityIdentifier("main-tab-\(index)")
                .accessibilityAddTraits(selection == index ? .isSelected : [])
                .onGeometryChange(for: CGRect.self) { [trackSpace] in $0.frame(in: .named(trackSpace)) } action: {
                    frames[index] = $0
                }
            }
        }
        .fixedSize()
        .coordinateSpace(name: trackSpace)
        .background {
            if let frame = track.indicator(for: preview, following: tracking ? pointer?.x : nil) {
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
        // Track the press locally. Changing the binding also refreshes audio displays.
        .highPriorityGesture(DragGesture(minimumDistance: 0)
            .updating($pointer) { value, state, _ in state = value.location }
            .onEnded { value in
                if let target = track.target(at: value.location) { select(target) }
            })
        .onMoveCommand { command in
            guard let current = focusedTab, command == .left || command == .right else { return }
            let step = command == .left ? -1 : 1
            let next = current + (direction == .leftToRight ? step : -step)
            guard titles.indices.contains(next) else { return }
            select(next)
            focusedTab = next
        }
    }

    private func select(_ index: Int) {
        if selection != index { selection = index }
    }
}
